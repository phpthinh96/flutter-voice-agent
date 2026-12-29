import 'package:test/test.dart';
import 'package:voice_agent/agent/agent_tools.dart';
import 'package:voice_agent/agent/types.dart';

void main() {
  group('AgentToolDeclarations', () {
    test('declares exactly the four device-control tools', () {
      final names = AgentToolDeclarations.functionDeclarations
          .map((d) => d['name'])
          .toList();
      expect(names, unorderedEquals([
        AgentToolNames.launchApp,
        AgentToolNames.tap,
        AgentToolNames.typeText,
        AgentToolNames.readScreen,
      ]));
    });

    test('mutating tools are BLOCKING, read_screen is NON_BLOCKING', () {
      for (final decl in AgentToolDeclarations.functionDeclarations) {
        if (decl['name'] == AgentToolNames.readScreen) {
          expect(decl['blockingMode'], 'NON_BLOCKING');
        } else {
          expect(decl['blockingMode'], 'BLOCKING');
        }
      }
    });

    test('modeOf mirrors blockingMode for each tool name', () {
      expect(AgentToolDeclarations.modeOf(AgentToolNames.launchApp),
          ToolExecutionMode.blocking);
      expect(AgentToolDeclarations.modeOf(AgentToolNames.tap),
          ToolExecutionMode.blocking);
      expect(AgentToolDeclarations.modeOf(AgentToolNames.typeText),
          ToolExecutionMode.blocking);
      expect(AgentToolDeclarations.modeOf(AgentToolNames.readScreen),
          ToolExecutionMode.nonBlocking);
    });
  });
}
