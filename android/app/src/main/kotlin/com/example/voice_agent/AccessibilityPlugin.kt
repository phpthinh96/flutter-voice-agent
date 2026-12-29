package com.example.voice_agent

import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Thin native wrapper around the Android [AccessibilityService].
 *
 * All parsing and formatting of the node tree happens on the Dart side
 * (see `lib/device_control.dart`); this plugin only forwards calls and
 * returns raw node payloads so the logic stays unit-testable.
 */
class AccessibilityPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "device_control"
    }

    private var channel: MethodChannel? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val pluginChannel = MethodChannel(binding.binaryMessenger, CHANNEL)
        pluginChannel.setMethodCallHandler(this)
        channel = pluginChannel
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        // Resolved per call: the accessibility service may be enabled long
        // after the Flutter engine (and therefore the plugin) was created.
        val active = VoiceAccessibilityService.instance
        when (call.method) {
            "isEnabled" -> {
                result.success(active?.isRunning == true)
            }
            "launchApp" -> {
                val packageName = call.argument<String>("packageName")
                if (packageName == null) {
                    result.error("invalid_arguments", "packageName is required", null)
                    return
                }
                if (!ensureEnabled(result)) return
                if (active!!.launchApp(packageName)) {
                    result.success(null)
                } else {
                    result.error("launch_failed", "No launchable activity found for $packageName", null)
                }
            }
            "readScreen" -> {
                if (!ensureEnabled(result)) return
                result.success(active!!.readScreenPayload())
            }
            "tap" -> {
                if (!ensureEnabled(result)) return
                val x = call.argument<Double>("x") ?: 0.0
                val y = call.argument<Double>("y") ?: 0.0
                if (active!!.tap(x, y)) {
                    result.success(null)
                } else {
                    result.error("gesture_failed", "Gesture could not be dispatched", null)
                }
            }
            "swipe" -> {
                if (!ensureEnabled(result)) return
                val x1 = call.argument<Double>("x1") ?: 0.0
                val y1 = call.argument<Double>("y1") ?: 0.0
                val x2 = call.argument<Double>("x2") ?: 0.0
                val y2 = call.argument<Double>("y2") ?: 0.0
                if (active!!.swipe(x1, y1, x2, y2)) {
                    result.success(null)
                } else {
                    result.error("gesture_failed", "Gesture could not be dispatched", null)
                }
            }
            "typeText" -> {
                if (!ensureEnabled(result)) return
                val text = call.argument<String>("text")
                if (text == null) {
                    result.error("invalid_arguments", "text is required", null)
                    return
                }
                if (active!!.typeText(text)) {
                    result.success(null)
                } else {
                    result.error("type_failed", "No focused editable node found", null)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun ensureEnabled(result: MethodChannel.Result): Boolean {
        if (VoiceAccessibilityService.instance?.isRunning != true) {
            result.error("accessibility_not_enabled", null, null)
            return false
        }
        return true
    }
}