import 'package:test/test.dart';
import 'package:voice_agent/agent/agent_tools.dart';
import 'package:voice_agent/agent/config.dart';

void main() {
  group('LiveApiConfig', () {
    test('sends function declarations with blocking modes and compression', () {
      final config = LiveApiConfig(model: 'gemini-2.0-flash-live');
      final json = config.toJson();
      final compression = json['contextWindowCompression']! as Map;

      expect(config.model, 'gemini-2.0-flash-live');
      final tools = json['tools']! as Map;
      expect(json['tools'], isNotNull);
      expect(tools['functionDeclarations'],
          AgentToolDeclarations.functionDeclarations);
      expect(compression, isNotNull);
      expect(compression['triggerTokens'], equals(200000));
      expect(compression['slidingWindow'], isA<Map>());
    });

    test('does not enable automatic function calling', () {
      final config = LiveApiConfig(model: 'gemini-2.0-flash-live');

      expect(config.containsKey('automaticFunctionCalling'), isFalse);
    });

    test('accepts an explicit context window size', () {
      final config = LiveApiConfig(
        model: 'm',
        contextWindow: const ContextWindowCompressionConfig(triggerTokens: 1000),
      );

      expect((config.toJson()['contextWindowCompression']! as Map)['triggerTokens'], 1000);
    });

    test('tools are omitted when no tool names are provided', () {
      final config = LiveApiConfig(model: 'm', enabledTools: const []);

      expect(config.containsKey('tools'), isFalse);
    });
  });
}
