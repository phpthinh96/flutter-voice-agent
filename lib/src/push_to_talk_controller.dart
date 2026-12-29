import 'dart:async';

import 'transcript.dart';
import 'voice_session.dart';

/// A mic capture source that yields 16 kHz 16-bit PCM chunks.
abstract interface class MicController {
  /// Starts capturing and returns the PCM chunk stream.
  Future<Stream<List<int>>> start();

  Future<void> stop();

  Future<void> dispose();
}

/// Plays the model's 24 kHz PCM audio.
abstract interface class ModelAudioOutput {
  Future<void> initialize();

  Future<void> start();

  Future<void> write(List<int> pcm);

  Future<void> dispose();
}

/// Outcome of [PushToTalkController.begin].
enum PushToTalkResult { started, missingApiKey, micFailure }

/// Glues the plain-Dart [VoiceSession] to a mic capture and an audio
/// player so the push-to-talk UI stays a thin view over testable state.
class PushToTalkController {
  PushToTalkController({
    required this.transport,
    required this.mic,
    required this.audio,
    this.apiKey = const String.fromEnvironment('GEMINI_API_KEY'),
  }) : session = VoiceSession(transport: transport);

  final VoiceTransport transport;
  final MicController mic;
  final ModelAudioOutput audio;
  final VoiceSession session;

  String? apiKey;

  final List<void Function()> _listeners = [];
  StreamSubscription<List<int>>? _micSubscription;
  StreamSubscription<ServerEvent>? _eventSubscription;
  bool _micStarted = false;

  VoiceSessionState get state => session.state;
  String? get errorMessage => session.errorMessage;
  List<ConversationLine> get transcript => session.transcript;
  bool get isRecording => session.isListening;
  bool get isSpeaking => session.isSpeaking;

  void addListener(void Function() listener) => _listeners.add(listener);

  void removeListener(void Function() listener) =>
      _listeners.remove(listener);

  void _notify() {
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  /// Starts a push-to-talk session and begins streaming the mic.
  Future<PushToTalkResult> begin() async {
    switch (await session.start(apiKey: apiKey)) {
      case StartResult.missingApiKey:
        _notify();
        return PushToTalkResult.missingApiKey;
      case StartResult.failed:
        _notify();
        return PushToTalkResult.started;
      case StartResult.started:
        break;
    }
    // Start the mic before any other awaits: the session is already in the
    // listening state, so a stop tap must always tear the capture down even
    // if the audio player is still initializing.
    try {
      _micSubscription = (await mic.start()).listen(
        session.sendAudio,
        onError: (Object error) => _failMic(error),
        cancelOnError: true,
      );
      _micStarted = true;
    } catch (error) {
      await session.stop();
      _failMic(error);
      return PushToTalkResult.micFailure;
    }
    await audio.initialize();
    await audio.start();
    _eventSubscription = transport.events.listen(
      (event) {
        if (event case ServerEvent audioEvent
            when audioEvent.audioPcm != null) {
          audio.write(audioEvent.audioPcm!);
        }
      },
      // Transport errors are surfaced by the session; just don't rethrow.
      onError: (Object _) {},
    );
    _notify();
    return PushToTalkResult.started;
  }

  void _failMic(Object error) {
    session.reportError(
        'Microphone failure: $error. Check microphone permission.');
    _notify();
  }

  /// Ends the push-to-talk session, stops the mic and plays out audio.
  Future<void> end() async {
    await _stopMic();
    await session.stop();
    unawaited(_eventSubscription?.cancel());
    _eventSubscription = null;
    _notify();
  }

  Future<void> _stopMic() async {
    // Fire-and-forget cancel: in fake-async tests a broadcast-stream cancel
    // future never completes, and awaiting it would hang the stop tap.
    unawaited(_micSubscription?.cancel());
    _micSubscription = null;
    if (_micStarted) {
      _micStarted = false;
      await mic.stop();
    }
  }

  Future<void> dispose() async {
    await _stopMic();
    await _eventSubscription?.cancel();
    _eventSubscription = null;
    session.dispose();
    await audio.dispose();
    await mic.dispose();
  }
}