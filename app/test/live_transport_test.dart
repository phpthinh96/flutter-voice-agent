// ignore_for_file: missing_override
// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gemini_live/gemini_live.dart';
import 'package:voice_agent/src/live_transport.dart';
import 'package:voice_agent/src/voice_session.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Minimal fake WebSocket channel for [LiveSession.forTesting].
class _FakeWebSocketChannel implements WebSocketChannel {
  final _controller = StreamController<dynamic>();

  final sent = <dynamic>[];

  @override
  Stream<dynamic> get stream => _controller.stream;

  @override
  String? protocol;

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;

  @override
  Future<void> get ready => Future.value();

  @override
  WebSocketSink get sink => _FakeWebSocketSink(this);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError(invocation.memberName.toString());

  void emit(dynamic message) => _controller.add(jsonEncode(message));

  void fail(Object error) => _controller.addError(error);
}

class _FakeWebSocketSink implements WebSocketSink {
  _FakeWebSocketSink(this._channel);

  final _FakeWebSocketChannel _channel;

  @override
  void add(Object? data) => _channel.sent.add(data);

  @override
  Future<void> addStream(Stream<Object?> stream) async {}

  @override
  Future<void> close([int? code, String? reason]) async {}

  @override
  Future<void> get done => Future.value();

  Future<void> get ready => Future.value();

  @override
  Future<void> addError(Object error, [StackTrace? stackTrace]) async {}
}

void main() {
  group('GeminiLiveTransport', () {
    test('surfaces mapped server events', () async {
      final channel = _FakeWebSocketChannel();
      final transport = GeminiLiveTransport.forTesting(channel, apiKey: 'k');

      final events = <ServerEvent>[];
      final done = Completer<void>();
      final sub = transport.events.listen((e) {
        events.add(e);
        if (events.length == 2) done.complete();
      });

      transport.connect();
      await Future<void>.delayed(Duration.zero);
      channel.emit({
        'serverContent': {
          'interimInputTranscription': {'text': 'Hello'},
        },
      });
      channel.emit({
        'serverContent': {'turnComplete': true},
      });

      await done.future;
      expect(events, [
        ServerEvent.transcript(
            kind: 'partial', speaker: 'user', text: 'Hello'),
        ServerEvent.turnComplete(),
      ]);
      await sub.cancel();
    });

    test('sendAudio writes a base64 PCM blob to the socket', () async {
      final channel = _FakeWebSocketChannel();
      final transport = GeminiLiveTransport.forTesting(channel, apiKey: 'k');
      transport.connect();
      await Future<void>.delayed(Duration.zero);

      transport.sendAudio([1, 2, 3]);
      final payload = jsonDecode(channel.sent.single as String) as Map;
      final blob = payload['realtimeInput']['audio'] as Map;
      expect(blob['mimeType'], 'audio/pcm');
      expect(blob['data'], base64Encode([1, 2, 3]));
    });
  });
}