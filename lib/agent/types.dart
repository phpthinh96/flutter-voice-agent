/// Types for the Gemini agent tool layer.
library;

/// How a tool call is reported to the model.
///
/// Maps to the Gemini Live API `functionResponseMode`:
/// [blocking] waits for the handler result before the model continues,
/// [nonBlocking] acks immediately while the handler keeps running.
enum ToolExecutionMode { blocking, nonBlocking }

/// A tool invocation requested by the model.
class ToolCall {
  const ToolCall({required this.name, required this.id, this.arguments = const {}});

  /// Function name, must match a registered declaration.
  final String name;

  /// Unique id from the functionCall event, echoed in the functionResponse.
  final String id;

  /// Decoded JSON arguments of the call.
  final Map<String, Object?> arguments;

  factory ToolCall.fromJson(Map<String, Object?> json) {
    return ToolCall(
      name: json['name'] as String? ?? '',
      id: json['id'] as String? ?? '',
      arguments: (json['args'] as Map?)?.cast<String, Object?>() ??
          (json['arguments'] as Map?)?.cast<String, Object?>() ??
          const {},
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ToolCall && other.name == name && other.id == id;

  @override
  int get hashCode => Object.hash(name, id);

  /// Identity used for duplicate detection within a turn:
  /// same tool plus same arguments (ignores the transport id).
  String get fingerprint => '$name|${_canonical(arguments)}';

  static String _canonical(Map<String, Object?> args) {
    final sorted = args.keys.toList()..sort();
    return sorted
        .map((k) => '$k=${args[k].runtimeType.toString()}:${args[k]?.toString()}')
        .join(';');
  }
}

/// Result of executing one tool call.
class ToolResult {
  const ToolResult({required this.status, required this.output, this.mode = ToolExecutionMode.blocking});

  /// Outcome of the execution; [ToolExecutionStatus.error] carries a
  /// `failure` message so the model can react or give up.
  final ToolExecutionStatus status;

  /// Handler payload on success, failure message on [ToolExecutionStatus.error].
  final String output;

  /// Blocking mode of the tool that produced this result; callers use it to
  /// decide when to send the functionResponse.
  final ToolExecutionMode mode;

  factory ToolResult.success(String output) =>
      ToolResult(status: ToolExecutionStatus.success, output: output);

  factory ToolResult.failure(String message) =>
      ToolResult(status: ToolExecutionStatus.error, output: message);

  factory ToolResult.rejected(String reason) =>
      ToolResult(status: ToolExecutionStatus.rejected, output: reason);

  bool get succeeded => status == ToolExecutionStatus.success;
}

enum ToolExecutionStatus { success, error, rejected }
