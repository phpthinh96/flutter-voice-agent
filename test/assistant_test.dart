// Tests for the AssistantRole entry: launching the screen with the
// `voice-agent-auto-start` extra must engage the mic without a tap, and
// a plain app launch must stay idle until the user taps the mic.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_agent/agent/types.dart';
import 'package:voice_agent/src/voice_chat_screen.dart';
import 'package:voice_agent/src/voice_session.dart';

class _FakeTransport implements VoiceTransport {
  final StreamController<ServerEvent> controller =
      StreamController<ServerEvent>.broadcast();

  @override
  Stream<ServerEvent> get events => controller.stream;

  @override
  Future<void> connect() async {}

  @override
  void sendAudio(List<int> pcm) {}

  @override
  Future<void> sendFunctionResponse(ToolCall call, ToolResult result) async {}

  @override
  Future<void> disconnect() async {}
}

void main() {
  late _FakeTransport transport;
  late VoiceSession session;

  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  binding.window.physicalSizeTestValue = const Size(400, 800);
  binding.window.devicePixelRatioTestValue = 1.0;

  setUp(() {
    transport = _FakeTransport();
    session = VoiceSession(transport: transport);
    addTearDown(binding.reset);
  });

  testWidgets('the assistant entry starts listening without a tap',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [DefaultMaterialLocalizations.delegate],
      home: VoiceChatScreen(
        session: session,
        apiKeyProvider: () => 'test-key',
        autoStart: true,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(session.state, VoiceSessionState.listening);
    expect(find.text('Listening…'), findsOne);
    expect(find.text('Tap to stop'), findsOne);
  });

  testWidgets('a plain app launch stays idle until the mic is tapped',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [DefaultMaterialLocalizations.delegate],
      home: VoiceChatScreen(
        session: session,
        apiKeyProvider: () => 'test-key',
        autoStart: false,
      ),
    ));

    expect(session.state, VoiceSessionState.idle);
    expect(find.text('Hold to talk'), findsOne);
  });
}