package com.alzheimers.care

import android.app.NotificationManager
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        AlertChannels.ensureCreated(this)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "memora/alert_settings")
            .setMethodCallHandler { call, result ->
                val manager = getSystemService(NotificationManager::class.java)
                when (call.method) {
                    "status" -> {
                        val power = getSystemService(PowerManager::class.java)
                        result.success(
                            mapOf(
                                "notificationsEnabled" to manager.areNotificationsEnabled(),
                                "dndAccess" to manager.isNotificationPolicyAccessGranted,
                                "emergencyBypassesDnd" to AlertChannels.emergencyBypassesDnd(this),
                                "ignoringBatteryOptimizations" to
                                    power.isIgnoringBatteryOptimizations(packageName),
                            ),
                        )
                    }
                    "openDndAccess" -> {
                        open(Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS))
                        result.success(null)
                    }
                    "openEmergencyChannel" -> {
                        open(
                            Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                                .putExtra(Settings.EXTRA_CHANNEL_ID, AlertChannels.EMERGENCY),
                        )
                        result.success(null)
                    }
                    "openBatterySettings" -> {
                        // The list where the user can let Memora run without
                        // battery limits, so Samsung and other phones do not
                        // hold back alerts. Needs no special permission.
                        open(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                        result.success(null)
                    }
                    "refreshChannels" -> {
                        AlertChannels.ensureCreated(this)
                        result.success(AlertChannels.emergencyBypassesDnd(this))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun open(intent: Intent) {
        try {
            startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (_: Exception) {
            startActivity(
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                    .setData(Uri.parse("package:$packageName"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        }
    }
}
