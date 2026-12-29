package com.example.voice_agent

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

/**
 * Full-screen entry launched by Android AssistantRole (long-press Home or the
 * assistant hotword). It runs the same Flutter voice chat UI but passes
 * `voice-agent-auto-start=true` so the mic engages immediately without a tap.
 */
class AssistantScreenActivity : FlutterActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(AccessibilityPlugin())
        val autoStart = intent?.getBooleanExtra(EXTRA_AUTO_START, true) ?: true
        val defaultEntrypoint =
            io.flutter.embedding.engine.dart.DartExecutor.DartEntrypoint.createDefault()
        flutterEngine.dartExecutor.executeDartEntrypoint(
            io.flutter.embedding.engine.dart.DartExecutor.DartEntrypoint(
                defaultEntrypoint.pathToBundle,
                defaultEntrypoint.dartEntrypointLibrary!!,
                "$EXTRA_AUTO_START=$autoStart",
            ),
        )
    }

    companion object {
        const val EXTRA_AUTO_START = "voice-agent-auto-start"
    }
}