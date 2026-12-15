package com.hieutm.readaloud.read_aloud_app

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val REQ_POST_NOTIFICATIONS = 1001
    }

    private var screenChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_POST_NOTIFICATIONS)
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.hieutm.vocabook/screen")
        screenChannel = channel

        MediaPlaybackService.onMediaAction = { action ->
            runOnUiThread {
                screenChannel?.invokeMethod("onMediaAction", action)
            }
        }

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "setKeepScreenOn" -> {
                    val enable = call.argument<Boolean>("enable") ?: false
                    runOnUiThread {
                        if (enable) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                    }
                    result.success(true)
                }
                "setBackgroundAudio" -> {
                    val enable = call.argument<Boolean>("enable") ?: false
                    val isPlaying = call.argument<Boolean>("isPlaying") ?: true
                    val title = call.argument<String>("title") ?: "Đang đọc truyện nền"
                    runCatching {
                        if (enable) {
                            MediaPlaybackService.start(this, title, isPlaying)
                        } else {
                            MediaPlaybackService.stop(this)
                        }
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        MediaPlaybackService.onMediaAction = null
        screenChannel = null
        super.onDestroy()
    }
}
