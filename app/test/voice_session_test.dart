import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:voice_agent/src/transcript.dart';
import 'package:voice_agent/src/voice_session.dart';

/// A fake transport that records what the session sends and lets tests push
/// server events, so the state machine is fully testable without a device.
class FakeVoiceTransport implements VoiceTransport {
  final List<int> sent = [];
  final StreamController<ServerEvent> _events =
      StreamController<ServerEvent>.broadcast();

  @override
  Future<void> connect() async {}

  @override
  Future<void> disconnect() async {}

  @override
  void sendAudio(List<int> pcm) => sent.addAll(pcm);

  @override
  Stream<ServerEvent> get events => _events.stream;

  Future<void> emit(ServerEvent event) async {
    _events.add(event);
    // Let the subscription receive the event before the test continues.
    await Future<void>.delayed(Duration.zero);
  }

  Future<void> close() => _events.close();
}

void main() {
  late FakeVoiceTransport transport;
  late VoiceSession session;

  setUp(() {
    transport = FakeVoiceTransport();
    session = VoiceSession(transport: transport);
  });

  tearDown(() async {
    session.dispose();
    await transport.close();
  });

  group('initial state', () {
    test('starts idle with empty transcript', () {
      expect(session.state, VoiceSessionState.idle);
      expect(session.transcript, isEmpty);
      expect(session.errorMessage, isNull);
    });
  });

  group('connect lifecycle', () {
    test('goes connecting then listening on ready', () async {
      final states = <VoiceSessionState>[];
      session.addListener(() => states.add(session.state));
      await session.start(apiKey: 'test-key');
      expect(session.state, VoiceSessionState.listening);
      expect(states, containsAllInOrder(
          [VoiceSessionState.connecting, VoiceSessionState.listening]));
    });

    test('does not start twice while connecting', () async {
      await session.start(apiKey: 'test-key');
      await session.start(apiKey: 'test-key');
      expect(session.state, VoiceSessionState.listening);
    });

    test('disconnects back to idle', () async {
      await session.start(apiKey: 'test-key');
      await session.stop();
      expect(session.state, VoiceSessionState.idle);
    });
  });

  group('audio streaming', () {
    test('forwards PCM bytes to the transport', () async {
      await session.start(apiKey: 'test-key');
      session.sendAudio([1, 2, 3, 4]);
      session.sendAudio([5, 6]);
      expect(transport.sent, [1, 2, 3, 4, 5, 6]);
    });

    test('drops audio when not listening', () async {
      session.sendAudio([1, 2]);
      await session.start(apiKey: 'test-key');
      session.sendAudio([3, 4]);
      expect(transport.sent, [3, 4]);
    });
  });

  group('transcript streaming', () {
    test('appends partial updates for the same speaker', () async {
      await session.start(apiKey: 'test-key');
      await transport.emit(ServerEvent.transcript(kind: 'partial', 
          speaker: 'user', text: 'Hello'));
      await transport.emit(
          ServerEvent.transcript(kind: 'partial', speaker: 'user', text: 'Hello there'));
      expect(session.transcript,
          [ConversationLine(role: Speaker.user, text: 'Hello there')]);
    });

    test('turns partial into complete line on final text', () async {
      await session.start(apiKey: 'test-key');
      await transport.emit(
          ServerEvent.transcript(kind: 'partial', speaker: 'model', text: 'Hi '));
      await transport.emit(ServerEvent.transcript(kind: 'complete', 
          speaker: 'model', text: 'Hi there!'));
      expect(session.transcript,
          [ConversationLine(role: Speaker.model, text: 'Hi there!')]);
    });

    test('starts a new line when the speaker changes', () async {
      await session.start(apiKey: 'test-key');
      await transport.emit(ServerEvent.transcript(kind: 'complete', 
          speaker: 'user', text: 'Question'));
      await transport.emit(ServerEvent.transcript(kind: 'complete', 
          speaker: 'model', text: 'Answer'));
      expect(session.transcript, [
        ConversationLine(role: Speaker.user, text: 'Question'),
        ConversationLine(role: Speaker.model, text: 'Answer'),
      ]);
    });

    test('ignores transcript events with no text', () async {
      await session.start(apiKey: 'test-key');
      await transport.emit(ServerEvent.transcript(kind: 'partial', speaker: 'user', text: ''));
      expect(session.transcript, isEmpty);
    });
  });

  group('speaking state', () {
    test('switches to speaking on model audio and back on turn complete',
        () async {
      await session.start(apiKey: 'test-key');
      await transport.emit(ServerEvent.audio());
      expect(session.state, VoiceSessionState.speaking);
      await transport.emit(ServerEvent.turnComplete());
      expect(session.state, VoiceSessionState.listening);
    });
  });

  group('error handling', () {
    test('reports transport failures and returns to idle', () async {
      await session.start(apiKey: 'test-key');
      await transport.emit(ServerEvent.error('connection refused'));
      expect(session.state, VoiceSessionState.idle);
      expect(session.errorMessage, contains('connection refused'));
    });

    test('connect failure surfaces an error without crashing', () async {
      final failing = _FailingTransport();
      final s = VoiceSession(transport: failing);
      await s.start(apiKey: 'test-key');
      expect(s.state, VoiceSessionState.idle);
      expect(s.errorMessage, contains('boom'));
      s.dispose();
    });

    test('missing API key is reported before connecting', () async {
      final s = VoiceSession(transport: transport);
      final result = await s.start(apiKey: null);
      expect(result, StartResult.missingApiKey);
      expect(s.errorMessage, contains('GEMINI_API_KEY'));
      expect(s.state, VoiceSessionState.idle);
      expect(transport.sent, isEmpty);
      s.dispose();
    });
  });

  test('dispose stops transport and is idempotent', () async {
    await session.start(apiKey: 'test-key');
    session.dispose();
    session.dispose();
    expect(session.state, VoiceSessionState.idle);
  });
}

class _FailingTransport implements VoiceTransport {
  @override
  Future<void> connect() async => throw StateError('boom');

  @override
  Future<void> disconnect() async {}

  @override
  void sendAudio(List<int> pcm) {}

  @override
  Stream<ServerEvent> get events => const Stream.empty();
}