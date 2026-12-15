package com.grindtracker.grind_tracker

import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, GrindWidget.CHANNEL)
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    GrindWidget.save(applicationContext, call.arguments as String)
                    result.success(null)
                }
                "launchedFromWidget" -> {
                    val fromWidget = intent?.getBooleanExtra(GrindWidget.EXTRA_OPEN_TIMER, false) == true
                    intent?.removeExtra(GrindWidget.EXTRA_OPEN_TIMER)
                    result.success(fromWidget)
                }
                else -> result.notImplemented()
            }
        }
        channel = ch
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.getBooleanExtra(GrindWidget.EXTRA_OPEN_TIMER, false)) {
            channel?.invokeMethod("openTimer", null)
        }
    }
}
