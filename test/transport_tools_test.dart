// TDD tests for tool-calling wiring: transport declarations, server-event
// mapping and the session-level tool execution loop.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gemini_live/gemini_live.dart' hide ToolCall;
import 'package:voice_agent/agent/agent_tools.dart';
import 'package:voice_agent/agent/executor.dart';
import 'package:voice_agent/agent/types.dart';
import 'package:voice_agent/src/live_mapping.dart';
import 'package:voice_agent/src/live_transport.dart';
import 'package:voice_agent/src/voice_session.dart';
import 'package:voice_agent/src/voice_tool_loop.dart';

import 'support/fake_channel.dart';

const List<Map<String, Object?>> agentTools =
    AgentToolDeclarations.functionDeclarations;

Map<String, Object?> _inner(Map<String, Object?> map, String key) =>
    Map<String, Object?>.from(map[key]! as Map);

/// The wire key for a tool response's status (`'toolResponse'`).
const kToolResponseKey = 'toolResponse';

String lastResponseStatus(FakeChannel fake) =>
    (functionResponseOf(fake)['response'] as Map<String, Object?>)['status']
        as String;

Map<String, Object?> functionResponseOf(FakeChannel fake) {
  final raw = jsonDecode(fake.sentMessages.last as String) as Map;
  // The SDK serializes tool responses as
  // {"toolResponse": {"functionResponses": [ ... ]}}.
  final toolResponse = _inner(raw.cast<String, Object?>(), kToolResponseKey);
  final response = Map<String, Object?>.from(
      (toolResponse['functionResponses'] as List<Object?>).first
          as Map<String, Object?>);
  response['response'] = _inner(response, 'response');
  return response;
}

/// Completes the setup handshake for a transport that already started
/// [connect]: the fake must emit a `setupComplete` message for connect to
/// resolve.
///
/// Returns every message the fake channel recorded, since the gemini_live
/// client queues server messages received before setup completes.
Future<List<LiveClientMessage>> _completeTransportSetup({
  required Future<void> Function() connect,
  required FakeChannel fake,
}) async {
  final before = fake.sentMessages.length;
  final future = connect();
  // Give connect() a chance to attach its stream listener before the fake
  // emits, mirroring the gemini_live package's own test pattern.
  await pumpEventQueue();
  fake.emitServerJson({
    'setupComplete': {'sessionId': 'session-xyz-123'},
  });
  await future;
  // The SDK flushes queued messages once setup completes; make sure they are
  // all in the fake before returning.
  await pumpEventQueue();
  return fake.sentMessages.sublist(before).cast<LiveClientMessage>();
}

/// Connects [service] through a fresh [FakeChannel] and returns the
/// transport attached to it. The transport subscribes to `session.messages`
/// *before* setup completes: the SDK queues server messages received before
/// `setupComplete` and flushes them the moment setup resolves, so a listener
/// attached afterwards would miss every buffered message.
Future<(FakeChannel, GeminiLiveTransport)> _connectFakeTransport() async {
  final fake = FakeChannel();
  final transport = GeminiLiveTransport(apiKey: 'test-key');
  transport.connector = (uri, headers) async => fake;
  transport.errors.listen((Object? error) {});
  await _completeTransportSetup(connect: transport.connect, fake: fake);
  return (fake, transport);
}

