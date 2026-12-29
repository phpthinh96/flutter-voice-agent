import 'package:test/test.dart';
import 'package:voice_agent/agent/agent_tools.dart';
import 'package:voice_agent/agent/types.dart';
import 'package:voice_agent/agent/executor.dart';

/// Records what the executor did instead of touching a device.
class RecordingHandler implements ToolHandler {
  RecordingHandler(this.name, {this.result = 'ok', this.error});

  final String name;
  final String result;
  Object? error;
  final calls = <ToolCall>[];

  @override
  Future<ToolResult> handle(ToolCall call) async {
    calls.add(call);
    if (error != null) throw error!;
    return ToolResult.success(result);
  }
}

ToolCall call(String id, String name, [Map<String, Object?> args = const {}]) =>
    ToolCall(name: name, id: id, arguments: args);

void main() {
  late RecordingHandler launch;
  late RecordingHandler tap;
  late RecordingHandler read;
  late ToolExecutor executor;

  setUp(() {
    launch = RecordingHandler(AgentToolNames.launchApp);
    tap = RecordingHandler(AgentToolNames.tap);
    read = RecordingHandler(AgentToolNames.readScreen);
    executor = ToolExecutor(
      handlers: {
        AgentToolNames.launchApp: launch,
        AgentToolNames.tap: tap,
        AgentToolNames.readScreen: read,
        AgentToolNames.typeText: RecordingHandler(AgentToolNames.typeText),
      },
    );
  });

  group('dispatch', () {
    test('runs the matching handler and returns a functionResponse payload',
        () async {
      final allowed = ToolExecutor(
        handlers: {AgentToolNames.launchApp: launch},
        allowedPackages: const {'com.android.chrome'},
      );
      final res = await allowed.execute(
          call('c1', AgentToolNames.launchApp, {'package': 'com.android.chrome'}));

      expect(res.succeeded, isTrue);
      expect(res.output, 'ok');
      expect(launch.calls.single.id, 'c1');
      expect(launch.calls.single.arguments['package'], 'com.android.chrome');
      expect(tap.calls, isEmpty);
      expect(read.calls, isEmpty);
    });

    test('rejects without running anything when no handler is registered',
        () async {
      final res = await executor.execute(call('c1', 'send_sms'));

      expect(res.status, ToolExecutionStatus.rejected);
      expect(res.output, contains('send_sms'));
    });

    test('propagates handler errors as a failed ToolResult', () async {
      tap.error = StateError('adb: device offline');
      final res = await executor.execute(call('c1', AgentToolNames.tap));

      expect(res.status, ToolExecutionStatus.error);
      expect(res.output, contains('device offline'));
    });
  });

  group('safety', () {
    test('enforces the hard cap of executions per turn', () async {
      final results = <ToolResult>[];
      for (var i = 0; i < kMaxToolExecutionsPerTurn; i++) {
        results.add(await executor.execute(
            call('c$i', AgentToolNames.readScreen, {'n': i})));
      }
      final overCap = await executor.execute(
          call('cap', AgentToolNames.readScreen, {'n': 99}));

      expect(results.every((r) => r.succeeded), isTrue);
      expect(overCap.status, ToolExecutionStatus.rejected);
      expect(overCap.output, contains('cap'));
      // The over-cap call must not have reached the handler.
      expect(read.calls.length, kMaxToolExecutionsPerTurn);
    });

    test('cap is configurable per executor', () async {
      final small = ToolExecutor(
        handlers: {AgentToolNames.readScreen: read},
        maxExecutionsPerTurn: 2,
      );
      await small.execute(call('a', AgentToolNames.readScreen, {'n': 'a'}));
      await small.execute(call('b', AgentToolNames.readScreen, {'n': 'b'}));
      final third = await small.execute(
          call('c', AgentToolNames.readScreen, {'n': 'c'}));

      expect(third.status, ToolExecutionStatus.rejected);
      expect(read.calls.length, 2);
    });

    test('rejects launch_app outside the package allowlist', () async {
      final res = await executor.execute(
          call('c1', AgentToolNames.launchApp, {'package': 'com.evil.app'}));

      expect(res.status, ToolExecutionStatus.rejected);
      expect(res.output, contains('com.evil.app'));
      expect(launch.calls, isEmpty);
    });

    test('allows launch_app inside the allowlist and rejects missing package',
        () async {
      final allowed = ToolExecutor(
        handlers: {AgentToolNames.launchApp: launch},
        allowedPackages: {'com.android.chrome'},
      );
      final ok = await allowed.execute(
          call('c1', AgentToolNames.launchApp, {'package': 'com.android.chrome'}));
      final missing =
          await allowed.execute(call('c2', AgentToolNames.launchApp));

      expect(ok.succeeded, isTrue);
      expect(launch.calls.single.arguments['package'], 'com.android.chrome');
      expect(missing.status, ToolExecutionStatus.rejected);
      expect(launch.calls.length, 1);
    });

    test('rejects an empty allowlist entirely', () async {
      final closed = ToolExecutor(
        handlers: {AgentToolNames.launchApp: launch},
        allowedPackages: const {},
      );
      final res = await closed.execute(call(
          'c1', AgentToolNames.launchApp, {'package': 'com.android.chrome'}));

      expect(res.status, ToolExecutionStatus.rejected);
      expect(launch.calls, isEmpty);
    });

    test('rejects duplicate identical calls within a turn', () async {
      final first = await executor.execute(
          call('c1', AgentToolNames.typeText, {'text': 'hello'}));
      final second = await executor.execute(
          call('c2', AgentToolNames.typeText, {'text': 'hello'}));

      expect(first.succeeded, isTrue);
      expect(second.status, ToolExecutionStatus.rejected);
      expect(second.output.toLowerCase(), contains('duplicate'));
      expect(tap.calls, isEmpty);
      expect(launch.calls, isEmpty);
      expect(read.calls, isEmpty);
    });

    test('does not treat a different argument set as a duplicate', () async {
      await executor
          .execute(call('c1', AgentToolNames.typeText, {'text': 'hello'}));
      final different = await executor
          .execute(call('c2', AgentToolNames.typeText, {'text': 'world'}));

      expect(different.succeeded, isTrue);
    });

    test('duplicate detection is per turn: reset clears it', () async {
      await executor.execute(call('c1', AgentToolNames.typeText));
      executor.resetTurn();
      final again = await executor.execute(call('c2', AgentToolNames.typeText));

      expect(again.succeeded, isTrue);
    });
  });

  group('modes', () {
    test('execute reports the declared blocking mode per tool', () async {
      final blocking = await executor.execute(call('c1', AgentToolNames.tap));
      final nonBlocking = await executor.execute(call('c2', AgentToolNames.readScreen));

      expect(blocking.mode, ToolExecutionMode.blocking);
      expect(nonBlocking.mode, ToolExecutionMode.nonBlocking);
    });
  });
}
