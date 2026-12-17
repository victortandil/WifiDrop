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
import android.os.PowerManager
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Locks de red/CPU a nivel de proceso: sobreviven a que se cierre la pantalla. */
object NetLocks {
    var multicast: WifiManager.MulticastLock? = null
    var wake: PowerManager.WakeLock? = null
    var wifi: WifiManager.WifiLock? = null
}

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var mirrorResult: MethodChannel.Result? = null
    private var soundResult: MethodChannel.Result? = null
    private var photoResult: MethodChannel.Result? = null
    private var photoFile: File? = null

    /// Abre la cámara del teléfono para sacar una foto (queda en la caché de la app).
    private fun launchCamera() {
        val r = photoResult ?: return
        try {
            val dir = File(cacheDir, "fotos").apply { mkdirs() }
            // las fotos viejas (más de un día) se van: ya se enviaron o se descartaron
            try { dir.listFiles()?.forEach { if (System.currentTimeMillis() - it.lastModified() > 86400000L) it.delete() } } catch (e: Exception) { }
            val f = File(dir, "foto_${System.currentTimeMillis()}.jpg")
            photoFile = f
            val uri = FileProvider.getUriForFile(this, "$packageName.wifidrop.files", f)
            val i = Intent(android.provider.MediaStore.ACTION_IMAGE_CAPTURE)
                .putExtra(android.provider.MediaStore.EXTRA_OUTPUT, uri)
                .addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            i.clipData = android.content.ClipData.newRawUri("", uri)
            @Suppress("DEPRECATION")
            startActivityForResult(i, 7313)
        } catch (e: Exception) {
            photoResult = null
            try { r.success(null) } catch (x: Exception) { }
        }
    }

    @Deprecated("API de actividad clásica, alcanza para pedir el permiso de captura")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == 7312) {
            val r = soundResult
            soundResult = null
            if (resultCode == RESULT_OK && data != null) {
                try {
                    val i = Intent(this, SoundService::class.java).putExtra("code", resultCode).putExtra("data", data)
                    if (android.os.Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
                    r?.success("ok")
                } catch (e: Exception) {
                    r?.success("error")
                }
            } else {
                r?.success("denied")
            }
            return
        }
        if (requestCode == 7313) {
            val r = photoResult
            photoResult = null
            val f = photoFile
            photoFile = null
            try {
                r?.success(if (resultCode == RESULT_OK && f != null && f.exists() && f.length() > 0) f.absolutePath else null)
            } catch (e: Exception) { }
            return
        }
        if (requestCode == 7311) {
            val r = mirrorResult
            mirrorResult = null
            if (resultCode == RESULT_OK && data != null) {
                val i = Intent(this, MirrorService::class.java).putExtra("code", resultCode).putExtra("data", data)
                if (android.os.Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
                r?.success(true)
            } else {
                r?.success(false)
            }
            return
        }
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    // El motor de Flutter (con el servidor de recepción) se guarda en caché y no se
    // destruye al cerrar la pantalla; el servicio en primer plano mantiene vivo el proceso.
    override fun provideFlutterEngine(context: Context): FlutterEngine {
        val cache = FlutterEngineCache.getInstance()
        cache.get("main")?.let { return it }
        val engine = FlutterEngine(context.applicationContext)
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        cache.put("main", engine)
        return engine
    }

    override fun shouldDestroyEngineWithHost(): Boolean = false
    private var pending: Map<String, Any?>? = null
    private var pendingLink: String? = null
    private var pendingQuick: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wifidrop/net")
        channel = ch
        PhoneBridge.channel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "acquireMulticastLock" -> {
                    if (NetLocks.multicast == null) {
                        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                        NetLocks.multicast = wm.createMulticastLock("wifidrop").apply {
                            setReferenceCounted(false)
                            acquire()
                        }
                    }
                    result.success(true)
                }
                "startBgService" -> {
                    val i = Intent(this, WifiDropService::class.java)
                        .putExtra("keepAwake", call.argument<Boolean>("keepAwake") ?: true)
                    try {
                        if (Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "stopBgService" -> {
                    stopService(Intent(this, WifiDropService::class.java))
                    result.success(true)
                }
                "setBusy" -> {
                    // Mantener la CPU despierta solo mientras hay transferencias (pantalla apagada)
                    val busy = call.arguments as? Boolean ?: false
                    if (busy) {
                        if (NetLocks.wake == null) {
                            val pm = applicationContext.getSystemService(Context.POWER_SERVICE) as PowerManager
                            NetLocks.wake = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "wifidrop:transfer").apply {
                                setReferenceCounted(false)
                            }
                        }
                        NetLocks.wake?.acquire(2 * 60 * 60 * 1000L)
                        // WiFi a toda potencia solo mientras se transfiere (tenerlo siempre así gasta mucha batería)
                        try {
                            if (NetLocks.wifi == null) {
                                val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                                @Suppress("DEPRECATION")
                                NetLocks.wifi = wm.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "wifidrop:transfer").apply { setReferenceCounted(false) }
                            }
                            NetLocks.wifi?.acquire()
                        } catch (e: Exception) { }
                    } else {
                        NetLocks.wake?.let { if (it.isHeld) it.release() }
                        try { NetLocks.wifi?.let { if (it.isHeld) it.release() } } catch (e: Exception) { }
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
                "updateStatus" -> {
                    // Progreso de transferencias en la notificación (la fija si el servicio está activo)
                    val title = call.argument<String>("title") ?: "WiFiDrop"
                    val text = call.argument<String>("text") ?: ""
                    val progress = call.argument<Int>("progress") ?: 0
                    val max = call.argument<Int>("max") ?: 0
                    val active = call.argument<Boolean>("active") ?: false
                    val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                    try {
                        if (WifiDropService.running) {
                            nm.notify(
                                WifiDropService.NOTIF_ID,
                                WifiDropService.build(this, title, text, progress, max, true)
                            )
                        } else if (active) {
                            nm.notify(43, WifiDropService.build(this, title, text, progress, max, false))
                        } else {
                            nm.cancel(43)
                        }
                    } catch (e: SecurityException) {
                    }
                    result.success(true)
                }
                "openFolder" -> {
                    // Abrir la carpeta en el administrador de archivos (si el teléfono lo permite)
                    val path = call.argument<String>("path") ?: ""
                    val root = "/storage/emulated/0/"
                    var ok = false
                    if (path.startsWith(root)) {
                        try {
                            val docId = "primary:" + path.removePrefix(root)
                            val uri = android.provider.DocumentsContract.buildDocumentUri(
                                "com.android.externalstorage.documents", docId
                            )
                            val i = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, android.provider.DocumentsContract.Document.MIME_TYPE_DIR)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(i)
                            ok = true
                        } catch (e: Exception) {
                        }
                    }
                    if (!ok) {
                        // Alternativa: la vista de Descargas del sistema
                        try {
                            startActivity(Intent(android.app.DownloadManager.ACTION_VIEW_DOWNLOADS)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                            ok = true
                        } catch (e: Exception) {
                        }
                    }
                    result.success(ok)
                }
                "installApk" -> {
                    // Abrir el instalador de Android (pide "Instalar apps desconocidas" si hace falta)
                    val path = call.argument<String>("path") ?: ""
                    try {
                        if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                            startActivity(
                                Intent(
                                    android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName")
                                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            )
                            result.success("permission")
                        } else {
                            val uri = FileProvider.getUriForFile(this, "$packageName.wifidrop.files", File(path))
                            startActivity(Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                            })
                            result.success("ok")
                        }
                    } catch (e: Exception) {
                        result.success("error: ${e.message}")
                    }
                }
                "isIgnoringBattery" -> {
                    val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                    result.success(Build.VERSION.SDK_INT < 23 || pm.isIgnoringBatteryOptimizations(packageName))
                }
                "requestIgnoreBattery" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= 23) {
                            @Suppress("BatteryLife")
                            startActivity(
                                Intent(
                                    android.provider.Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                                    Uri.parse("package:$packageName")
                                )
                            )
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "pcmStart" -> {
                    PcmOut.start(call.argument<Int>("rate") ?: 16000)
                    result.success(true)
                }
                "pcmWrite" -> {
                    call.argument<ByteArray>("data")?.let { PcmOut.write(it) }
                    result.success(true)
                }
                "pcmStop" -> {
                    PcmOut.stop()
                    result.success(true)
                }
                "printPages" -> {
                    val paths = call.argument<List<String>>("paths") ?: emptyList()
                    PrintPages.make(applicationContext, paths) { result.success(it) }
                }
                "mirrorStart" -> {
                    if (android.os.Build.VERSION.SDK_INT < 21) { result.success(false); return@setMethodCallHandler }
                    MirrorService.width = call.argument<Int>("width") ?: 720
                    val mpm = getSystemService(android.content.Context.MEDIA_PROJECTION_SERVICE) as android.media.projection.MediaProjectionManager
                    mirrorResult = result
                    @Suppress("DEPRECATION")
                    startActivityForResult(mpm.createScreenCaptureIntent(), 7311)
                }
                "soundStart" -> {
                    // hace falta Android 10 y el permiso de grabar audio (Android lo exige para copiar el sonido)
                    if (android.os.Build.VERSION.SDK_INT < 29) { result.success("old"); return@setMethodCallHandler }
                    if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 11)
                        result.success("mic")
                        return@setMethodCallHandler
                    }
                    val mpm = getSystemService(android.content.Context.MEDIA_PROJECTION_SERVICE) as android.media.projection.MediaProjectionManager
                    soundResult = result
                    @Suppress("DEPRECATION")
                    startActivityForResult(mpm.createScreenCaptureIntent(), 7312)
                }
                "soundStop" -> {
                    try { startService(Intent(this, SoundService::class.java).setAction(SoundService.ACTION_STOP)) } catch (e: Exception) { }
                    result.success(true)
                }
                "soundNow" -> result.success(SoundService.nowPlaying(applicationContext))
                "mirrorStop" -> {
                    try { startService(Intent(this, MirrorService::class.java).setAction(MirrorService.ACTION_STOP)) } catch (e: Exception) { }
                    result.success(true)
                }
                "mirrorReady" -> {
                    PhoneBridge.mirrorBusy = false
                    result.success(true)
                }
"abi" -> result.success(android.os.Build.SUPPORTED_ABIS.firstOrNull() ?: "")
                "selftestMode" -> result.success(intent?.getStringExtra("wd_selftest"))
                "keepScreenOn" -> {
                    if (call.argument<Boolean>("on") == true) window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    else window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    result.success(true)
                }
                "scheduleAlarm" -> {
                    try { ScheduleAlarm.set(applicationContext, (call.argument<Number>("at") ?: 0).toLong()) } catch (e: Exception) { }
                    result.success(true)
                }
                "cleanerStatus" -> {
                    result.success(mapOf(
                        "allFiles" to CleanerNative.hasAllFiles(applicationContext),
                        "usage" to CleanerNative.hasUsage(applicationContext),
                        "root" to android.os.Environment.getExternalStorageDirectory().path,
                        "sdk" to android.os.Build.VERSION.SDK_INT
                    ))
                }
                "requestAllFiles" -> {
                    try {
                        if (android.os.Build.VERSION.SDK_INT >= 30) {
                            startActivity(Intent(android.provider.Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                                android.net.Uri.parse("package:$packageName")))
                        } else {
                            requestPermissions(arrayOf(android.Manifest.permission.WRITE_EXTERNAL_STORAGE,
                                android.Manifest.permission.READ_EXTERNAL_STORAGE), 7312)
                        }
                    } catch (e: Exception) { }
                    result.success(true)
                }
                "requestUsage" -> {
                    try { startActivity(Intent(android.provider.Settings.ACTION_USAGE_ACCESS_SETTINGS)) } catch (e: Exception) { }
                    result.success(true)
                }
                "appCaches" -> CleanerNative.appCaches(applicationContext) { result.success(it) }
                "openAppDetails" -> {
                    try {
                        startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            android.net.Uri.parse("package:" + (call.argument<String>("pkg") ?: packageName))))
                    } catch (e: Exception) { }
                    result.success(true)
                }
                "openStorageManager" -> {
                    try {
                        val i = if (android.os.Build.VERSION.SDK_INT >= 25) Intent(android.os.storage.StorageManager.ACTION_MANAGE_STORAGE)
                                else Intent(android.provider.Settings.ACTION_INTERNAL_STORAGE_SETTINGS)
                        startActivity(i)
                    } catch (e: Exception) {
                        try { startActivity(Intent(android.provider.Settings.ACTION_INTERNAL_STORAGE_SETTINGS)) } catch (e2: Exception) { }
                    }
                    result.success(true)
                }
                "minimize" -> {
                    moveTaskToBack(true)
                    result.success(true)
                }
                "exitApp" -> {
                    // Cerrar del todo: servicio, motor en caché, ventana y proceso
                    result.success(true)
                    try { stopService(Intent(this, WifiDropService::class.java)) } catch (e: Exception) { }
                    try { Ringer.stopRing(applicationContext) } catch (e: Exception) { }
                    android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
                        try { finishAndRemoveTask() } catch (e: Exception) { }
                        try {
                            FlutterEngineCache.getInstance().get("main")?.destroy()
                            FlutterEngineCache.getInstance().remove("main")
                        } catch (e: Exception) { }
                        android.os.Process.killProcess(android.os.Process.myPid())
                    }, 250)
                }
                "deviceStatus" -> {
                    try {
                        val b = registerReceiver(null, android.content.IntentFilter(Intent.ACTION_BATTERY_CHANGED))
                        val level = b?.getIntExtra(android.os.BatteryManager.EXTRA_LEVEL, -1) ?: -1
                        val scale = b?.getIntExtra(android.os.BatteryManager.EXTRA_SCALE, 100) ?: 100
                        val plugged = b?.getIntExtra(android.os.BatteryManager.EXTRA_PLUGGED, 0) ?: 0
                        val st = android.os.StatFs(android.os.Environment.getExternalStorageDirectory().path)
                        result.success(mapOf(
                            "level" to if (level >= 0 && scale > 0) level * 100 / scale else -1,
                            "charging" to (plugged != 0),
                            "free" to st.availableBytes,
                            "total" to st.totalBytes
                        ))
                    } catch (e: Exception) {
                        result.success(null)
                    }
                }
                "thumb" -> {
                    val path = call.argument<String>("path") ?: ""
                    NativeThumbs.make(path, call.argument<Int>("size") ?: 240) { result.success(it) }
                }
                "ring" -> {
                    try {
                        if (call.argument<Boolean>("on") == true) Ringer.startRing(applicationContext)
                        else Ringer.stopRing(applicationContext)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "callIncoming" -> {
                    CallKit.incoming(applicationContext, call.argument<String>("name") ?: "Llamada", call.argument<Boolean>("video") == true)
                    result.success(true)
                }
                "callStop" -> {
                    CallKit.stop(applicationContext)
                    // ya no hace falta mostrarse sobre la pantalla bloqueada
                    intent?.removeExtra("wd_call")
                    if (Build.VERSION.SDK_INT >= 27) {
                        setShowWhenLocked(false)
                        setTurnScreenOn(false)
                    }
                    result.success(true)
                }
                "callActive" -> {
                    val on = call.argument<Boolean>("on") == true
                    val video = call.argument<Boolean>("video") == true
                    pipAllowed = on && video
                    // cortaron estando en la ventanita: se cierra la ventanita y la app queda minimizada
                    if (!on && Build.VERSION.SDK_INT >= 24 && isInPictureInPictureMode) {
                        try { moveTaskToBack(true) } catch (e: Exception) { }
                    }
                    try {
                        val i = Intent(applicationContext, CallService::class.java)
                        if (on) {
                            i.putExtra("video", video)
                            if (Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
                        } else {
                            i.action = "stop"
                            startService(i)
                        }
                    } catch (e: Exception) {
                    }
                    if (Build.VERSION.SDK_INT >= 31) {
                        try {
                            setPictureInPictureParams(android.app.PictureInPictureParams.Builder()
                                .setAspectRatio(android.util.Rational(3, 4)).setAutoEnterEnabled(pipAllowed).build())
                        } catch (e: Exception) {
                        }
                    }
                    result.success(true)
                }
                "pipHold" -> {
                    // mientras se abre algo del sistema (permiso de pantalla, elegir archivo) no se achica
                    pipHold = call.argument<Boolean>("on") == true
                    if (Build.VERSION.SDK_INT >= 31) {
                        try {
                            setPictureInPictureParams(android.app.PictureInPictureParams.Builder()
                                .setAspectRatio(android.util.Rational(3, 4)).setAutoEnterEnabled(pipAllowed && !pipHold).build())
                        } catch (e: Exception) {
                        }
                    }
                    result.success(true)
                }
                "biometric" -> {
                    if (Build.VERSION.SDK_INT < 28) { result.success("none"); return@setMethodCallHandler }
                    var replied = false
                    fun reply(v: String) { if (!replied) { replied = true; try { result.success(v) } catch (e: Exception) { } } }
                    try {
                        val ex = mainExecutor
                        val b = android.hardware.biometrics.BiometricPrompt.Builder(this)
                            .setTitle("WiFiDrop").setSubtitle("Desbloqueá para entrar")
                        if (Build.VERSION.SDK_INT >= 30) {
                            b.setAllowedAuthenticators(android.hardware.biometrics.BiometricManager.Authenticators.BIOMETRIC_WEAK or
                                android.hardware.biometrics.BiometricManager.Authenticators.DEVICE_CREDENTIAL)
                        } else {
                            b.setNegativeButton("Usar la clave de la app", ex) { _, _ -> reply("fail") }
                        }
                        b.build().authenticate(android.os.CancellationSignal(), ex, object : android.hardware.biometrics.BiometricPrompt.AuthenticationCallback() {
                            override fun onAuthenticationSucceeded(r: android.hardware.biometrics.BiometricPrompt.AuthenticationResult?) { reply("ok") }
                            override fun onAuthenticationError(code: Int, msg: CharSequence?) {
                                // 11: sin huellas cargadas · 12: sin lector · 14: el teléfono no tiene bloqueo
                                reply(if (code == 11 || code == 12 || code == 14) "none" else "fail")
                            }
                        })
                    } catch (e: Exception) {
                        reply("none")
                    }
                }
                "location" -> {
                    if (LocateKit.hasPermission(applicationContext)) {
                        LocateKit.locate(applicationContext) { m -> try { result.success(m) } catch (e: Exception) { } }
                    } else if (Build.VERSION.SDK_INT >= 23) {
                        locResult = result
                        requestPermissions(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION), 9)
                    } else {
                        result.success(null)
                    }
                }
                "canFullScreen" -> result.success(CallKit.canFullScreen(applicationContext))
                "openFullScreenSettings" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= 34) {
                            startActivity(Intent(android.provider.Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, Uri.parse("package:$packageName")))
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "shareServiceStart" -> {
                    try {
                        val i = Intent(this, ScreenShareService::class.java)
                        if (Build.VERSION.SDK_INT >= 26) startForegroundService(i) else startService(i)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "shareServiceStop" -> {
                    try { startService(Intent(this, ScreenShareService::class.java).setAction("stop")) } catch (e: Exception) { }
                    result.success(true)
                }
                "notifAccessEnabled" -> {
                    val list = android.provider.Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: ""
                    result.success(list.contains(packageName))
                }
                "openNotifAccess" -> {
                    try {
                        startActivity(Intent("android.settings.ACTION_NOTIFICATION_LISTENER_SETTINGS"))
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "cancelNotification" -> {
                    val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                    nm.cancel(call.argument<Int>("id") ?: 0)
                    result.success(true)
                }
                "requestMediaPermission" -> {
                    val perms = if (Build.VERSION.SDK_INT >= 33) {
                        arrayOf(
                            "android.permission.READ_MEDIA_IMAGES",
                            "android.permission.READ_MEDIA_VIDEO",
                            "android.permission.READ_MEDIA_AUDIO"
                        )
                    } else {
                        arrayOf(Manifest.permission.READ_EXTERNAL_STORAGE)
                    }
                    val missing = perms.filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
                    if (missing.isNotEmpty() && Build.VERSION.SDK_INT >= 23) requestPermissions(missing.toTypedArray(), 8)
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
                "compressVideo" -> {
                    val input = call.argument<String>("input")
                    val output = call.argument<String>("output")
                    if (input == null || output == null) {
                        result.success(null)
                    } else {
                        runOnUiThread {
                            VideoCompressor.compress(applicationContext, input, output) { path ->
                                runOnUiThread { result.success(path) }
                            }
                        }
                    }
                }
                "shareText" -> {
                    val text = call.argument<String>("text") ?: ""
                    val send = Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_TEXT, text)
                    }
                    startActivity(Intent.createChooser(send, "Invitar a WiFiDrop"))
                    result.success(true)
                }
                "shareFile" -> {
                    val path = call.argument<String>("path")
                    try {
                        val file = File(path!!)
                        val uri = FileProvider.getUriForFile(this, "$packageName.wifidrop.files", file)
                        val ext = file.extension.lowercase()
                        val mime = android.webkit.MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: "*/*"
                        val send = Intent(Intent.ACTION_SEND).apply {
                            type = mime
                            putExtra(Intent.EXTRA_STREAM, uri)
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivity(Intent.createChooser(send, "Compartir"))
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                "apkPath" -> {
                    Thread {
                        val path = try { copyOwnApk().absolutePath } catch (e: Exception) { null }
                        runOnUiThread { result.success(path) }
                    }.start()
                }
                "shareApk" -> {
                    Thread {
                        val file = try { copyOwnApk() } catch (e: Exception) { null }
                        runOnUiThread {
                            if (file == null) {
                                result.success(false)
                            } else {
                                val uri = FileProvider.getUriForFile(this, "$packageName.wifidrop.files", file)
                                val send = Intent(Intent.ACTION_SEND).apply {
                                    type = "application/vnd.android.package-archive"
                                    putExtra(Intent.EXTRA_STREAM, uri)
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }
                                startActivity(Intent.createChooser(send, "Enviar WiFiDrop"))
                                result.success(true)
                            }
                        }
                    }.start()
                }
                "videoThumb" -> {
                    // una imagen del video (para mostrarlo en el chat): queda guardada en la caché
                    val path = call.argument<String>("path") ?: ""
                    Thread {
                        var out: String? = null
                        try {
                            val src = File(path)
                            val dir = File(cacheDir, "vthumbs")
                            dir.mkdirs()
                            val dst = File(dir, "${(path + src.length() + src.lastModified()).hashCode()}.jpg")
                            if (dst.exists() && dst.length() > 0) {
                                out = dst.absolutePath
                            } else if (src.exists()) {
                                val mmr = android.media.MediaMetadataRetriever()
                                try {
                                    mmr.setDataSource(path)
                                    val bmp = mmr.getFrameAtTime(1000000L) ?: mmr.frameAtTime
                                    if (bmp != null) {
                                        val w = 480
                                        val h = Math.max(1, bmp.height * w / Math.max(1, bmp.width))
                                        val small = android.graphics.Bitmap.createScaledBitmap(bmp, w, h, true)
                                        dst.outputStream().use { small.compress(android.graphics.Bitmap.CompressFormat.JPEG, 80, it) }
                                        out = dst.absolutePath
                                    }
                                } finally {
                                    try { mmr.release() } catch (e: Throwable) {}
                                }
                            }
                        } catch (e: Throwable) {}
                        runOnUiThread { result.success(out) }
                    }.start()
                }
                "mobileData" -> {
                    // datos móviles que usó ESTA app desde el momento indicado (-1 si el teléfono no lo informa)
                    val since = (call.argument<Number>("since") ?: 0).toLong()
                    Thread {
                        var total = -1L
                        try {
                            if (Build.VERSION.SDK_INT >= 23) {
                                val nsm = getSystemService(Context.NETWORK_STATS_SERVICE) as android.app.usage.NetworkStatsManager
                                @Suppress("DEPRECATION")
                                val st = nsm.queryDetailsForUid(android.net.ConnectivityManager.TYPE_MOBILE, null, since, System.currentTimeMillis() + 3600000L, android.os.Process.myUid())
                                val b = android.app.usage.NetworkStats.Bucket()
                                total = 0L
                                while (st.hasNextBucket()) {
                                    st.getNextBucket(b)
                                    total += b.rxBytes + b.txBytes
                                }
                                st.close()
                            }
                        } catch (e: Exception) {
                            total = -1L
                        }
                        runOnUiThread { try { result.success(total) } catch (e: Exception) { } }
                    }.start()
                }
                "takePhoto" -> {
                    try { photoResult?.success(null) } catch (e: Exception) { }
                    photoResult = result
                    if (Build.VERSION.SDK_INT >= 23 && checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
                        requestPermissions(arrayOf(Manifest.permission.CAMERA), 13)
                    } else {
                        launchCamera()
                    }
                }
                "widgetData" -> {
                    WiFiDropWidget.save(this, call.arguments as? String ?: "{}")
                    result.success(true)
                }
                "takeQuick" -> {
                    result.success(pendingQuick)
                    pendingQuick = null
                }
                "takeLink" -> {
                    result.success(pendingLink)
                    pendingLink = null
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

    /// Abierta por una llamada: se muestra sobre la pantalla bloqueada y la prende.
    private fun callWindow(intent: Intent?) {
        if (intent?.getBooleanExtra("wd_call", false) != true) return
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(android.view.WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or android.view.WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        }
    }

    private var locResult: MethodChannel.Result? = null

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 13) {
            if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
                launchCamera()
            } else {
                val r = photoResult
                photoResult = null
                try { r?.success(null) } catch (e: Exception) { }
            }
            return
        }
        if (requestCode != 9) return
        val r = locResult ?: return
        locResult = null
        if (LocateKit.hasPermission(applicationContext)) {
            LocateKit.locate(applicationContext) { m -> try { r.success(m) } catch (e: Exception) { } }
        } else {
            try { r.success(mapOf("denied" to true)) } catch (e: Exception) { }
        }
    }

    /// En una videollamada, al salir de la app queda una ventanita con el video (como WhatsApp).
    private var pipAllowed = false
    private var pipHold = false

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (!pipAllowed || pipHold || Build.VERSION.SDK_INT < 26 || Build.VERSION.SDK_INT >= 31) return
        try {
            enterPictureInPictureMode(android.app.PictureInPictureParams.Builder().setAspectRatio(android.util.Rational(3, 4)).build())
        } catch (e: Exception) {
        }
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: android.content.res.Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        channel?.invokeMethod("pip", isInPictureInPictureMode)
    }

    override fun onResume() {
        super.onResume()
        callWindow(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        callWindow(intent)
        setIntent(intent)
        handleIntent(intent)
    }


    /** Copia el instalador de esta misma app a la caché (para compartirlo o servirlo por la red). */
    private fun copyOwnApk(): File {
        val src = File(applicationInfo.sourceDir)
        val dir = File(cacheDir, "apk").apply { mkdirs() }
        val out = File(dir, "WiFiDrop.apk")
        if (!out.exists() || out.length() != src.length() || out.lastModified() < src.lastModified()) {
            src.inputStream().use { input -> out.outputStream().use { input.copyTo(it, 1 shl 16) } }
        }
        return out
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
        builder.setSmallIcon(R.drawable.ic_qs_wifidrop)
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
        // Botón de ajustes rápidos o widget
        intent.getStringExtra("wifidrop_quick")?.let {
            pendingQuick = it
            intent.removeExtra("wifidrop_quick")
            channel?.invokeMethod("quickReady", null)
            return
        }
        // Enlace wifidrop://connect?host=…&port=… (desde la página web de otro dispositivo)
        val data = intent.data
        if (intent.action == Intent.ACTION_VIEW && data != null && data.scheme == "wifidrop") {
            pendingLink = data.toString()
            intent.data = null
            channel?.invokeMethod("linkReady", null)
            return
        }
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
