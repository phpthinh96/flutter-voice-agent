import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:voice_agent/agent/agent_tools.dart';
import 'package:voice_agent/agent/types.dart';
import 'package:voice_agent/device_control.dart';
import 'package:voice_agent/src/accessibility_tools.dart';

/// Minimal mocked method channel that records calls and replies with
/// canned results (or errors) registered per method name.
class _MockChannel {
  final List<MethodCall> calls = [];
  final Map<String, Object?> _results = {};
  final Map<String, PlatformException> _errors = {};

  Future<Object?> handle(MethodCall call) async {
    calls.add(call);
    final error = _errors[call.method];
    if (error != null) throw error;
    return _results[call.method];
  }

  void setResult(String method, Object? result) => _results[method] = result;
  void setError(String method, PlatformException error) => _errors[method] = error;

  /// The arguments of the last call to [method], or null.
  Map<String, Object?>? lastArgumentsOf(String method) {
    for (final call in calls.reversed) {
      if (call.method == method) {
      final args = call.arguments;
      return args == null ? null : Map<String, Object?>.from(args as Map);
    }
    }
    return null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockChannel mock;
  late AccessibilityToolHandler handler;

  setUp(() async {
    mock = _MockChannel();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel(kDeviceControlChannel),
      mock.handle,
    );
    handler = AccessibilityToolHandler(
      DeviceControlService(channel: const MethodChannel(kDeviceControlChannel)),
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel(kDeviceControlChannel),
      null,
    );
  });

  test('launch_app launches the requested package and reports ok', () async {
    final result = await handler.handle(const ToolCall(
      name: AgentToolNames.launchApp,
      id: 'c1',
      arguments: {'package': 'com.google.android.youtube'},
    ));

    expect(mock.calls.map((c) => c.method), ['launchApp']);
    expect(mock.lastArgumentsOf('launchApp'),
        {'packageName': 'com.google.android.youtube'});
    expect(result.status, ToolExecutionStatus.success);
    expect(result.output, 'launched com.google.android.youtube');
  });

  test('tap sends x/y coordinates', () async {
    final result = await handler.handle(const ToolCall(
      name: AgentToolNames.tap,
      id: 'c2',
      arguments: {'x': 312.5, 'y': 774.0},
    ));

    expect(mock.calls.map((c) => c.method), ['tap']);
    expect(mock.lastArgumentsOf('tap'), {'x': 312.5, 'y': 774.0});
    expect(result.status, ToolExecutionStatus.success);
  });

  test('tap with a text label finds the node and taps its center', () async {
    mock.setResult('readScreen', {
      'nodes': [
        {
          'text': 'Search bar',
          'visible': true,
          'x': 100.0,
          'y': 200.0,
          'width': 300.0,
          'height': 80.0,
        },
        {
          'text': 'Search bar duplicate',
          'visible': true,
          'x': 0.0,
          'y': 0.0,
          'width': 100.0,
          'height': 50.0,
        },
      ],
    });

    final result = await handler.handle(const ToolCall(
      name: AgentToolNames.tap,
      id: 'c2b',
      arguments: {'text': 'search bar'},
    ));

    expect(mock.calls.map((c) => c.method), ['readScreen', 'tap']);
    expect(mock.lastArgumentsOf('tap'), {'x': 250.0, 'y': 240.0});
    expect(result.status, ToolExecutionStatus.success);
    expect(result.output, contains('250'));
  });

  test('tap with a text label errors when nothing matches', () async {
    mock.setResult('readScreen', {
      'nodes': [
        {
          'text': 'Settings',
          'visible': true,
          'x': 10.0,
          'y': 20.0,
          'width': 30.0,
          'height': 40.0,
        },
      ],
    });

    final result = await handler.handle(const ToolCall(
      name: AgentToolNames.tap,
      id: 'c2c',
      arguments: {'text': 'nonexistent button'},
    ));

    expect(mock.calls.map((c) => c.method), ['readScreen']);
    expect(result.status, ToolExecutionStatus.error);
    expect(result.output.toLowerCase(), contains('not found'));
  });

  test('tap with a text label errors when the node has no bounds', () async {
    mock.setResult('readScreen', {
      'nodes': [
        {
          'text': 'YouTube',
          'visible': true,
        },
      ],
    });

    final result = await handler.handle(const ToolCall(
      name: AgentToolNames.tap,
      id: 'c2d',
      arguments: {'text': 'YouTube'},
    ));

    expect(mock.calls.map((c) => c.method), ['readScreen']);
    expect(result.status, ToolExecutionStatus.error);
    expect(result.output.toLowerCase(), contains('bounds'));
  });

  test('type_text sends the text to the platform', () async {
    final result = await handler.handle(const ToolCall(
      name: AgentToolNames.typeText,
      id: 'c3',
      arguments: {'text': 'hello world'},
    ));

    expect(mock.calls.map((c) => c.method), ['typeText']);
    expect(mock.lastArgumentsOf('typeText'), {'text': 'hello world'});
    expect(result.status, ToolExecutionStatus.success);
  });

  test('read_screen returns the visible texts joined as output', () async {
    mock.setResult('readScreen', {
      'nodes': [
        {
          'text': 'Settings',
          'visible': true,
          'children': [
            {
              'text': 'Network & internet',
              'visible': true,
            },
            {
              'text': 'Hidden',
              'visible': false,
            },
          ],
        },
      ],
    });

    final result = await handler.handle(const ToolCall(
      name: AgentToolNames.readScreen,
      id: 'c4',
    ));

    expect(mock.calls.map((c) => c.method), ['readScreen']);
    expect(result.status, ToolExecutionStatus.success);
    expect(result.output, 'Settings, Network & internet');
  });

  test('platform errors become error results', () async {
    mock.setError(
      'launchApp',
      PlatformException(
        code: 'accessibility_not_enabled',
        message: 'Accessibility service is off',
      ),
    );

    final result = await handler.handle(const ToolCall(
      name: AgentToolNames.launchApp,
      id: 'c5',
      arguments: {'package': 'com.example'},
    ));

    expect(result.status, ToolExecutionStatus.error);
    expect(result.output.toLowerCase(), contains('accessibility service is off'));
  });
}