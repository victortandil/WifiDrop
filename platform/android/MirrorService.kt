package com.victortandil.wifidrop

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.util.DisplayMetrics
import android.view.WindowManager

/**
 * Espejo de pantalla: captura lo que se ve en el celular (con permiso del usuario cada vez),
 * lo reduce, lo pasa a JPEG y se lo entrega a Flutter, que lo manda a la PC.
 */
class MirrorService : Service() {
    companion object {
        const val ACTION_STOP = "com.victortandil.wifidrop.MIRROR_STOP"
        const val CHANNEL = "wifidrop_mirror"
        const val NOTIF_ID = 43
        @Volatile var running = false
        @Volatile var width = 720
    }

    private var projection: MediaProjection? = null
    private var display: VirtualDisplay? = null
    private var reader: ImageReader? = null
    private var thread: HandlerThread? = null
    private var last = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    private fun notification(): Notification {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "Pantalla compartida", NotificationManager.IMPORTANCE_LOW))
        }
        val stop = PendingIntent.getService(this, 1, Intent(this, MirrorService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL) else {
            @Suppress("DEPRECATION") Notification.Builder(this)
        }
        b.setSmallIcon(R.drawable.ic_qs_wifidrop)
            .setContentTitle("Compartiendo tu pantalla")
            .setContentText("Se ve en la PC. Tocá Detener para dejar de compartir.")
            .setOngoing(true)
        @Suppress("DEPRECATION")
        b.addAction(Notification.Action.Builder(0, "Detener", stop).build())
        return b.build()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopSelf()
            return START_NOT_STICKY
        }
        // Android 10+: el servicio tiene que estar en primer plano ANTES de pedir la captura
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(NOTIF_ID, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        } else {
            startForeground(NOTIF_ID, notification())
        }
        val code = intent?.getIntExtra("code", 0) ?: 0
        @Suppress("DEPRECATION")
        val data: Intent? = intent?.getParcelableExtra("data")
        if (data == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        try {
            start(code, data)
        } catch (e: Throwable) {
            stopSelf()
        }
        return START_NOT_STICKY
    }

    private fun start(code: Int, data: Intent) {
        val mpm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
        val p = mpm.getMediaProjection(code, data) ?: throw IllegalStateException("sin permiso")
        projection = p
        val main = Handler(Looper.getMainLooper())
        p.registerCallback(object : MediaProjection.Callback() {
            override fun onStop() { stopSelf() }
        }, main)

        // tamaño real de la pantalla, reducido a ~720 de ancho (o lo que pida la app)
        val m = DisplayMetrics()
        @Suppress("DEPRECATION")
        (getSystemService(Context.WINDOW_SERVICE) as WindowManager).defaultDisplay.getRealMetrics(m)
        val w = minOf(width, m.widthPixels) / 2 * 2
        val h = (m.heightPixels.toLong() * w / m.widthPixels).toInt() / 2 * 2

        val t = HandlerThread("espejo").apply { start() }
        thread = t
        val handler = Handler(t.looper)
        val r = ImageReader.newInstance(w, h, PixelFormat.RGBA_8888, 2)
        reader = r
        r.setOnImageAvailableListener({ ir ->
            val img = try { ir.acquireLatestImage() } catch (e: Exception) { null } ?: return@setOnImageAvailableListener
            try {
                val now = SystemClock.uptimeMillis()
                if (now - last < 110 || PhoneBridge.mirrorBusy) return@setOnImageAvailableListener // ~9 por segundo como mucho
                last = now
                val plane = img.planes[0]
                val pixelStride = plane.pixelStride
                val rowPadding = plane.rowStride - pixelStride * w
                val full = Bitmap.createBitmap(w + rowPadding / pixelStride, h, Bitmap.Config.ARGB_8888)
                full.copyPixelsFromBuffer(plane.buffer)
                val bm = if (rowPadding == 0) full else Bitmap.createBitmap(full, 0, 0, w, h).also { full.recycle() }
                val os = java.io.ByteArrayOutputStream()
                bm.compress(Bitmap.CompressFormat.JPEG, 60, os)
                bm.recycle()
                PhoneBridge.mirrorBusy = true // hasta que la PC avise que lo recibió
                PhoneBridge.send("mirrorFrame", os.toByteArray())
            } catch (e: Exception) {
            } finally {
                img.close()
            }
        }, handler)
        display = p.createVirtualDisplay("WiFiDrop", w, h, m.densityDpi,
            DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, r.surface, null, handler)
        running = true
        PhoneBridge.mirrorBusy = false
        PhoneBridge.send("mirrorStarted", mapOf("w" to w, "h" to h))
    }

    override fun onDestroy() {
        running = false
        try { display?.release() } catch (e: Exception) { }
        try { projection?.stop() } catch (e: Exception) { }
        try { reader?.close() } catch (e: Exception) { }
        try { thread?.quitSafely() } catch (e: Exception) { }
        display = null; projection = null; reader = null; thread = null
        PhoneBridge.send("mirrorStopped", null)
        super.onDestroy()
    }
}
