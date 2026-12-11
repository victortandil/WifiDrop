package com.victortandil.wifidrop

import android.app.Notification
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import io.flutter.plugin.common.MethodChannel

/** Canal hacia Flutter que sobrevive a que se cierre la pantalla (el motor queda en caché). */
object PhoneBridge {
    @Volatile var channel: MethodChannel? = null
    private val main = Handler(Looper.getMainLooper())

    fun send(method: String, args: Any?) {
        main.post { try { channel?.invokeMethod(method, args) } catch (e: Exception) { } }
    }
}

/** Reenvía las notificaciones del celular a Flutter (y de ahí a la PC emparejada). */
class WiFiDropNotifListener : NotificationListenerService() {
    override fun onNotificationPosted(sbn: StatusBarNotification) {
        try {
            if (sbn.packageName == packageName) return
            val n = sbn.notification ?: return
            if (sbn.isOngoing || (n.flags and Notification.FLAG_GROUP_SUMMARY) != 0) return
            val ex = n.extras ?: return
            val title = ex.getCharSequence(Notification.EXTRA_TITLE)?.toString() ?: ""
            val text = (ex.getCharSequence(Notification.EXTRA_BIG_TEXT) ?: ex.getCharSequence(Notification.EXTRA_TEXT))
                ?.toString() ?: ""
            if (title.isBlank() && text.isBlank()) return
            val app = try {
                packageManager.getApplicationLabel(packageManager.getApplicationInfo(sbn.packageName, 0)).toString()
            } catch (e: Exception) { sbn.packageName }
            PhoneBridge.send("phoneNotification", mapOf(
                "pkg" to sbn.packageName, "app" to app, "title" to title, "text" to text.take(500)
            ))
        } catch (e: Exception) { }
    }
}

/** Hace sonar el celular a todo volumen (como alarma, aunque esté en silencio). */
object Ringer {
    private var player: MediaPlayer? = null
    private var prevVolume = -1
    private val main = Handler(Looper.getMainLooper())
    private val autoStop = Runnable { stopRing(null) }

    fun startRing(ctx: Context) {
        stopRing(ctx)
        val am = ctx.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        prevVolume = am.getStreamVolume(AudioManager.STREAM_ALARM)
        am.setStreamVolume(AudioManager.STREAM_ALARM, am.getStreamMaxVolume(AudioManager.STREAM_ALARM), 0)
        val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
        player = MediaPlayer().apply {
            setAudioAttributes(
                AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
            )
            setDataSource(ctx, uri)
            isLooping = true
            prepare()
            start()
        }
        val vib = ctx.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        if (Build.VERSION.SDK_INT >= 26) {
            vib?.vibrate(VibrationEffect.createWaveform(longArrayOf(0, 800, 400), 0))
        } else {
            @Suppress("DEPRECATION") vib?.vibrate(longArrayOf(0, 800, 400), 0)
        }
        main.postDelayed(autoStop, 30_000)
        appCtx = ctx.applicationContext
    }

    private var appCtx: Context? = null

    fun stopRing(ctx: Context?) {
        main.removeCallbacks(autoStop)
        try { player?.stop(); player?.release() } catch (e: Exception) { }
        player = null
        val c = ctx ?: appCtx ?: return
        (c.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator)?.cancel()
        if (prevVolume >= 0) {
            val am = c.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            am.setStreamVolume(AudioManager.STREAM_ALARM, prevVolume, 0)
            prevVolume = -1
        }
        PhoneBridge.send("ringStopped", null)
    }
}

/** Miniaturas rápidas con el decodificador del sistema (reduce al leer, no decodifica la foto entera). */
object NativeThumbs {
    private val pool = java.util.concurrent.Executors.newFixedThreadPool(3)
    private val main = Handler(Looper.getMainLooper())

    fun make(path: String, size: Int, done: (ByteArray?) -> Unit) {
        pool.execute {
            val out = try { build(path, size) } catch (e: Throwable) { null }
            main.post { done(out) }
        }
    }

    private fun build(path: String, size: Int): ByteArray? {
        val lower = path.lowercase()
        val video = listOf(".mp4", ".mov", ".3gp", ".mkv", ".webm", ".m4v").any { lower.endsWith(it) }
        var bm: android.graphics.Bitmap? = if (video) {
            val r = android.media.MediaMetadataRetriever()
            try {
                r.setDataSource(path)
                if (Build.VERSION.SDK_INT >= 27) r.getScaledFrameAtTime(1_000_000, android.media.MediaMetadataRetriever.OPTION_CLOSEST_SYNC, size * 2, size * 2)
                else r.getFrameAtTime(1_000_000)
            } finally { try { r.release() } catch (e: Exception) { } }
        } else {
            val o = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
            android.graphics.BitmapFactory.decodeFile(path, o)
            if (o.outWidth <= 0 || o.outHeight <= 0) return null
            var s = 1
            while (maxOf(o.outWidth, o.outHeight) / (s * 2) >= size) s *= 2
            val opts = android.graphics.BitmapFactory.Options().apply {
                inSampleSize = s
                inPreferredConfig = android.graphics.Bitmap.Config.RGB_565
            }
            android.graphics.BitmapFactory.decodeFile(path, opts)
        }
        if (bm == null) return null
        // girar según la orientación guardada por la cámara
        if (!video) {
            val deg = try {
                when (android.media.ExifInterface(path).getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, 1)) {
                    6 -> 90f; 3 -> 180f; 8 -> 270f; else -> 0f
                }
            } catch (e: Exception) { 0f }
            if (deg != 0f) {
                val m = android.graphics.Matrix().apply { postRotate(deg) }
                val r = android.graphics.Bitmap.createBitmap(bm, 0, 0, bm.width, bm.height, m, true)
                if (r !== bm) bm.recycle()
                bm = r
            }
        }
        val scale = size.toFloat() / maxOf(bm!!.width, bm.height)
        if (scale < 1f) {
            val r = android.graphics.Bitmap.createScaledBitmap(bm, (bm.width * scale).toInt().coerceAtLeast(1), (bm.height * scale).toInt().coerceAtLeast(1), true)
            if (r !== bm) bm.recycle()
            bm = r
        }
        val os = java.io.ByteArrayOutputStream()
        bm.compress(android.graphics.Bitmap.CompressFormat.JPEG, 78, os)
        bm.recycle()
        return os.toByteArray()
    }
}
