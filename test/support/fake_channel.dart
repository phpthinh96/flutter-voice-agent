// Minimal WebSocket channel double for testing the voice transport.
import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

/// A [WebSocketChannel] that records everything sent and can emit server
/// payloads. Mirrors the fake-transport pattern used by the gemini_live
/// package's own tests.
class FakeChannel implements WebSocketChannel {
  FakeChannel({int? closeCode, String? closeReason})
      : _closeCode = closeCode,
        _closeReason = closeReason,
        sink = FakeSink() {
    sink._owner = this;
  }

  final StreamController<Object?> _incoming =
      StreamController<Object?>.broadcast(sync: true);
  final List<Object?> sentMessages = [];

  @override
  final FakeSink sink;

  int? _closeCode;
  String? _closeReason;

  @override
  int? get closeCode => _closeCode;

  @override
  String? get closeReason => _closeReason;

  @override
  String? get protocol => null;

  @override
  Future<void> get ready => Future<void>.value();

  @override
  Stream<Object?> get stream => _incoming.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  /// Pushes a JSON-encoded server message, e.g. `setupComplete`.
  void emitServerJson(Map<String, Object?> json) =>
      _incoming.add(jsonEncode(json));
}

class FakeSink implements WebSocketSink {
  final StreamController<Object?> _outgoing =
      StreamController<Object?>.broadcast(sync: true);

  @override
  Future<void> addStream(Stream<Object?> stream) =>
      _outgoing.addStream(stream);

  @override
  void add(Object? data) {
    _outgoing.add(data);
    _owner?.sentMessages.add(data);
  }

  @override
  Future<void> addError(Object error, [StackTrace? stackTrace]) async {
    _outgoing.addError(error, stackTrace);
  }

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    _owner?._closeCode ??= closeCode ?? 1000;
    _owner?._closeReason ??= closeReason;
    await _outgoing.close();
  }

  @override
  Future<void> get done => _outgoing.done;

  FakeChannel? _owner;
}