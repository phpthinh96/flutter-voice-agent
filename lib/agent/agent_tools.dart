/// Tool names, safety constants and declarations for the Gemini voice agent.
library;

import 'types.dart';

/// Canonical device-control tool names used by the Gemini agent.
abstract final class AgentToolNames {
  static const launchApp = 'launch_app';
  static const tap = 'tap';
  static const typeText = 'type_text';
  static const readScreen = 'read_screen';
}

/// Hard cap on tool executions per user turn.
///
/// The model may keep asking for tools; the executor refuses once this many
/// executions were attempted in the same turn (rejected with a response so the
/// model can summarize instead of looping forever).
const int kMaxToolExecutionsPerTurn = 10;

/// Tool definitions as function declarations for the Live API.
///
/// `launch_app`, `tap` and `type_text` mutate device state and are BLOCKING:
/// the session must wait for the handler result. `read_screen` is a pure
/// observation and is NON_BLOCKING so the conversation is not delayed.
class AgentToolDeclarations {
  const AgentToolDeclarations._();

  static const List<Map<String, Object?>> functionDeclarations = [
    {
      'name': AgentToolNames.launchApp,
      'description':
          'Launch an Android app by package name (e.g. com.android.settings). '
              'Only packages from the configured allowlist can be launched.',
      'parameters': {
        'type': 'object',
        'properties': {
          'package': {
            'type': 'string',
            'description': 'Package name of the app to launch.',
          },
        },
        'required': ['package'],
      },
      'blockingMode': 'BLOCKING',
    },
    {
      'name': AgentToolNames.tap,
      'description': 'Tap at a screen coordinate or on a UI element.',
      'parameters': {
        'type': 'object',
        'properties': {
          'x': {
            'type': 'number',
            'description': 'X coordinate in logical pixels.',
          },
          'y': {
            'type': 'number',
            'description': 'Y coordinate in logical pixels.',
          },
          'text': {
            'type': 'string',
            'description':
                'Label of the element to tap. Used instead of x/y when the '
                    'model targets a UI element.',
          },
        },
      },
      'blockingMode': 'BLOCKING',
    },
    {
      'name': AgentToolNames.typeText,
      'description': 'Type text into the currently focused text field.',
      'parameters': {
        'type': 'object',
        'properties': {
          'text': {
            'type': 'string',
            'description': 'The text to type.',
          },
        },
        'required': ['text'],
      },
      'blockingMode': 'BLOCKING',
    },
    {
      'name': AgentToolNames.readScreen,
      'description':
          'Read the accessibility tree or screenshot of the current screen to '
              'see what is visible.',
      'parameters': {
        'type': 'object',
        'properties': {
          'mode': {
            'type': 'string',
            'enum': ['accessibility', 'screenshot'],
            'description':
                'Whether to read the accessibility tree or capture a screenshot.',
          },
        },
      },
      'blockingMode': 'NON_BLOCKING',
    },
  ];

  static ToolExecutionMode modeOf(String toolName) =>
      toolName == AgentToolNames.readScreen
          ? ToolExecutionMode.nonBlocking
          : ToolExecutionMode.blocking;
}
