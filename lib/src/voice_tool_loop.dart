import 'dart:async';

import 'package:voice_agent/agent/executor.dart';
import 'package:voice_agent/agent/types.dart';

import 'voice_session.dart';

/// Executes the model's tool calls on-device and returns the results.
///
/// Listens on the transport's [ServerEvent] stream: a
/// [ServerEventFunctionCall] is executed through the [ToolExecutor] and the
/// result goes back to the model as a `functionResponse` with the matching
/// call id. A complete user transcript resets the per-turn execution budget
/// ([ToolExecutor.resetTurn]).
class VoiceToolLoop {
  VoiceToolLoop({required this.transport, required this.executor});

  final VoiceTransport transport;
  final ToolExecutor executor;

  StreamSubscription<ServerEvent>? _subscription;

  /// Starts listening for tool calls.
  void attach() {
    _subscription ??= transport.events.listen(_onEvent, onError: (_) {
      // Transport errors are surfaced by the session; ignore here.
    });
  }

  Future<void> _onEvent(ServerEvent event) async {
    switch (event) {
      case ServerEventFunctionCall(:final call):
        await _execute(call);
      case _ when event.isUserUtteranceComplete:
        // A new user utterance starts a fresh turn: reset the budget and
        // duplicate detection.
        executor.resetTurn();
      default:
        break;
    }
  }

  Future<void> _execute(ToolCall call) async {
    final result = await executor.execute(call);
    await transport.sendFunctionResponse(call, result);
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
  }
}