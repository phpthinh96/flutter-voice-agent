// Tests for the push-to-talk controller wiring used by the UI: tapping the
// mic must start the mic capture so model audio actually flows, and tapping
// stop must tear the mic down.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_agent/agent/types.dart';
import 'package:voice_agent/src/push_to_talk_controller.dart';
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

/// A [MicController] double that tracks start/stop and can emit PCM chunks.
class _FakeMic implements MicController {
  int startCount = 0;
  int stopCount = 0;
  final StreamController<List<int>> chunks =
      StreamController<List<int>>.broadcast();

  @override
  Future<Stream<List<int>>> start() async {
    startCount++;
    return chunks.stream;
  }

  @override
  Future<void> stop() async => stopCount++;

  @override
  Future<void> dispose() async {}
}

/// A [ModelAudioOutput] double.
class _FakeAudio implements ModelAudioOutput {
  int initializeCount = 0;
  int startCount = 0;

  @override
  Future<void> initialize() async => initializeCount++;

  @override
  Future<void> start() async => startCount++;

  @override
  Future<void> write(List<int> pcm) async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  late _FakeTransport transport;
  late _FakeMic mic;
  late _FakeAudio audio;
  late PushToTalkController controller;

  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  binding.window.physicalSizeTestValue = const Size(400, 800);
  binding.window.devicePixelRatioTestValue = 1.0;

  setUp(() {
    transport = _FakeTransport();
    mic = _FakeMic();
    audio = _FakeAudio();
    controller = PushToTalkController(
      transport: transport,
      mic: mic,
      audio: audio,
      apiKey: 'test-key',
    );
    addTearDown(binding.reset);
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [DefaultMaterialLocalizations.delegate],
      home: VoiceChatScreen(session: controller.session, pushToTalk: controller),
    ));
  }

  testWidgets('tapping the mic starts the mic capture', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.descendant(
      of: find.byType(FilledButton),
      matching: find.text('Hold to talk'),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(controller.session.state, VoiceSessionState.listening);
    expect(mic.startCount, 1, reason: 'the mic must capture audio');
    expect(audio.startCount, 1);
  });

  testWidgets('tapping stop tears the mic down', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.descendant(
      of: find.byType(FilledButton),
      matching: find.text('Hold to talk'),
    ));
    // begin() awaits audio init and the mic subscription before the state
    // flips to listening; let those microtasks drain before tapping again.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.descendant(
      of: find.byType(FilledButton),
      matching: find.text('Tap to stop'),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));

    expect(mic.stopCount, 1);
    expect(controller.session.state, VoiceSessionState.idle);
  });

  testWidgets('the mic stream feeds audio into the session', (tester) async {
    final spy = _AudioSpy(transport);
    final wired = PushToTalkController(
      transport: spy,
      mic: mic,
      audio: audio,
      apiKey: 'test-key',
    );
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: const [DefaultMaterialLocalizations.delegate],
      home: VoiceChatScreen(
          session: wired.session, pushToTalk: wired),
    ));
    await tester.tap(find.descendant(
      of: find.byType(FilledButton),
      matching: find.text('Hold to talk'),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    mic.chunks.add([1, 2, 3, 4]);
    // The subscription callback is a microtask; drain it before asserting.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(spy.sent, [1, 2, 3, 4]);
  });
}

class _AudioSpy implements VoiceTransport {
  _AudioSpy(this.inner);

  final VoiceTransport inner;
  final List<int> sent = [];

  @override
  Stream<ServerEvent> get events => inner.events;

  @override
  Future<void> connect() => inner.connect();

  @override
  void sendAudio(List<int> pcm) => sent.addAll(pcm);

  @override
  Future<void> sendFunctionResponse(ToolCall c, ToolResult r) =>
      inner.sendFunctionResponse(c, r);

  @override
  Future<void> disconnect() => inner.disconnect();
}