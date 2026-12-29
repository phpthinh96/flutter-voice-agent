import 'dart:async';
import 'dart:io' show SocketException;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_agent/src/voice_session.dart';
import 'package:voice_agent/src/voice_chat_screen.dart';

/// Scriptable transport double for [VoiceChatScreen] widget tests.
class _FakeTransport implements VoiceTransport {
  final _events = StreamController<ServerEvent>.broadcast();
  final sentAudio = <List<int>>[];
  String? connectFailure;

  @override
  Stream<ServerEvent> get events => _events.stream;

  @override
  Future<void> connect() async {
    if (connectFailure != null) throw SocketException(connectFailure!);
  }

  @override
  Future<void> disconnect() async {}

  @override
  void sendAudio(List<int> pcm) => sentAudio.add(pcm);

  void emit(ServerEvent event) => _events.add(event);
}

VoiceChatScreen buildScreen({VoiceTransport? transport}) {
  final session = VoiceSession(transport: transport ?? _FakeTransport());
  return VoiceChatScreen(session: session);
}

Future<void> pumpScreen(
    WidgetTester tester, VoiceChatScreen screen) async {
  await tester.pumpWidget(MaterialApp(home: screen));
  await tester.pump();
}

void main() {
  testWidgets('idle state shows the push-to-talk button and status',
      (tester) async {
    final screen = buildScreen();
    await pumpScreen(tester, screen);

    expect(find.text('Hold to talk'), findsOneWidget);
    expect(find.text('Idle'), findsOneWidget);
  });

  testWidgets('starting the session transitions to listening',
      (tester) async {
    final session = VoiceSession(transport: _FakeTransport());
    final screen = VoiceChatScreen(session: session);
    await pumpScreen(tester, screen);

    await session.start(apiKey: 'test-key');
    await tester.pump();

    expect(find.text('Listening…'), findsOneWidget);
    expect(find.text('Tap to stop'), findsOneWidget);
  });

  testWidgets('transcript events render user and model lines',
      (tester) async {
    final transport = _FakeTransport();
    final session = VoiceSession(transport: transport);
    final screen = VoiceChatScreen(session: session);
    await pumpScreen(tester, screen);

    await session.start(apiKey: 'test-key');
    transport.emit(ServerEvent.transcript(
        kind: 'partial', speaker: 'user', text: 'Hello, how are you?'));
    transport.emit(ServerEvent.transcript(
        kind: 'complete', speaker: 'user', text: 'Hello, how are you?'));
    transport.emit(ServerEvent.transcript(
        kind: 'partial', speaker: 'model', text: 'I am doing well.'));
    await tester.pump();

    expect(find.text('Hello, how are you?'), findsOneWidget);
    expect(find.text('I am doing well.'), findsOneWidget);
  });

  testWidgets('server error event shows an error banner', (tester) async {
    final transport = _FakeTransport();
    final session = VoiceSession(transport: transport);
    final screen = VoiceChatScreen(session: session);
    await pumpScreen(tester, screen);

    await session.start(apiKey: 'test-key');
    transport.emit(ServerEvent.error('Network failure'));
    await tester.pump();

    expect(find.text('Network failure'), findsOneWidget);
  });

  testWidgets('network failure on connect shows an error banner',
      (tester) async {
    final transport = _FakeTransport()..connectFailure = 'socket closed';
    final session = VoiceSession(transport: transport);
    final screen = VoiceChatScreen(session: session);
    await pumpScreen(tester, screen);

    await session.start(apiKey: 'test-key');
    await tester.pump();

    expect(find.textContaining('Network failure'), findsOneWidget);
    expect(find.text('Idle'), findsOneWidget);
  });

  testWidgets('missing API key shows a helpful error banner', (tester) async {
    final session = VoiceSession(transport: _FakeTransport());
    final screen = VoiceChatScreen(session: session);
    await pumpScreen(tester, screen);

    final result = await session.start(apiKey: null);
    expect(result, StartResult.missingApiKey);
    await tester.pump();

    expect(find.textContaining('GEMINI_API_KEY'), findsOneWidget);
  });
}