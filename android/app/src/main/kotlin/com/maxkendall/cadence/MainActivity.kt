package com.maxkendall.cadence

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.maxkendall.cadence/widgets")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "read" -> result.success(JournalWidgets.read(this))
                    "write" -> {
                        JournalWidgets.write(this, call.arguments as String)
                        result.success(null)
                    }
                    "pin" -> {
                        val manager = AppWidgetManager.getInstance(this)
                        val type = when (call.arguments) {
                            "checklist" -> ChecklistWidget::class.java
                            "grid" -> GridWidget::class.java
                            else -> TodayWidget::class.java
                        }
                        result.success(Build.VERSION.SDK_INT >= 26 && manager.isRequestPinAppWidgetSupported &&
                            manager.requestPinAppWidget(ComponentName(this, type), null, null))
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
