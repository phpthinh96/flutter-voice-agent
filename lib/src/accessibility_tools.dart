/// Maps the agent's device-control tools to the Android accessibility
/// service via [DeviceControlService].
library;

import 'package:voice_agent/agent/agent_tools.dart';
import 'package:voice_agent/agent/executor.dart';
import 'package:voice_agent/agent/types.dart';
import 'package:voice_agent/device_control.dart';

double? _optionalDouble(Object? value) => value is num ? value.toDouble() : null;

String _requiredString(Object? value) => value?.toString() ?? '';

/// Collects nodes whose visible text matches [needle] case-insensitively.
List<ScreenNode> _matchingNodes(List<ScreenNode> nodes, String needle) {
  final matches = <ScreenNode>[];
  void walk(ScreenNode node) {
    if (node.isVisible &&
        node.text.toLowerCase().contains(needle)) {
      matches.add(node);
    }
    node.children.forEach(walk);
  }

  nodes.forEach(walk);
  return matches;
}

/// [ToolHandler] that executes [ToolCall]s on the real device through the
/// `device_control` method channel (AccessibilityService backed).
///
/// Unknown tools return an error result so the model can recover.
class AccessibilityToolHandler implements ToolHandler {
  AccessibilityToolHandler(this._service);

  final DeviceControlService _service;

  @override
  Future<ToolResult> handle(ToolCall call) async {
    try {
      switch (call.name) {
        case AgentToolNames.launchApp:
          final package = _requiredString(call.arguments['package']);
          await _service.launchApp(package);
          return ToolResult(
            status: ToolExecutionStatus.success,
            output: 'launched $package',
          );
        case AgentToolNames.tap:
          final text = _requiredString(call.arguments['text']).trim();
          if (text.isNotEmpty) {
            final nodes = await _service.readNodes();
            final matches = _matchingNodes(nodes, text.toLowerCase());
            if (matches.isEmpty) {
              return ToolResult(
                status: ToolExecutionStatus.error,
                output: 'element "$text" not found on screen',
              );
            }
            final center = matches.first.center;
            if (center == null) {
              return ToolResult(
                status: ToolExecutionStatus.error,
                output: 'element "$text" has no bounds, cannot tap it',
              );
            }
            await _service.tap(center.x, center.y);
            return ToolResult(
              status: ToolExecutionStatus.success,
              output: 'tapped "$text" at (${center.x}, ${center.y})',
            );
          }
          final x = _optionalDouble(call.arguments['x']);
          final y = _optionalDouble(call.arguments['y']);
          if (x == null || y == null) {
            return ToolResult(
              status: ToolExecutionStatus.error,
              output: 'tap requires numeric x and y coordinates or text',
            );
          }
          await _service.tap(x, y);
          return ToolResult(
            status: ToolExecutionStatus.success,
            output: 'tapped ($x, $y)',
          );
        case AgentToolNames.typeText:
          final text = _requiredString(call.arguments['text']);
          await _service.typeText(text);
          return ToolResult(
            status: ToolExecutionStatus.success,
            output: 'typed "$text"',
          );
        case AgentToolNames.readScreen:
          final texts = await _service.readScreen();
          return ToolResult(
            status: ToolExecutionStatus.success,
            output: texts.isEmpty ? '(screen is empty)' : texts.join(', '),
          );
        default:
          return ToolResult(
            status: ToolExecutionStatus.error,
            output: 'unknown tool "${call.name}"',
          );
      }
    } on DeviceControlException catch (e) {
      return ToolResult(
        status: ToolExecutionStatus.error,
        output: '${e.code}: ${e.message}',
      );
    } catch (e) {
      return ToolResult(
        status: ToolExecutionStatus.error,
        output: '$e',
      );
    }
  }
}