void main() {
  group('GeminiLiveTransport.connect', () {
    test('sends the four agent tool declarations with gemini-live-1', () async {
      final (fake, _) = await _connectFakeTransport();

      final message = Map<String, Object?>.from(
          jsonDecode(fake.sentMessages.first as String) as Map)
          .cast<String, Object?>();
      // The Live API nests all setup state under a `setup` key.
      final setup = Map<String, Object?>.from(message['setup'] as Map)
          .cast<String, Object?>();
      expect(setup['model'], 'models/${GeminiLiveTransport.model}');

      // The SDK serializes tools as snake_case `function_declarations` with a
      // `behavior` enum key.
      final tools = setup['tools'] as List<Object?>?;
      expect(tools, isNotNull);
      final declarations = <String, Map<String, Object?>>{
        for (final t in tools!)
          for (final d in ((t as Map<String, Object?>)['function_declarations']
                  as List<Object?>?) ??
              const <Object?>[])
            (d as Map<String, Object?>)['name'] as String: d,
      };
      expect(declarations.keys, hasLength(4));
      expect(declarations.keys, containsAll([
        AgentToolNames.launchApp,
        AgentToolNames.tap,
        AgentToolNames.typeText,
        AgentToolNames.readScreen,
      ]));
      expect(declarations[AgentToolNames.launchApp]!['behavior'], 'BLOCKING');
      expect(declarations[AgentToolNames.tap]!['behavior'], 'BLOCKING');
      expect(declarations[AgentToolNames.typeText]!['behavior'], 'BLOCKING');
      expect(declarations[AgentToolNames.readScreen]!['behavior'],
          'NON_BLOCKING');
      expect(
          (declarations[AgentToolNames.launchApp]!['parameters']
              as Map<String, Object?>)['required'],
          ['package']);
    });
  });

  group('mapServerMessage tool calls', () {
    test('maps serverContent.toolCall.functionCalls to function-call events',
        () {
      final message = LiveServerMessage.fromJson({
        'toolCall': {
          'functionCalls': [
            {
              'id': 'call-1',
              'name': AgentToolNames.launchApp,
              'args': {'package': 'com.google.android.youtube'},
              'willContinue': true,
            },
          ],
        },
      });

      final events = mapServerMessage(message);
      expect(events, hasLength(1));
      final event = events.single;
      expect(event, isA<ServerEventFunctionCall>());
      final call = (event as ServerEventFunctionCall).call;
      expect(call.name, AgentToolNames.launchApp);
      expect(call.id, 'call-1');
      expect(call.arguments, {'package': 'com.google.android.youtube'});
    });

    test('ignores toolCall messages without functionCalls', () {
      final message = LiveServerMessage.fromJson({
        'toolCall': {'functionCalls': []},
      });
      expect(mapServerMessage(message), isEmpty);
    });
  });

  group('VoiceToolLoop', () {
    test('executes a blocking tool and sends a function response with the '
        'matching id', () async {
      final (fake, transport) = await _connectFakeTransport();

      final handler = _FakeHandler(
          ToolResult.success('launched com.google.android.youtube'));
      final executor = ToolExecutor(
        handlers: {AgentToolNames.launchApp: handler},
        allowedPackages: {'com.google.android.youtube'},
      );
      final loop = VoiceToolLoop(
        transport: transport,
        executor: executor,
      );
      loop.attach();

      fake.emitServerJson({
        'toolCall': {
          'functionCalls': [
            {
              'id': 'call-1',
              'name': AgentToolNames.launchApp,
              'args': {'package': 'com.google.android.youtube'},
            },
          ],
        },
      });
      await pumpEventQueue();

      expect(handler.calls, hasLength(1));
      expect(handler.calls.single.name, AgentToolNames.launchApp);

      final response = functionResponseOf(fake);
      expect(response['id'], 'call-1');
      expect(response['name'], AgentToolNames.launchApp);
      expect((response['response'] as Map<String, Object?>)['status'], 'ok');
      expect((response['response'] as Map<String, Object?>)['output'],
          contains('com.google.android.youtube'));

      await loop.dispose();
      await transport.disconnect();
    });

    test('reports rejection in the function response and never runs the '
        'handler for disallowed packages', () async {
      final (fake, transport) = await _connectFakeTransport();

      final handler = _FakeHandler(ToolResult.success('ok'));
      final executor = ToolExecutor(
        handlers: {AgentToolNames.launchApp: handler},
        allowedPackages: const {'com.android.settings'},
      );
      final loop =
          VoiceToolLoop(transport: transport, executor: executor);
      loop.attach();

      fake.emitServerJson({
        'toolCall': {
          'functionCalls': [
            {
              'id': 'call-2',
              'name': AgentToolNames.launchApp,
              'args': {'package': 'com.evil.app'},
            },
          ],
        },
      });
      await pumpEventQueue();

      expect(handler.calls, isEmpty);
      final response = functionResponseOf(fake);
      expect(response['id'], 'call-2');
      expect((response['response'] as Map<String, Object?>)['status'],
          'rejected');
      expect((response['response'] as Map<String, Object?>)['output'],
          contains('allowlist'));

      await loop.dispose();
      await transport.disconnect();
    });

    test('resets the execution budget per user utterance', () async {
      final (fake, transport) = await _connectFakeTransport();

      // A handler that always succeeds; duplicate-call detection would reject
      // the second identical call until the turn resets.
      final handler = _FakeHandler(ToolResult.success('ok'));
      final executor = ToolExecutor(
        handlers: {AgentToolNames.launchApp: handler},
        allowedPackages: {'com.android.settings'},
      );
      final loop =
          VoiceToolLoop(transport: transport, executor: executor);
      loop.attach();

      void emitLaunch(String id) => fake.emitServerJson({
            'toolCall': {
              'functionCalls': [
                {
                  'id': id,
                  'name': AgentToolNames.launchApp,
                  'args': {'package': 'com.android.settings'},
                },
              ],
            },
          });

      emitLaunch('a');
      await pumpEventQueue();
      expect(
          lastResponseStatus(fake), 'ok');

      // Same package again: rejected as duplicate within the same turn.
      emitLaunch('b');
      await pumpEventQueue();
      expect(
          lastResponseStatus(fake), 'rejected');

      // After a new user utterance the budget resets and the call succeeds.
      fake.emitServerJson({
        'serverContent': {
          'inputTranscription': {
            'text': 'open settings again',
            'finished': true,
          },
        },
      });
      emitLaunch('c');
      await pumpEventQueue();
      expect(
          lastResponseStatus(fake), 'ok');

      await loop.dispose();
      await transport.disconnect();
    });
  });
}

class _FakeHandler implements ToolHandler {
  _FakeHandler(this.result);

  final ToolResult result;
  final List<ToolCall> calls = [];

  @override
  Future<ToolResult> handle(ToolCall call) async {
    calls.add(call);
    return result;
  }
}