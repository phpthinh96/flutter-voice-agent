/// Live API configuration builder for the Gemini agent.
library;

import 'agent_tools.dart';

/// Size of the sliding window kept when context-window compression fires.
const int kContextWindowSlidingTokens = 40000;

/// Compression of the conversation history when it approaches the limit.
class ContextWindowCompressionConfig {
  const ContextWindowCompressionConfig({
    this.triggerTokens = kDefaultTriggerTokens,
    this.slidingTokens = kContextWindowSlidingTokens,
  });

  /// Default trigger, matching the Gemini Live API guidance.
  static const int kDefaultTriggerTokens = 200000;

  final int triggerTokens;
  final int slidingTokens;

  Map<String, Object?> toJson() => {
        'triggerTokens': triggerTokens,
        'slidingWindow': {'slidingTokens': slidingTokens},
      };
}

/// Builds the `setup` payload for a Gemini Live API session.
///
/// The payload is a plain JSON map so it can be serialized by any transport
/// (WebSocket, google_web_socket, ...). Only the tools named in
/// [enabledTools] are declared; an empty list sends no `tools` at all.
class LiveApiConfig {
  LiveApiConfig({
    required this.model,
    this.enabledTools = const [
      AgentToolNames.launchApp,
      AgentToolNames.tap,
      AgentToolNames.typeText,
      AgentToolNames.readScreen,
    ],
    this.contextWindow = const ContextWindowCompressionConfig(),
  });

  final String model;
  final List<String> enabledTools;
  final ContextWindowCompressionConfig contextWindow;

  Map<String, Object?> toJson() {
    final json = <String, Object?>{
      'model': model,
      'contextWindowCompression': contextWindow.toJson(),
    };
    if (enabledTools.isNotEmpty) {
      json['tools'] = {
        'functionDeclarations': AgentToolDeclarations.functionDeclarations
            .where((decl) => enabledTools.contains(decl['name']))
            .toList(),
      };
    }
    return json;
  }

  /// The `tools` section, or null when no tools are enabled.
  Map<String, Object?>? get tools => toJson()['tools'] as Map<String, Object?>?;

  bool containsKey(String key) => toJson().containsKey(key);
}
