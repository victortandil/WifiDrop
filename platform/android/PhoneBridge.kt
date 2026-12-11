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
