package com.victortandil.wifidrop

import android.content.Context
import android.net.wifi.WifiManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var lock: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "wifidrop/net").setMethodCallHandler { call, result ->
            if (call.method == "acquireMulticastLock") {
                if (lock == null) {
                    val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                    lock = wm.createMulticastLock("wifidrop").apply {
                        setReferenceCounted(false)
                        acquire()
                    }
                }
                result.success(true)
            } else {
                result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        lock?.release()
        super.onDestroy()
    }
}
