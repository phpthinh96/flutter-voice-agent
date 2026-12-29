/// Guarded execution loop for the Gemini Live agent tools.
library;

import 'dart:async';

import 'agent_tools.dart';
import 'types.dart';

/// A device-control backend injected into [ToolExecutor].
///
/// Implementations talk to the real device (adb, AccessibilityService, ...).
/// Tests inject a fake handler instead — no device or network is ever touched.
abstract interface class ToolHandler {
  Future<ToolResult> handle(ToolCall call);
}

/// Executes [ToolCall]s coming from the model with safety guards.
///
/// Guards enforced per turn (until [resetTurn]):
/// - hard cap of [maxExecutionsPerTurn] executions (default
///   [kMaxToolExecutionsPerTurn]);
/// - `launch_app` is rejected unless the package is in [allowedPackages];
/// - duplicate calls (same tool + same arguments) within a turn are rejected;
/// - a tool without a registered handler is never executed.
///
/// Every path returns a [ToolResult]; nothing throws at the executor level
/// (handler exceptions become `ToolExecutionStatus.error` results).
class ToolExecutor {
  ToolExecutor({
    required this.handlers,
    this.maxExecutionsPerTurn = kMaxToolExecutionsPerTurn,
    this.allowedPackages = const {},
  });

  /// Registered handlers keyed by tool name.
  final Map<String, ToolHandler> handlers;

  /// Hard execution cap for the current turn.
  final int maxExecutionsPerTurn;

  /// Packages `launch_app` may launch; empty means no launches allowed.
  final Set<String> allowedPackages;

  int _executionsThisTurn = 0;
  final Set<String> _seenFingerprints = {};

  /// Resets per-turn counters and duplicate detection.
  void resetTurn() {
    _executionsThisTurn = 0;
    _seenFingerprints.clear();
  }

  Future<ToolResult> execute(ToolCall call) async {
    final mode = AgentToolDeclarations.modeOf(call.name);

    if (_executionsThisTurn >= maxExecutionsPerTurn) {
      return ToolResult.rejected(
        'Execution cap reached: at most $maxExecutionsPerTurn tool executions '
        'are allowed per user turn. Stop calling tools and summarize for the '
        'user instead.',
      );
    }

    final handler = handlers[call.name];
    if (call.name == AgentToolNames.launchApp) {
      final package = call.arguments['package'];
      if (package is! String || package.isEmpty) {
        return ToolResult.rejected('launch_app requires a non-empty "package".');
      }
      if (!allowedPackages.contains(package)) {
        return ToolResult.rejected(
          'Package "$package" is not in the allowlist. '
          'Only allowed packages can be launched.',
        );
      }
    }

    if (!_seenFingerprints.add(call.fingerprint)) {
      return ToolResult.rejected(
        'Duplicate call detected: "${call.name}" with the same arguments was '
        'already executed this turn. Do not repeat it.',
      );
    }

    if (handler == null) {
      return ToolResult.rejected(
        'No handler is registered for tool "${call.name}". '
        'Do not call it again.',
      );
    }

    _executionsThisTurn++;
    try {
      final result = await handler.handle(call);
      return ToolResult(
        status: result.status,
        output: result.output,
        mode: mode,
      );
    } catch (error) {
      return ToolResult(
        status: ToolExecutionStatus.error,
        output: 'Tool "${call.name}" failed: $error',
        mode: mode,
      );
    }
  }
}
