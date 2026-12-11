package com.proto.photoedit

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * One test hook, not a feature: `adb shell am start ... --es enhance_force fast`
 * (or `model`) picks the enhancer path for a measurement run. With no extra the
 * app makes its own decision, and nothing in the UI reads or shows this.
 */
class MainActivity : FlutterActivity() {
    private var pendingForce: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "photoedit/flags")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "enhanceForce" -> result.success(pendingForce ?: intent?.getStringExtra("enhance_force"))
                    // The GPU delegate is only worth offering when the GL driver
                    // is a real one. On a software driver it allocates host
                    // memory instead, which is how one screen open reached a
                    // gigabyte on an emulator.
                    "glRenderer" -> result.success(
                        try {
                            android.opengl.GLES20.glGetString(android.opengl.GLES20.GL_RENDERER)
                        } catch (e: Throwable) {
                            null
                        }
                    )
                    // The brand banner opens his Telegram channel. An https
                    // t.me link goes to the Telegram app when it is installed
                    // and to a browser when it is not; no new dependency.
                    "openUrl" -> {
                        val url = call.argument<String>("url")
                        if (url == null || !(url.startsWith("https://") || url.startsWith("http://"))) {
                            result.error("bad-url", "only http(s) links are opened", null)
                        } else {
                            try {
                                val view = android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse(url))
                                view.addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                                startActivity(view)
                                result.success(true)
                            } catch (e: Throwable) {
                                result.success(false)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        pendingForce = intent.getStringExtra("enhance_force")
    }
}
