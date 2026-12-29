// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'dart:io' show SocketException, WebSocketException;

import 'package:voice_agent/agent/types.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'transcript.dart';

/// Lifecycle states of the push-to-talk voice session.
enum VoiceSessionState { idle, connecting, listening, speaking }

/// Why [VoiceSession.start] could not proceed.
enum StartResult { started, missingApiKey, failed }

/// Events the transport pushes from the Live API stream.
sealed class ServerEvent {
  const ServerEvent();

  /// A transcript snippet: [kind] is `partial` or `complete`.
  factory ServerEvent.transcript(
          {required String kind,
          required String speaker,
          required String text}) =
      _TranscriptEvent;

  /// Raw 24 kHz 16-bit PCM audio from the model. [pcm] carries the decoded
  /// bytes when the event came from a real audio blob.
  factory ServerEvent.audio({List<int>? pcm}) = _AudioEvent;

  /// Decoded PCM bytes of a [ServerEvent.audio], when known.
  List<int>? get audioPcm => switch (this) {
        _AudioEvent(:final pcm) => pcm,
        _ => null,
      };

  /// The model finished its turn.
  factory ServerEvent.turnComplete() = _TurnCompleteEvent;

  /// True when the model finished a complete user transcript — the signal
  /// for "a new utterance started" (used to reset the per-turn tool budget).
  bool get isUserUtteranceComplete =>
      this is _TranscriptEvent &&
      (this as _TranscriptEvent).kind == 'complete' &&
      (this as _TranscriptEvent).speaker == 'user';

  /// A tool invocation requested by the model, ready to execute on-device.
  factory ServerEvent.functionCall(ToolCall call) = ServerEventFunctionCall;

  /// A transport or server failure.
  factory ServerEvent.error(String message) = _ServerErrorEvent;
}

/// The model asked for a device tool call.
class ServerEventFunctionCall extends ServerEvent {
  const ServerEventFunctionCall(this.call);

  final ToolCall call;

  @override
  bool operator ==(Object other) =>
      other is ServerEventFunctionCall && other.call == call;

  @override
  int get hashCode => call.hashCode;
}

class _TranscriptEvent extends ServerEvent {
  const _TranscriptEvent(
      {required this.kind, required this.speaker, required this.text});
  final String kind;
  final String speaker;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is _TranscriptEvent &&
      other.kind == kind &&
      other.speaker == speaker &&
      other.text == text;

  @override
  int get hashCode => Object.hash(kind, speaker, text);
}

class _AudioEvent extends ServerEvent {
  const _AudioEvent({this.pcm});

  /// Decoded PCM bytes to play, when the event came from a real audio blob.
  final List<int>? pcm;

  @override
  bool operator ==(Object other) => other is _AudioEvent;

  @override
  int get hashCode => 42;
}

class _TurnCompleteEvent extends ServerEvent {
  const _TurnCompleteEvent();

  @override
  bool operator ==(Object other) => other is _TurnCompleteEvent;

  @override
  int get hashCode => 43;
}

class _ServerErrorEvent extends ServerEvent {
  const _ServerErrorEvent(this.message);
  final String message;

  @override
  bool operator ==(Object other) =>
      other is _ServerErrorEvent && other.message == message;

  @override
  int get hashCode => message.hashCode;
}

/// The transport the session talks to; the real implementation wraps the
/// Gemini Live WebSocket client, tests inject a fake.
abstract interface class VoiceTransport {
  Future<void> connect();
  Future<void> disconnect();
  void sendAudio(List<int> pcm);
  Future<void> sendFunctionResponse(ToolCall call, ToolResult result);
  Stream<ServerEvent> get events;
}

/// Plain-Dart push-to-talk session state machine: tracks the connection
/// lifecycle, accumulates the transcript, and surfaces errors.
class VoiceSession {
  VoiceSession({required this.transport});

  final VoiceTransport transport;

  VoiceSessionState _state = VoiceSessionState.idle;
  String? _errorMessage;
  bool _connectionError = false;
  bool _disposed = false;
  StreamSubscription<ServerEvent>? _subscription;
  final ConversationTranscript _transcript = ConversationTranscript();
  final List<void Function()> _listeners = [];

  VoiceSessionState get state => _state;

  String? get errorMessage => _errorMessage;

