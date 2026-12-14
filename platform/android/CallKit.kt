package com.victortandil.wifidrop

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.Ringtone
import android.media.RingtoneManager
import android.os.Build
import android.os.IBinder
import android.os.VibrationEffect
import android.os.Vibrator

/// Llamadas entrantes: suena el tono de llamada, vibra y aparece a pantalla completa (aunque esté bloqueado).
object CallKit {
    const val NOTIF_ID = 7700
    private var tone: Ringtone? = null
    private var vib: Vibrator? = null

    fun incoming(ctx: Context, name: String, video: Boolean) {
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            val ch = NotificationChannel("llamadas", "Llamadas", NotificationManager.IMPORTANCE_HIGH)
            ch.setSound(null, null) // el tono lo tocamos nosotros, en bucle
            ch.enableVibration(false)
            ch.lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            nm.createNotificationChannel(ch)
        }
        val open = Intent(ctx, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra("wd_call", true)
        }
        val pf = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        val pi = PendingIntent.getActivity(ctx, 77, open, pf)
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(ctx, "llamadas") else {
            @Suppress("DEPRECATION")
            Notification.Builder(ctx).setPriority(Notification.PRIORITY_MAX)
        }
        b.setSmallIcon(R.drawable.ic_qs_wifidrop)
            .setContentTitle(name)
            .setContentText(if (video) "Videollamada de WiFiDrop" else "Llamada de WiFiDrop")
            .setCategory(Notification.CATEGORY_CALL)
            .setOngoing(true)
            .setAutoCancel(false)
            .setContentIntent(pi)
            .setFullScreenIntent(pi, true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
        try {
            nm.notify(NOTIF_ID, b.build())
        } catch (e: SecurityException) {
        }
        // tono de llamada en bucle y vibración
        try {
            stop(ctx, cancelNotif = false)
            val uri = RingtoneManager.getActualDefaultRingtoneUri(ctx, RingtoneManager.TYPE_RINGTONE)
                ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            val r = RingtoneManager.getRingtone(ctx, uri)
            r.audioAttributes = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
            if (Build.VERSION.SDK_INT >= 28) r.isLooping = true
            r.play()
            tone = r
        } catch (e: Exception) {
        }
        try {
            val v = ctx.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            if (Build.VERSION.SDK_INT >= 26) v.vibrate(VibrationEffect.createWaveform(longArrayOf(0, 800, 800), 0))
            else @Suppress("DEPRECATION") v.vibrate(longArrayOf(0, 800, 800), 0)
            vib = v
        } catch (e: Exception) {
        }
    }

    fun stop(ctx: Context, cancelNotif: Boolean = true) {
        try { tone?.stop() } catch (e: Exception) { }
        tone = null
        try { vib?.cancel() } catch (e: Exception) { }
        vib = null
        if (cancelNotif) {
            val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.cancel(NOTIF_ID)
        }
    }

    /// Android 14+: mostrar a pantalla completa necesita un permiso que el usuario da en Ajustes.
    fun canFullScreen(ctx: Context): Boolean {
        if (Build.VERSION.SDK_INT < 34) return true
        val nm = ctx.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        return nm.canUseFullScreenIntent()
    }
}

/// Servicio en primer plano mientras se comparte la pantalla en una videollamada (Android lo exige).
class ScreenShareService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "stop") {
            if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE) else @Suppress("DEPRECATION") stopForeground(true)
            stopSelf()
            return START_NOT_STICKY
        }
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel("compartir", "Compartir pantalla", NotificationManager.IMPORTANCE_LOW))
        }
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, "compartir") else @Suppress("DEPRECATION") Notification.Builder(this)
        b.setSmallIcon(R.drawable.ic_qs_wifidrop).setContentTitle("Compartiendo tu pantalla").setContentText("En la videollamada de WiFiDrop").setOngoing(true)
        if (Build.VERSION.SDK_INT >= 29) startForeground(7701, b.build(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        else startForeground(7701, b.build())
        return START_NOT_STICKY
    }
}

/// Servicio en primer plano durante una llamada: Android corta el micrófono (y la cámara)
/// de las apps en segundo plano si no hay uno.
class CallService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == "stop") {
            if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE) else @Suppress("DEPRECATION") stopForeground(true)
            stopSelf()
            return START_NOT_STICKY
        }
        val video = intent?.getBooleanExtra("video", false) == true
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel("encurso", "Llamada en curso", NotificationManager.IMPORTANCE_LOW))
        }
        val open = PendingIntent.getActivity(this, 7703, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0))
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, "encurso") else @Suppress("DEPRECATION") Notification.Builder(this)
        b.setSmallIcon(R.drawable.ic_qs_wifidrop).setContentTitle(if (video) "Videollamada en curso" else "Llamada en curso")
            .setContentText("Tocá para volver a WiFiDrop").setOngoing(true).setContentIntent(open)
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                var type = ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
                if (video) type = type or ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA
                startForeground(7702, b.build(), type)
            } else {
                startForeground(7702, b.build())
            }
        } catch (e: Exception) {
            // si Android no deja (por ejemplo, sin permiso de cámara), al menos el micrófono
            try {
                if (Build.VERSION.SDK_INT >= 30) startForeground(7702, b.build(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            } catch (e2: Exception) {
                stopSelf()
            }
        }
        return START_NOT_STICKY
    }
}
