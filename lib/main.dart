import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:voice_agent/app.dart';
import 'package:voice_agent/device_control.dart';
import 'package:voice_agent/src/accessibility_tools.dart';
import 'package:voice_agent/src/live_transport.dart';
import 'package:voice_agent/src/push_to_talk_controller.dart';
import 'package:voice_agent/src/sound_stream_adapters.dart';
import 'package:voice_agent/src/voice_session.dart';
import 'package:voice_agent/src/voice_tool_loop.dart';
import 'package:voice_agent/agent/agent_tools.dart';
import 'package:voice_agent/agent/executor.dart';
import 'package:voice_agent/agent/types.dart';
import 'package:voice_agent/voice_config.dart';

/// The Dart entry point. Accepts an optional `--auto-start` argument so the
/// Android AssistantRole entry can open straight into a listening session;
/// the launcher entry passes no args and the app starts idle.
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  final autoStart = args.contains('--auto-start');
  final apiKey = resolveGeminiApiKey();
  if (apiKey == null) {
    // Open the app shell even without a key so the UI can show the
    // dart-define hint instead of crashing at startup.
    runApp(VoiceAgentApp(session: VoiceSession(transport: _NoTransport())));
    return;
  }
  final transport = GeminiLiveTransport(apiKey: apiKey);
  final mic = SoundStreamMic();
  final audio = SoundStreamAudioOutput();
  final controller = PushToTalkController(
    transport: transport,
    mic: mic,
    audio: audio,
    apiKey: apiKey,
  );
  final deviceControl = AccessibilityToolHandler(DeviceControlService());
  VoiceToolLoop(
    transport: transport,
    executor: ToolExecutor(
      handlers: {
        AgentToolNames.launchApp: deviceControl,
        AgentToolNames.tap: deviceControl,
        AgentToolNames.typeText: deviceControl,
        AgentToolNames.readScreen: deviceControl,
      },
      allowedPackages: allowedToolPackages,
    ),
  ).attach();
  runApp(VoiceAgentApp(
    session: controller.session,
    pushToTalk: controller,
    autoStart: autoStart,
  ));
}

/// A transport that refuses to connect; used when the API key is missing so
/// the app still opens and surfaces the configuration error in the UI.
class _NoTransport implements VoiceTransport {
  @override
  Future<void> connect() async =>
      throw StateError('GEMINI_API_KEY is not set');

  @override
  Future<void> disconnect() async {}

  @override
  void sendAudio(List<int> pcm) {}

  @override
  Future<void> sendFunctionResponse(ToolCall call, ToolResult result) async {}

  @override
  Stream<ServerEvent> get events => const Stream<ServerEvent>.empty();
}