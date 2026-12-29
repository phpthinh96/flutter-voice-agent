// ignore_for_file: depend_on_referenced_packages
import 'dart:async';

import 'package:gemini_live/gemini_live.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'live_mapping.dart';
import 'voice_session.dart';

/// [VoiceTransport] backed by the Gemini Live WebSocket client
/// ([LiveService] + [LiveSession]).
///
/// Maps every [LiveServerMessage] into [ServerEvent]s via
/// [mapServerMessage] and forwards them to the session.
class GeminiLiveTransport implements VoiceTransport {
  /// The Live API model used for push-to-talk voice chat.
  static const String model = 'gemini-live-1';

  static const int inputSampleRate = 16000;
  static const int outputSampleRate = 24000;

  GeminiLiveTransport({
    required this.apiKey,
    LiveService? service,
  }) : _service = service ?? LiveService(apiKey: apiKey);

  GeminiLiveTransport.forTesting(WebSocketChannel channel,
      {required this.apiKey})
      : _service = LiveService(apiKey: apiKey) {
    _testingChannel = channel;
  }

  final String apiKey;
  final LiveService _service;
  WebSocketChannel? _testingChannel;

  final _events = StreamController<ServerEvent>.broadcast();
  StreamSubscription<LiveServerMessage>? _messages;
  LiveSession? _session;

  @override
  Stream<ServerEvent> get events => _events.stream;

  @override
  Future<void> connect() async {
    final session = _testingChannel == null
        ? await _service.connect(
            LiveConnectParameters(
              model: model,
              callbacks: LiveCallbacks(
                onError: (error, _) => _fail(error),
              ),
              inputAudioTranscription: AudioTranscriptionConfig(),
              outputAudioTranscription: AudioTranscriptionConfig(),
            ),
          )
        : LiveSession.forTesting(_testingChannel!);
    _session = session;
    _messages = session.messages.listen(
      (message) {
        for (final event in mapServerMessage(message)) {
          _events.add(event);
        }
      },
      onError: (Object error) => _fail(error),
    );
  }

  void _fail(Object error) {
    if (!_events.isClosed) {
      _events.addError(error);
    }
  }

  @override
  void sendAudio(List<int> pcm) {
    _session?.sendAudio(pcm);
  }

  @override
  Future<void> disconnect() async {
    await _messages?.cancel();
    _messages = null;
    _session = null;
    if (!_events.isClosed) {
      await _events.close();
    }
  }
}