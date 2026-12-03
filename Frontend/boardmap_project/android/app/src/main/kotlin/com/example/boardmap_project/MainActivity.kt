package com.example.boardmap_project

import android.content.Context
import android.net.wifi.WifiManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    // Many Android devices filter incoming multicast packets to save battery. BoardMap
    // holds a MulticastLock only while it looks for the server over mDNS
    // (lib/services/connection/discovery_io.dart).
    private var multicastLock: WifiManager.MulticastLock? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "boardmap/network")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setMulticastLock" -> {
                        try {
                            setMulticastLock(call.argument<Boolean>("enabled") == true)
                            result.success(null)
                        } catch (error: Exception) {
                            result.error("multicast_lock", error.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun setMulticastLock(enabled: Boolean) {
        if (enabled) {
            val lock = multicastLock ?: (applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager)
                .createMulticastLock("boardmap-discovery")
                .apply { setReferenceCounted(false) }
                .also { multicastLock = it }
            if (!lock.isHeld) lock.acquire()
        } else {
            multicastLock?.takeIf { it.isHeld }?.release()
        }
    }

    override fun onDestroy() {
        multicastLock?.takeIf { it.isHeld }?.release()
        super.onDestroy()
    }
}
