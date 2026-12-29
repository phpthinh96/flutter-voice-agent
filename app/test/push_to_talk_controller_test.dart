import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:voice_agent/src/push_to_talk_controller.dart';
import 'package:voice_agent/src/voice_session.dart';

/// In-memory [VoiceTransport] whose events come from [emit].
class FakeTransport implements VoiceTransport {
  final _events = StreamController<ServerEvent>.broadcast();
  final List<List<int>> sentAudio = [];
  var connected = false;
  var disconnected = false;

  @override
  Stream<ServerEvent> get events => _events.stream;

  @override
  Future<void> connect() async {
    await Future<void>.delayed(Duration.zero);
    connected = true;
  }

  @override
  Future<void> disconnect() async => disconnected = true;

  @override
  void sendAudio(List<int> pcm) => sentAudio.add(pcm);

  void emit(ServerEvent event) {
    _events.add(event);
  }

  Future<void> fail(Object error) {
    _events.addError(error);
    return Future.value();
  }

  Future<void> close() => _events.close();
}

class FakeMic implements MicController {
  final sources = <StreamController<List<int>>>[];
  var started = 0;
  var stopped = 0;
  String? failureMessage;

  @override
  Future<Stream<List<int>>> start() async {
    started++;
    if (failureMessage != null) throw StateError(failureMessage!);
    final controller = StreamController<List<int>>.broadcast();
    sources.add(controller);
    return controller.stream;
  }

  @override
  Future<void> stop() async => stopped++;

  @override
  Future<void> dispose() async {}
}

class FakeAudioOutput implements ModelAudioOutput {
  final chunks = <List<int>>[];

  @override
  Future<void> initialize() async {}

  @override
  Future<void> start() async {}

  @override
  Future<void> write(List<int> pcm) async => chunks.add(pcm);

  @override
  Future<void> dispose() async {}
}

PushToTalkController build({String? apiKey}) => PushToTalkController(
      transport: FakeTransport(),
      mic: FakeMic(),
      audio: FakeAudioOutput(),
      apiKey: apiKey ?? 'test-key',
    );

void main() {
  test('tap starts the session and opens the mic', () async {
    final controller = build();
    final transport = controller.transport as FakeTransport;
    final mic = controller.mic as FakeMic;

    await controller.begin();

    expect(controller.state, VoiceSessionState.listening);
    expect(transport.connected, isTrue);
    expect(mic.started, 1);
    expect(controller.isRecording, isTrue);
  });

  test('mic audio is forwarded to the transport while listening', () async {
    final controller = build();
    final transport = controller.transport as FakeTransport;

    await controller.begin();
    final mic = controller.mic as FakeMic;
    await Future<void>.delayed(Duration.zero);

    mic.sources.single.sink.add([1, 2, 3]);
    await Future<void>.delayed(Duration.zero);
    expect(transport.sentAudio, [
      [1, 2, 3]
    ]);

    await controller.end();
    await Future<void>.delayed(Duration.zero);
    transport.sentAudio.clear();
    mic.sources.single.sink.add([4, 5]);
    await Future<void>.delayed(Duration.zero);
    expect(transport.sentAudio, isEmpty);
  });

  test('tap ends the recording, stops the mic and disconnects', () async {
    final controller = build();
    final transport = controller.transport as FakeTransport;
    final mic = controller.mic as FakeMic;

    await controller.begin();
    await controller.end();

    expect(controller.state, VoiceSessionState.idle);
    expect(controller.isRecording, isFalse);
    expect(mic.stopped, 1);
    expect(transport.disconnected, isTrue);
  });

  test('missing API key surfaces the error banner', () async {
    final controller = build();
    controller.apiKey = null;

    final result = await controller.begin();

    expect(result, PushToTalkResult.missingApiKey);
    expect(controller.errorMessage, contains('GEMINI_API_KEY'));
    expect(controller.state, VoiceSessionState.idle);
  });

  test('network failure surfaces an error banner', () async {
    final controller = build();
    final transport = controller.transport as FakeTransport;

    final future = controller.begin();
    await future;
    transport.fail('socket closed');
    await Future<void>.delayed(Duration.zero);

    expect(controller.errorMessage, contains('socket closed'));
    expect(controller.state, VoiceSessionState.idle);
  });

  test('mic failure surfaces an error banner', () async {
    final controller = build();
    (controller.mic as FakeMic).failureMessage = 'permission denied';

    final result = await controller.begin();

    expect(result, PushToTalkResult.micFailure);
    expect(controller.errorMessage, contains('permission denied'));
    expect(controller.isRecording, isFalse);
  });

  test('model audio events play the PCM and return to listening', () async {
    final controller = build();
    final transport = controller.transport as FakeTransport;
    final audio = controller.audio as FakeAudioOutput;

    await controller.begin();
    transport.emit(ServerEvent.audio(pcm: [9, 9, 9]));
    await Future<void>.delayed(Duration.zero);

    expect(audio.chunks, [
      [9, 9, 9]
    ]);
    expect(controller.isSpeaking, isTrue);

    transport.emit(ServerEvent.turnComplete());
    await Future<void>.delayed(Duration.zero);
    expect(controller.state, VoiceSessionState.listening);
  });

  test('dispose stops the mic and closes everything', () async {
    final controller = build();
    final mic = controller.mic as FakeMic;

    await controller.begin();
    await controller.dispose();

    expect(controller.state, VoiceSessionState.idle);
    expect(mic.stopped, 1);
  });
}