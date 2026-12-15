package com.victortandil.wifidrop

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioPlaybackCaptureConfiguration
import android.media.AudioRecord
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMetadata
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.Build
import android.os.IBinder

/**
 * Compartir lo que suena: captura el sonido que reproducen las otras apps (con permiso cada vez,
 * y solo de las apps que lo dejan), lo pasa a AAC y se lo entrega a Flutter, que lo sirve a quien escucha.
 */
class SoundService : Service() {
    companion object {
        const val ACTION_STOP = "com.victortandil.wifidrop.SOUND_STOP"
        const val CHANNEL = "wifidrop_sound"
        const val NOTIF_ID = 44
        const val RATE = 44100
        @Volatile var running = false

        /** Qué está sonando y en qué app (necesita el permiso de acceso a notificaciones; si no, null). */
        fun nowPlaying(ctx: Context): Map<String, String>? {
            return try {
                val msm = ctx.getSystemService(Context.MEDIA_SESSION_SERVICE) as MediaSessionManager
                val list = msm.getActiveSessions(ComponentName(ctx, WiFiDropNotifListener::class.java))
                val c = list.firstOrNull { it.playbackState?.state == PlaybackState.STATE_PLAYING } ?: list.firstOrNull() ?: return null
                val app = try {
                    ctx.packageManager.getApplicationLabel(ctx.packageManager.getApplicationInfo(c.packageName, 0)).toString()
                } catch (e: Exception) { c.packageName }
                val md = c.metadata
                mapOf(
                    "app" to app,
                    "title" to (md?.getString(MediaMetadata.METADATA_KEY_TITLE) ?: ""),
                    "artist" to (md?.getString(MediaMetadata.METADATA_KEY_ARTIST) ?: "")
                )
            } catch (e: Exception) {
                null // sin permiso de acceso a notificaciones
            }
        }
    }

    private var projection: MediaProjection? = null
    private var record: AudioRecord? = null
    private var codec: MediaCodec? = null
    private var worker: Thread? = null

    override fun onBind(intent: Intent?): IBinder? = null

    private fun notification(): Notification {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, "Sonido compartido", NotificationManager.IMPORTANCE_LOW))
        }
        val stop = PendingIntent.getService(this, 2, Intent(this, SoundService::class.java).setAction(ACTION_STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL) else {
            @Suppress("DEPRECATION") Notification.Builder(this)
        }
        b.setSmallIcon(R.drawable.ic_qs_wifidrop)
            .setContentTitle("Compartiendo lo que suena")
            .setContentText("Otro equipo está escuchando lo mismo que vos. Tocá Detener para cortar.")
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
        if (Build.VERSION.SDK_INT < 29) {
            stopSelf()
            return START_NOT_STICKY
        }
        // el servicio tiene que estar en primer plano ANTES de pedir la captura
        try {
            startForeground(NOTIF_ID, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION)
        } catch (e: Exception) {
            PhoneBridge.send("soundStopped", "No se pudo iniciar el servicio")
            stopSelf()
            return START_NOT_STICKY
        }
        val code = intent?.getIntExtra("code", 0) ?: 0
        @Suppress("DEPRECATION")
        val data: Intent? = intent?.getParcelableExtra("data")
        if (data == null || running) return START_NOT_STICKY
        try {
            val mpm = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as MediaProjectionManager
            val mp = mpm.getMediaProjection(code, data) ?: throw IllegalStateException("sin permiso")
            projection = mp
            mp.registerCallback(object : MediaProjection.Callback() {
                override fun onStop() { stopSelf() }
            }, null)
            val cfg = AudioPlaybackCaptureConfiguration.Builder(mp)
                .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
                .addMatchingUsage(AudioAttributes.USAGE_GAME)
                .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
                .build()
            val fmt = AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT).setSampleRate(RATE)
                .setChannelMask(AudioFormat.CHANNEL_IN_STEREO).build()
            val min = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_STEREO, AudioFormat.ENCODING_PCM_16BIT)
            val rec = AudioRecord.Builder().setAudioFormat(fmt).setBufferSizeInBytes(maxOf(min * 2, 16384))
                .setAudioPlaybackCaptureConfig(cfg).build()
            record = rec
            val mf = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, RATE, 2)
            mf.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC)
            mf.setInteger(MediaFormat.KEY_BIT_RATE, 128000)
            mf.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 16384)
            val enc = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
            enc.configure(mf, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
            enc.start()
            codec = enc
            rec.startRecording()
            running = true
            PhoneBridge.send("soundStarted", null)
            worker = Thread({ loop(rec, enc) }, "wifidrop-sound").also { it.start() }
        } catch (e: Exception) {
            PhoneBridge.send("soundStopped", "Este teléfono no dejó capturar el sonido")
            stopSelf()
        }
        return START_NOT_STICKY
    }

    /** Cabecera ADTS: así cada cuadro AAC se entiende solo, como en una radio por internet. */
    private fun adts(len: Int): ByteArray {
        val full = len + 7
        val h = ByteArray(7)
        h[0] = 0xFF.toByte()
        h[1] = 0xF1.toByte()                              // MPEG-4, sin CRC
        h[2] = (((2 - 1) shl 6) or (4 shl 2) or (2 shr 2)).toByte() // AAC LC, 44100 Hz, 2 canales
        h[3] = (((2 and 3) shl 6) or (full shr 11)).toByte()
        h[4] = ((full and 0x7FF) shr 3).toByte()
        h[5] = (((full and 7) shl 5) or 0x1F).toByte()
        h[6] = 0xFC.toByte()
        return h
    }

    private fun loop(rec: AudioRecord, enc: MediaCodec) {
        val pcm = ByteArray(4096)
        val info = MediaCodec.BufferInfo()
        var pts = 0L
        val out = java.io.ByteArrayOutputStream()
        var lastSend = System.currentTimeMillis()
        try {
            while (running) {
                val n = rec.read(pcm, 0, pcm.size)
                if (n <= 0) { if (n < 0) break else continue }
                val i = enc.dequeueInputBuffer(10000)
                if (i >= 0) {
                    val b = enc.getInputBuffer(i)!!
                    b.clear()
                    b.put(pcm, 0, n)
                    enc.queueInputBuffer(i, 0, n, pts, 0)
                    pts += n * 1000000L / (RATE * 4)
                }
                while (true) {
                    val o = enc.dequeueOutputBuffer(info, 0)
                    if (o < 0) break
                    if (info.size > 0 && (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {
                        val b = enc.getOutputBuffer(o)!!
                        val frame = ByteArray(info.size)
                        b.position(info.offset)
                        b.get(frame)
                        out.write(adts(info.size))
                        out.write(frame)
                    }
                    enc.releaseOutputBuffer(o, false)
                }
                // se manda de a tandas (unas 8 por segundo): menos idas y vueltas con Flutter
                val now = System.currentTimeMillis()
                if (out.size() > 0 && now - lastSend >= 120) {
                    PhoneBridge.send("soundData", out.toByteArray())
                    out.reset()
                    lastSend = now
                }
            }
        } catch (e: Exception) {
        }
    }

    override fun onDestroy() {
        val was = running
        running = false
        try { worker?.join(500) } catch (e: Exception) { }
        try { record?.stop() } catch (e: Exception) { }
        try { record?.release() } catch (e: Exception) { }
        try { codec?.stop() } catch (e: Exception) { }
        try { codec?.release() } catch (e: Exception) { }
        try { projection?.stop() } catch (e: Exception) { }
        record = null
        codec = null
        projection = null
        if (was) PhoneBridge.send("soundStopped", null)
        super.onDestroy()
    }
}
