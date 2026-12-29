/// Maps the agent's device-control tools to the Android accessibility
/// service via [DeviceControlService].
library;

import 'package:voice_agent/agent/agent_tools.dart';
import 'package:voice_agent/agent/executor.dart';
import 'package:voice_agent/agent/types.dart';
import 'package:voice_agent/device_control.dart';

double? _optionalDouble(Object? value) => value is num ? value.toDouble() : null;

String _requiredString(Object? value) => value?.toString() ?? '';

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
          final x = _optionalDouble(call.arguments['x']);
          final y = _optionalDouble(call.arguments['y']);
          if (x == null || y == null) {
            return ToolResult(
              status: ToolExecutionStatus.error,
              output: 'tap requires numeric x and y coordinates',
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