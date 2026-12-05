package org.morow.morow

import android.annotation.SuppressLint
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Android's default "Optimised" battery setting holds back GPS fixes
        // while the screen is locked, which leaves long straight lines in
        // recorded walks (roadmap item 11, confirmed by Chris 2026-12-04).
        // This channel lets the app check the setting and ask the user to
        // change it. Dart side: lib/location/battery_setting_service.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BATTERY_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isUnrestricted" -> result.success(isUnrestricted())
                    "requestUnrestricted" -> result.success(requestUnrestricted())
                    "openBatterySettings" -> result.success(openBatterySettings())
                    else -> result.notImplemented()
                }
            }
    }

    private fun isUnrestricted(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val power = getSystemService(POWER_SERVICE) as PowerManager
        return power.isIgnoringBatteryOptimizations(packageName)
    }

    // Allowed for activity trackers that record location with the screen
    // locked; needs REQUEST_IGNORE_BATTERY_OPTIMIZATIONS in the manifest.
    @SuppressLint("BatteryLife")
    private fun requestUnrestricted(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
            .setData(Uri.parse("package:$packageName"))
        return startSafely(intent)
    }

    // An app can't take the exemption back itself, so for "change it later"
    // the user goes to Android's own list.
    private fun openBatterySettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        return startSafely(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
    }

    // Some makers' Android versions leave these screens out.
    private fun startSafely(intent: Intent): Boolean =
        try {
            startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        }

    private companion object {
        const val BATTERY_CHANNEL = "org.morow.morow/battery"
    }
}
