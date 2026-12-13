package com.nurday.app

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.hardware.GeomagneticField
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FragmentActivity so the fingerprint/PIN dialog (local_auth) can show.
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Magnetic declination from Android's built-in World Magnetic Model,
        // so the live Qibla compass points to true north. Nothing leaves
        // the phone.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nurday/geomag")
            .setMethodCallHandler { call, result ->
                if (call.method == "declination") {
                    val lat = call.argument<Double>("lat") ?: 0.0
                    val lon = call.argument<Double>("lon") ?: 0.0
                    val field = GeomagneticField(
                        lat.toFloat(), lon.toFloat(), 0f, System.currentTimeMillis()
                    )
                    result.success(field.declination.toDouble())
                } else {
                    result.notImplemented()
                }
            }
        // Battery optimisation: whether Nurday is exempt, and a way to open
        // Android's own settings so the user can exempt it. Needs no
        // permission (REQUEST_IGNORE_BATTERY_OPTIMIZATIONS is not used).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nurday/battery")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isIgnoring" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                            result.success(pm.isIgnoringBatteryOptimizations(packageName))
                        } else {
                            result.success(true)
                        }
                    }
                    "open" -> result.success(openBatterySettings())
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Opens Nurday's App info page (Battery is there on Android 12 and
     * later) or the list of optimised apps, whichever the phone has.
     */
    private fun openBatterySettings(): Boolean {
        val appInfo = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", packageName, null),
        )
        val list = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
        val order = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            listOf(appInfo, list)
        } else {
            listOf(list, appInfo)
        }
        for (intent in order) {
            try {
                startActivity(intent)
                return true
            } catch (e: ActivityNotFoundException) {
                // Try the next screen.
            }
        }
        return false
    }
}
