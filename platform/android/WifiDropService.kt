package com.victortandil.wifidrop

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * Servicio en primer plano: mantiene vivo el proceso (y el motor de Flutter con el
 * servidor de recepción) aunque la app esté minimizada o se cierre su pantalla.
 */
class WifiDropService : Service() {
    companion object {
        const val ACTION_STOP = "com.victortandil.wifidrop.STOP"
        const val CHANNEL = "wifidrop_bg"
        const val NOTIF_ID = 42
        @Volatile var running = false

        /** Notificación fija de WiFiDrop; con progreso si [max] > 0 (o indeterminado si [progress] < 0). */
        fun build(ctx: Context, title: String, text: String, progress: Int, max: Int, ongoing: Boolean): Notification {
            val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (Build.VERSION.SDK_INT >= 26) {
                nm.createNotificationChannel(
                    NotificationChannel(CHANNEL, "WiFiDrop activo y transferencias", NotificationManager.IMPORTANCE_LOW)
                )
            }
            val piFlags = if (Build.VERSION.SDK_INT >= 23) {
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val open = PendingIntent.getActivity(
                ctx, 0,
                Intent(ctx, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
                piFlags
            )
            val b = if (Build.VERSION.SDK_INT >= 26) {
                Notification.Builder(ctx, CHANNEL)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(ctx)
            }
            b.setSmallIcon(R.drawable.ic_qs_wifidrop)
                .setContentTitle(title)
                .setContentText(text)
                .setOngoing(ongoing)
                .setOnlyAlertOnce(true)
                .setShowWhen(false)
                .setContentIntent(open)
            if (max > 0 || progress < 0) b.setProgress(max.coerceAtLeast(0), progress.coerceAtLeast(0), progress < 0)
            if (ongoing) {
                val stop = PendingIntent.getService(
                    ctx, 1, Intent(ctx, WifiDropService::class.java).setAction(ACTION_STOP), piFlags
                )
                @Suppress("DEPRECATION")
                b.addAction(Notification.Action.Builder(0, "Detener", stop).build())
            }
            return b.build()
        }
    }

    private var wifiLock: WifiManager.WifiLock? = null
    private var cpuLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            running = false
            stopForegroundCompat()
            stopSelf()
            return START_NOT_STICKY
        }

        val notification = build(this, "WiFiDrop está activo", "Listo para recibir archivos", 0, 0, true)

        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(NOTIF_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        } else {
            startForeground(NOTIF_ID, notification)
        }

        if (wifiLock == null) {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            @Suppress("DEPRECATION")
            wifiLock = wm.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "wifidrop:bg").apply {
                setReferenceCounted(false)
                acquire()
            }
        }
        // Con la pantalla apagada Android duerme la CPU: sin esto la app deja de anunciarse
        // y de responder a los pocos segundos. Se puede desactivar (gasta algo más de batería).
        val keepAwake = intent?.getBooleanExtra("keepAwake", true) ?: true
        if (keepAwake) {
            if (cpuLock == null) {
                val pm = applicationContext.getSystemService(Context.POWER_SERVICE) as PowerManager
                cpuLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "wifidrop:activo").apply {
                    setReferenceCounted(false)
                }
            }
            if (cpuLock?.isHeld != true) cpuLock?.acquire()
        } else {
            cpuLock?.let { if (it.isHeld) it.release() }
        }
        running = true
        // Si el sistema mata el proceso, no reiniciar el servicio solo (no habría app detrás).
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        running = false
        cpuLock?.let { if (it.isHeld) it.release() }
        cpuLock = null
        wifiLock?.release()
        wifiLock = null
        super.onDestroy()
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= 24) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
    }
}
