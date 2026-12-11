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
    /** Espejo: hay un cuadro en camino a la PC (no mandar otro hasta que llegue). */
    @Volatile var mirrorBusy = false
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
                // miniaturas chicas: 565 alcanza; para mostrar en pantalla grande, color completo
                inPreferredConfig = if (size > 600) android.graphics.Bitmap.Config.ARGB_8888 else android.graphics.Bitmap.Config.RGB_565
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
        bm.compress(android.graphics.Bitmap.CompressFormat.JPEG, if (size > 600) 88 else 78, os)
        bm.recycle()
        return os.toByteArray()
    }
}

/** Convierte PDFs y fotos en páginas JPEG listas para imprimir en la PC. */
object PrintPages {
    private val pool = java.util.concurrent.Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    fun make(ctx: Context, paths: List<String>, done: (List<String>?) -> Unit) {
        pool.execute {
            val out = try { build(ctx, paths) } catch (e: Throwable) { null }
            main.post { done(out) }
        }
    }

    private fun save(bm: android.graphics.Bitmap, dir: java.io.File, n: Int): String {
        val f = java.io.File(dir, "pagina_%03d.jpg".format(n))
        java.io.FileOutputStream(f).use { bm.compress(android.graphics.Bitmap.CompressFormat.JPEG, 90, it) }
        bm.recycle()
        return f.path
    }

    private fun build(ctx: Context, paths: List<String>): List<String> {
        val dir = java.io.File(ctx.cacheDir, "imprimir")
        dir.deleteRecursively()
        dir.mkdirs()
        val pages = mutableListOf<String>()
        for (path in paths) {
            if (path.lowercase().endsWith(".pdf")) {
                val fd = android.os.ParcelFileDescriptor.open(java.io.File(path), android.os.ParcelFileDescriptor.MODE_READ_ONLY)
                val r = android.graphics.pdf.PdfRenderer(fd)
                try {
                    for (i in 0 until r.pageCount) {
                        val page = r.openPage(i)
                        // ~200 ppp, con tope para no agotar memoria
                        var scale = 200f / 72f
                        val maxSide = maxOf(page.width, page.height) * scale
                        if (maxSide > 2600f) scale *= 2600f / maxSide
                        val bm = android.graphics.Bitmap.createBitmap(
                            (page.width * scale).toInt().coerceAtLeast(1), (page.height * scale).toInt().coerceAtLeast(1),
                            android.graphics.Bitmap.Config.ARGB_8888)
                        bm.eraseColor(android.graphics.Color.WHITE)
                        page.render(bm, null, null, android.graphics.pdf.PdfRenderer.Page.RENDER_MODE_FOR_PRINT)
                        page.close()
                        pages.add(save(bm, dir, pages.size))
                    }
                } finally {
                    r.close()
                    fd.close()
                }
            } else {
                val o = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
                android.graphics.BitmapFactory.decodeFile(path, o)
                if (o.outWidth <= 0) continue
                var s = 1
                while (maxOf(o.outWidth, o.outHeight) / (s * 2) >= 3000) s *= 2
                var bm = android.graphics.BitmapFactory.decodeFile(path, android.graphics.BitmapFactory.Options().apply { inSampleSize = s })
                    ?: continue
                val deg = try {
                    when (android.media.ExifInterface(path).getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, 1)) {
                        6 -> 90f; 3 -> 180f; 8 -> 270f; else -> 0f
                    }
                } catch (e: Exception) { 0f }
                if (deg != 0f) {
                    val m = android.graphics.Matrix().apply { postRotate(deg) }
                    val rb = android.graphics.Bitmap.createBitmap(bm, 0, 0, bm.width, bm.height, m, true)
                    if (rb !== bm) bm.recycle()
                    bm = rb
                }
                pages.add(save(bm, dir, pages.size))
            }
        }
        return pages
    }
}

/** Reproduce audio PCM a medida que llega (walkie-talkie). */
object PcmOut {
    private var track: android.media.AudioTrack? = null
    private var written = 0L
    private var rate = 16000
    private val worker = java.util.concurrent.Executors.newSingleThreadExecutor()

