// Widget tests for the push-to-talk voice screen: .pen layout copy,
// mic start/stop, transcript rendering and error banners.
import 'dart:async';
import 'dart:io' show SocketException;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_agent/agent/types.dart';
import 'package:voice_agent/src/voice_chat_screen.dart';
import 'package:voice_agent/src/voice_session.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// A [VoiceTransport] double that records what the session sent and lets
/// tests push server events or force a connection failure.
class _FakeTransport implements VoiceTransport {
  final List<List<int>> sentAudio = [];
  final List<ToolCall> responses = [];
  final StreamController<ServerEvent> controller =
      StreamController<ServerEvent>.broadcast();
  bool failNextConnect = false;
  bool failWithWebSocket = false;

  @override
  Stream<ServerEvent> get events => controller.stream;

  @override
  Future<void> connect() async {
    if (failNextConnect) {
      failNextConnect = false;
      throw failWithWebSocket
          ? WebSocketChannelException('Connection failed')
          : const SocketException('offline');
    }
  }

  @override
  void sendAudio(List<int> pcm) => sentAudio.add(pcm);

  @override
  Future<void> sendFunctionResponse(ToolCall call, ToolResult result) async {
    responses.add(call);
  }

  @override
  Future<void> disconnect() async {}
}

Future<void> _startVoiceSession(WidgetTester tester) async {
  // The idle screen has both the big mic FilledButton and the FAB; tap the
  // bottom button by its label so we control the session, not the FAB.
  await tester.tap(find.descendant(
    of: find.byType(FilledButton),
    matching: find.text('Hold to talk'),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 20));
}

Future<void> _stopVoiceSession(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 50));
  // The bottom button is the only FilledButton once the FAB is present;
  // target it by key so we never tap the wrong control.
  await tester.tap(find.descendant(
    of: find.byType(FilledButton),
    matching: find.text('Tap to stop'),
  ));
  // stop() awaits stream subscription teardown; let microtasks drain.
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  late _FakeTransport transport;
  late VoiceSession session;

  // Fixed test surface so the bottom mic button stays on-screen.
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  binding.window.physicalSizeTestValue = const Size(400, 800);
  binding.window.devicePixelRatioTestValue = 1.0;

  setUp(() {
    transport = _FakeTransport();
    session = VoiceSession(transport: transport);
    addTearDown(binding.reset);
  });

  Future<void> pumpScreen(WidgetTester tester,
      {String? Function()? apiKeyProvider}) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [DefaultMaterialLocalizations.delegate],
        home: VoiceChatScreen(
          session: session,
          apiKeyProvider: apiKeyProvider ?? () => 'test-key',
        ),
      ),
    );
  }

  testWidgets('renders the voice-chat screen in the idle state',
      (tester) async {
    await pumpScreen(tester);

    expect(find.text('Gemini Voice Chat'), findsOne);
    expect(find.text('Idle'), findsOne);
    expect(find.text('Hold to talk'), findsOne);
    expect(
        find.text('Your conversation transcript will appear here.'), findsOne);
  });

  testWidgets('tapping the mic starts the session', (tester) async {
    await pumpScreen(tester);

    await _startVoiceSession(tester);

    expect(session.state, VoiceSessionState.listening);
    expect(find.text('Listening…'), findsOne);
    expect(find.text('Tap to stop'), findsOne);
  });

  testWidgets('the floating mic button invokes the assistant',
      (tester) async {
    await pumpScreen(tester);

    expect(find.byKey(const Key('voice-assistant-fab')), findsOne);
    await tester.tap(find.byKey(const Key('voice-assistant-fab')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(session.state, VoiceSessionState.listening);
    expect(find.text('Listening…'), findsOne);
  });

  testWidgets('the floating mic button hides while the session is live',
      (tester) async {
    await pumpScreen(tester);
    await _startVoiceSession(tester);
    // The Scaffold animates the FAB out (kFloatingActionButtonSegue), so let
    // the exit animation finish before asserting it is gone.
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byKey(const Key('voice-assistant-fab')), findsNothing);
  });

  testWidgets('tapping the mic again stops the session', (tester) async {
    await pumpScreen(tester);
    await _startVoiceSession(tester);

    await _stopVoiceSession(tester);

    expect(session.state, VoiceSessionState.idle);
    expect(find.text('Hold to talk'), findsOne);
  });

  testWidgets('model audio turns the session to speaking', (tester) async {
    await pumpScreen(tester);
    await _startVoiceSession(tester);

    transport.controller.add(ServerEvent.audio(pcm: [1, 2, 3]));
    await tester.pump();

    expect(find.text('Gemini is speaking…'), findsOne);
    expect(find.text('Speaking'), findsOne);
  });

  testWidgets('connection failure is surfaced as an error banner',
      (tester) async {
    transport.failNextConnect = true;
    await pumpScreen(tester);

    await _startVoiceSession(tester);

    expect(session.errorMessage, contains('live WebSocket'));
    expect(session.isConnectionError, isTrue);
    expect(session.state, VoiceSessionState.idle);
    // The error-state UI shows the red connection-failed chip.
    expect(find.text('Không kết nối được'), findsOne);
  });

  testWidgets('a failed live WebSocket connect shows the connection-failed state',
      (tester) async {
    transport.failNextConnect = true;
    transport.failWithWebSocket = true;
    await pumpScreen(tester);

    await _startVoiceSession(tester);

    // The banner says the WebSocket could not connect, not a raw exception dump.
    expect(find.text('Không kết nối được'), findsOne);
    expect(find.textContaining('live WebSocket'), findsOne);
    expect(find.text('Listening'), findsNothing);
  });

  testWidgets('transcript lines render user and assistant bubbles',
      (tester) async {
    await pumpScreen(tester);
    await _startVoiceSession(tester);

    transport.controller.add(
        ServerEvent.transcript(kind: 'complete', speaker: 'user', text: 'hi'));
    transport.controller.add(ServerEvent.transcript(
        kind: 'complete', speaker: 'model', text: 'hello'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(find.text('hi'), findsOne);
    expect(find.text('hello'), findsOne);
  });

  test('a missing API key fails with the dart-define hint', () async {
    final noTransport = _FakeTransport();
    final bareSession = VoiceSession(transport: noTransport);

    final result = await bareSession.start(apiKey: null);

    expect(result, StartResult.missingApiKey);
    expect(bareSession.errorMessage,
        'Missing GEMINI_API_KEY. Run with --dart-define=GEMINI_API_KEY=...');
  });
}