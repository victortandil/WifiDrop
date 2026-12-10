package com.victortandil.wifidrop

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.pm.PackageManager
import android.content.Intent
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var lock: WifiManager.MulticastLock? = null
    private var channel: MethodChannel? = null
    private var pending: Map<String, Any?>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wifidrop/net")
        channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "acquireMulticastLock" -> {
                    if (lock == null) {
                        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                        lock = wm.createMulticastLock("wifidrop").apply {
                            setReferenceCounted(false)
                            acquire()
                        }
                    }
                    result.success(true)
                }
                "requestNotifPermission" -> {
                    if (Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                    ) {
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7)
                    }
                    result.success(true)
                }
                "notify" -> {
                    showNotification(
                        call.argument<Int>("id") ?: 1,
                        call.argument<String>("title") ?: "WiFiDrop",
                        call.argument<String>("body") ?: ""
                    )
                    result.success(true)
                }
                "takeShared" -> {
                    result.success(pending)
                    pending = null
                }
                else -> result.notImplemented()
            }
        }
        cleanOldShares()
        handleIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent)
    }

    override fun onDestroy() {
        lock?.release()
        super.onDestroy()
    }

    // ---------- Notificaciones ----------
    private fun showNotification(id: Int, title: String, body: String) {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel("wifidrop", "Recepción", NotificationManager.IMPORTANCE_HIGH)
            )
        }
        val open = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val piFlags = if (Build.VERSION.SDK_INT >= 23) {
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pi = PendingIntent.getActivity(this, 0, open, piFlags)
        val builder = if (Build.VERSION.SDK_INT >= 26) {
            Notification.Builder(this, "wifidrop")
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).setPriority(Notification.PRIORITY_HIGH)
        }
        builder.setSmallIcon(android.R.drawable.stat_sys_download_done)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setContentIntent(pi)
        try {
            nm.notify(id, builder.build())
        } catch (e: SecurityException) {
            // permiso de notificaciones denegado
        }
    }

    // ---------- Contenido compartido desde otras apps ----------
    private fun handleIntent(intent: Intent?) {
        if (intent == null) return
        val action = intent.action
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return
        intent.action = null // evitar reprocesarlo (por ejemplo, al rotar la pantalla)
        channel?.invokeMethod("sharedLoading", null)
        Thread {
            val data = try { extract(intent, action) } catch (e: Exception) { null }
            runOnUiThread {
                pending = data
                channel?.invokeMethod("sharedReady", null)
            }
        }.start()
    }

    private fun extract(intent: Intent, action: String): Map<String, Any?> {
        val uris = mutableListOf<Uri>()
        if (action == Intent.ACTION_SEND) {
            val u: Uri? = if (Build.VERSION.SDK_INT >= 33) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION") intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }
            if (u != null) uris.add(u)
        } else {
            val list: List<Uri>? = if (Build.VERSION.SDK_INT >= 33) {
                intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION") intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
            }
            if (list != null) uris.addAll(list)
        }

        val dir = File(File(cacheDir, "shared"), System.currentTimeMillis().toString()).apply { mkdirs() }
        val files = mutableListOf<Map<String, String>>()
        for (uri in uris) {
            try {
                val name = (displayName(uri) ?: "archivo").replace('/', '_')
                var out = File(dir, name)
                var i = 1
                while (out.exists()) {
                    val dot = name.lastIndexOf('.')
                    out = if (dot > 0) File(dir, "${name.substring(0, dot)} ($i)${name.substring(dot)}") else File(dir, "$name ($i)")
                    i++
                }
                contentResolver.openInputStream(uri)?.use { input ->
                    out.outputStream().use { input.copyTo(it, 1 shl 16) }
                }
                if (out.exists()) files.add(mapOf("path" to out.absolutePath, "name" to out.name))
            } catch (e: Exception) {
            }
        }
        val text = if (uris.isEmpty()) intent.getStringExtra(Intent.EXTRA_TEXT) else null
        return mapOf("files" to files, "text" to text)
    }

    private fun displayName(uri: Uri): String? {
        if (uri.scheme == "file") return uri.lastPathSegment
        val name: String? = try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            }
        } catch (e: Exception) {
            null
        }
        return name ?: uri.lastPathSegment
    }

    /** Borra copias de archivos compartidos de hace más de un día. */
    private fun cleanOldShares() {
        Thread {
            val limit = System.currentTimeMillis() - 24 * 60 * 60 * 1000
            File(cacheDir, "shared").listFiles()?.forEach {
                if (it.lastModified() < limit) it.deleteRecursively()
            }
        }.start()
    }
}
