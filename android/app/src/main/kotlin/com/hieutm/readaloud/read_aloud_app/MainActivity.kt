package com.hieutm.readaloud.read_aloud_app

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.hieutm.readaloud/overlay"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getStatus" -> {
                        val svc = ReadAloudAccessibilityService.instance
                        result.success(
                            mapOf(
                                "overlayPermission" to Settings.canDrawOverlays(this),
                                "accessibilityEnabled" to (svc != null),
                                "overlayVisible" to (svc?.isOverlayVisible() == true),
                                "isPlaying" to (svc?.isCurrentlyPlaying() == true),
                                "speechRate" to (svc?.currentSpeechRate()?.toDouble() ?: -1.0)
                            )
                        )
                    }
                    "requestOverlayPermission" -> {
                        val intent = Intent(
                            Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                            Uri.parse("package:$packageName")
                        ).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
                        startActivity(intent)
                        result.success(true)
                    }
                    "openAccessibilitySettings" -> {
                        val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
                            .apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
                        startActivity(intent)
                        result.success(true)
                    }
                    "openAppDetails" -> {
                        val intent = Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.parse("package:$packageName")
                        ).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
                        startActivity(intent)
                        result.success(true)
                    }
                    "setOverlayVisible" -> {
                        val visible = call.argument<Boolean>("visible") ?: false
                        val svc = ReadAloudAccessibilityService.instance
                        if (svc == null) {
                            result.success(false)
                        } else {
                            result.success(svc.setOverlayVisible(visible))
                        }
                    }
                    "syncSettings" -> {
                        val prefs = getSharedPreferences(
                            ReadAloudAccessibilityService.PREFS_NAME,
                            Context.MODE_PRIVATE
                        )
                        prefs.edit().apply {
                            (call.argument<Double>("speechRate"))?.let { putFloat("speechRate", it.toFloat()) }
                            (call.argument<Double>("pitch"))?.let { putFloat("pitch", it.toFloat()) }
                            (call.argument<Boolean>("cleanStorySymbols"))?.let { putBoolean("cleanStorySymbols", it) }
                            (call.argument<Boolean>("startFromChapter"))?.let { putBoolean("startFromChapter", it) }
                            (call.argument<Boolean>("autoScroll"))?.let { putBoolean("autoScroll", it) }
                            (call.argument<Boolean>("autoNextChapter"))?.let { putBoolean("autoNextChapter", it) }
                            (call.argument<String>("selectedVoiceName"))?.let { putString("selectedVoiceName", it) }
                        }.apply()
                        ReadAloudAccessibilityService.instance?.loadSettings()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