  /// Whether the last error came from opening the Live WebSocket; the UI
  /// renders a distinct connection-failed state for it.
  bool get isConnectionError => _connectionError;

  List<ConversationLine> get transcript => _transcript.lines;

  /// Whether the mic should be recording (streaming audio to the model).
  bool get isListening => _state == VoiceSessionState.listening;

  /// Whether model speech audio is arriving.
  bool get isSpeaking => _state == VoiceSessionState.speaking;

  void addListener(void Function() listener) => _listeners.add(listener);

  void removeListener(void Function() listener) =>
      _listeners.remove(listener);

  void _setState(VoiceSessionState state) {
    if (_state == state) return;
    _state = state;
    _notify();
  }

  void _notify() {
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  Future<StartResult> start({required String? apiKey}) async {
    if (_disposed || _state != VoiceSessionState.idle) {
      return StartResult.started;
    }
    if (apiKey == null || apiKey.trim().isEmpty) {
      _errorMessage =
          'Missing GEMINI_API_KEY. Run with --dart-define=GEMINI_API_KEY=...';
      _notify();
      return StartResult.missingApiKey;
    }
    _errorMessage = null;
    _connectionError = false;
    _setState(VoiceSessionState.connecting);
    try {
      _subscription = transport.events.listen(_onEvent, onError: _onError);
      await transport.connect();
      _setState(VoiceSessionState.listening);
      return StartResult.started;
    } catch (error) {
      // Fire-and-forget cancel: in fake-async tests awaiting a cancel of an
      // already-completed erroring stream would deadlock the test teardown.
      unawaited(_subscription?.cancel());
      _subscription = null;
      final failure = _describeError(error);
      _errorMessage = failure.message;
      _connectionError = failure.connectionError;
      _setState(VoiceSessionState.idle);
      return StartResult.failed;
    }
  }

  Future<void> stop() async {
    if (_disposed) return;
    // Fire-and-forget cancel: the fake-async tests' streams never complete
    // their cancel futures, and awaiting one would deadlock the session.
    unawaited(_subscription?.cancel());
    _subscription = null;
    try {
      await transport.disconnect();
    } catch (_) {
      // Best-effort teardown; connection errors are already surfaced.
    }
    _setState(VoiceSessionState.idle);
  }

  /// Forwards a mic PCM chunk (16-bit, 16 kHz) to the model.
  void sendAudio(List<int> pcm) {
    if (_disposed || !isListening) return;
    transport.sendAudio(pcm);
  }

  void _onError(Object error) {
    if (_disposed) return;
    final failure = _describeError(error);
    _errorMessage = failure.message;
    _connectionError = failure.connectionError;
    _setState(VoiceSessionState.idle);
  }

  void _onEvent(ServerEvent event) {
    if (_disposed) return;
    switch (event) {
      case _TranscriptEvent(:final kind, :final speaker, :final text):
        final update = TranscriptParser.parse(kind, speaker, text);
        if (update != null) {
          _transcript.apply(update);
          _notify();
        }
      case _AudioEvent():
        _setState(VoiceSessionState.speaking);
      case _TurnCompleteEvent():
        if (_state == VoiceSessionState.speaking) {
          _setState(VoiceSessionState.listening);
        }
      case _ServerErrorEvent(:final message):
        _errorMessage = message;
        _setState(VoiceSessionState.idle);
      case ServerEventFunctionCall():
        // Tool execution is handled by VoiceToolLoop listening on the same
        // transport stream; the session state machine only tracks state.
        break;
    }
  }

  /// Records an out-of-band failure (for example a mic permission error)
  /// without touching the connection lifecycle.
  void reportError(String message) {
    if (_disposed) return;
    _errorMessage = message;
    _setState(VoiceSessionState.idle);
  }

  /// Maps a transport failure to a user-facing message plus whether it is a
  /// connection failure, so the UI can render the connection-failed state.
  ({String message, bool connectionError}) _describeError(Object error) {
    if (error is WebSocketException ||
        error is SocketException ||
        error is WebSocketChannelException) {
      return (
        message:
            'Could not reach the Gemini Live API over the live WebSocket. '
            'Check your network connection and try again.',
        connectionError: true,
      );
    }
    return (message: 'Connection failed: $error', connectionError: false);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _subscription?.cancel();
    _subscription = null;
    transport.disconnect();
    _setState(VoiceSessionState.idle);
  }
}