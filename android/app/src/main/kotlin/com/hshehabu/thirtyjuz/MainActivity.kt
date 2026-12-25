package com.hshehabu.thirtyjuz

import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log
import android.media.AudioAttributes
import android.os.VibrationAttributes
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var camera: PageCamera? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Back from the recent apps is not a new tap on a widget's place.
        val again = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (again || savedInstanceState != null) intent.data = null
        super.onCreate(savedInstanceState)
        // Ask for the screen's fastest refresh rate (90 or 120 Hz where there
        // is one), so scrolling and page turns are as smooth as the phone allows.
        val current = display?.mode ?: return
        val fastest = display?.supportedModes
            ?.filter { it.physicalWidth == current.physicalWidth && it.physicalHeight == current.physicalHeight }
            ?.maxByOrNull { it.refreshRate } ?: return
        window.attributes = window.attributes.also { it.preferredDisplayModeId = fastest.modeId }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        camera = PageCamera(this, flutterEngine.renderer, flutterEngine.dartExecutor.binaryMessenger)
        // A short real vibration. Many phones ignore Android's haptic
        // feedback constants (Flutter's HapticFeedback) but play these.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "khatmah/haptics").setMethodCallHandler { call, result ->
            val vibrator = vibrator()
            if (vibrator == null || !vibrator.hasVibrator()) {
                result.success(false)
                return@setMethodCallHandler
            }
            try {
                val timings = (call.argument<List<Int>>("timings") ?: listOf(0, 30)).map { it.toLong() }.toLongArray()
                val effect = VibrationEffect.createWaveform(timings, -1)
                if (call.argument<Boolean>("strong") == true) {
                    // Felt at the phone's media strength: touch feedback is
                    // often set low (or off), which would make it too faint.
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        vibrator.vibrate(effect, VibrationAttributes.createForUsage(VibrationAttributes.USAGE_MEDIA))
                    } else {
                        @Suppress("DEPRECATION")
                        vibrator.vibrate(effect, AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build())
                    }
                } else {
                    vibrator.vibrate(effect)
                }
                result.success(true)
            } catch (e: Exception) {
                Log.w("KhatmahHaptics", "vibrate failed", e)
                result.error("vibrate", e.message, null)
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        camera?.dispose()
        camera = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        camera?.onPermission(requestCode, grantResults)
    }

    private fun vibrator(): Vibrator? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
}
