package com.hieutm.readaloud.read_aloud_app

import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var screenChannel: MethodChannel? = null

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