    fun start(rate: Int) {
        worker.execute {
            close()
            this.rate = rate
            written = 0
            val min = android.media.AudioTrack.getMinBufferSize(
                rate, android.media.AudioFormat.CHANNEL_OUT_MONO, android.media.AudioFormat.ENCODING_PCM_16BIT)
            val size = maxOf(min * 4, rate) // ~0,5 s de colchón
            track = if (Build.VERSION.SDK_INT >= 23) {
                android.media.AudioTrack.Builder()
                    .setAudioAttributes(AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
                    .setAudioFormat(android.media.AudioFormat.Builder()
                        .setSampleRate(rate)
                        .setEncoding(android.media.AudioFormat.ENCODING_PCM_16BIT)
                        .setChannelMask(android.media.AudioFormat.CHANNEL_OUT_MONO).build())
                    .setBufferSizeInBytes(size)
                    .setTransferMode(android.media.AudioTrack.MODE_STREAM)
                    .build()
            } else {
                @Suppress("DEPRECATION")
                android.media.AudioTrack(AudioManager.STREAM_MUSIC, rate, android.media.AudioFormat.CHANNEL_OUT_MONO,
                    android.media.AudioFormat.ENCODING_PCM_16BIT, size, android.media.AudioTrack.MODE_STREAM)
            }
            try { track?.play() } catch (e: Exception) { }
        }
    }

    fun write(b: ByteArray) {
        worker.execute {
            try {
                val n = track?.write(b, 0, b.size) ?: 0
                if (n > 0) written += n / 2
            } catch (e: Exception) { }
        }
    }

    /** Termina de sonar lo que quedó y libera. */
    fun stop() {
        worker.execute { close() }
    }

    private fun close() {
        val t = track ?: return
        track = null
        // esperar a que suene lo que ya está en el colchón (hasta 3 s)
        try {
            val left = written - (t.playbackHeadPosition.toLong() and 0xffffffffL)
            if (left > 0) Thread.sleep(minOf(3000L, left * 1000L / rate + 60))
        } catch (e: Exception) { }
        try { t.stop() } catch (e: Exception) { }
        try { t.release() } catch (e: Exception) { }
    }
}

/** Limpieza: permisos y cuánto ocupa la caché de cada app (Android no deja borrarla desde otra app). */
object CleanerNative {
    private val pool = java.util.concurrent.Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    fun hasAllFiles(ctx: Context): Boolean =
        if (Build.VERSION.SDK_INT >= 30) android.os.Environment.isExternalStorageManager()
        else ctx.checkSelfPermission(android.Manifest.permission.WRITE_EXTERNAL_STORAGE) == android.content.pm.PackageManager.PERMISSION_GRANTED

    fun hasUsage(ctx: Context): Boolean {
        val ops = ctx.getSystemService(Context.APP_OPS_SERVICE) as android.app.AppOpsManager
        @Suppress("DEPRECATION")
        val mode = ops.checkOpNoThrow(android.app.AppOpsManager.OPSTR_GET_USAGE_STATS, android.os.Process.myUid(), ctx.packageName)
        return mode == android.app.AppOpsManager.MODE_ALLOWED
    }

    /** Apps instaladas con su caché, de mayor a menor (necesita "Acceso a uso"). */
    fun appCaches(ctx: Context, done: (List<Map<String, Any>>?) -> Unit) {
        if (Build.VERSION.SDK_INT < 26 || !hasUsage(ctx)) { done(null); return }
        pool.execute {
            val out = mutableListOf<Map<String, Any>>()
            try {
                val ssm = ctx.getSystemService(Context.STORAGE_STATS_SERVICE) as android.app.usage.StorageStatsManager
                val pm = ctx.packageManager
                val user = android.os.Process.myUserHandle()
                @Suppress("DEPRECATION")
                for (app in pm.getInstalledApplications(0)) {
                    try {
                        val st = ssm.queryStatsForPackage(android.os.storage.StorageManager.UUID_DEFAULT, app.packageName, user)
                        if (st.cacheBytes < 1_000_000) continue // menos de 1 MB: no vale la pena
                        out.add(mapOf(
                            "pkg" to app.packageName,
                            "name" to pm.getApplicationLabel(app).toString(),
                            "cache" to st.cacheBytes,
                            "data" to st.dataBytes,
                            "app" to st.appBytes
                        ))
                    } catch (e: Exception) { }
                }
            } catch (e: Exception) { }
            out.sortByDescending { it["cache"] as Long }
            main.post { done(out) }
        }
    }
}

/** Despierta el celular a la hora de un envío programado (aunque esté con la pantalla apagada). */
class ScheduleAlarmReceiver : android.content.BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: android.content.Intent) {
        // mantener el procesador despierto un minuto para que alcance a mandar
        val pm = ctx.getSystemService(Context.POWER_SERVICE) as android.os.PowerManager
        pm.newWakeLock(android.os.PowerManager.PARTIAL_WAKE_LOCK, "wifidrop:programado").acquire(60_000)
        PhoneBridge.send("scheduledTick", null)
    }
}

object ScheduleAlarm {
    fun set(ctx: Context, atMs: Long) {
        val am = ctx.getSystemService(Context.ALARM_SERVICE) as android.app.AlarmManager
        val pi = android.app.PendingIntent.getBroadcast(ctx, 7313,
            android.content.Intent(ctx, ScheduleAlarmReceiver::class.java),
            android.app.PendingIntent.FLAG_UPDATE_CURRENT or android.app.PendingIntent.FLAG_IMMUTABLE)
        if (atMs <= 0) {
            am.cancel(pi)
            return
        }
        val exact = Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms()
        if (Build.VERSION.SDK_INT >= 23) {
            if (exact) am.setExactAndAllowWhileIdle(android.app.AlarmManager.RTC_WAKEUP, atMs, pi)
            else am.setAndAllowWhileIdle(android.app.AlarmManager.RTC_WAKEUP, atMs, pi)
        } else {
            am.setExact(android.app.AlarmManager.RTC_WAKEUP, atMs, pi)
        }
    }
}
