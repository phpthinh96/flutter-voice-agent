// ignore_for_file: depend_on_referenced_packages
import 'dart:async';

import 'package:gemini_live/gemini_live.dart' hide ToolCall;
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:voice_agent/agent/agent_tools.dart';
import 'package:voice_agent/agent/types.dart';

import 'live_mapping.dart';
import 'voice_session.dart';

/// [VoiceTransport] backed by the Gemini Live WebSocket client
/// ([LiveService] + [LiveSession]).
///
/// Declares the agent's device-control tools in the `setup` message and maps
/// every [LiveServerMessage] into [ServerEvent]s via [mapServerMessage],
/// forwarding them to the session.
class GeminiLiveTransport implements VoiceTransport {
  /// The Live API model used for push-to-talk voice chat.
  static const String model = 'gemini-live-1';

  static const int inputSampleRate = 16000;
  static const int outputSampleRate = 24000;

  GeminiLiveTransport({
    required this.apiKey,
    LiveService? service,
  }) : _service = service ?? LiveService(apiKey: apiKey);

  final String apiKey;
  LiveService _service;

  /// Test seam: the connector used to open the WebSocket.
  set connector(
          Future<WebSocketChannel> Function(
                  Uri uri, Map<String, dynamic> headers)?
              value) =>
      _service =
          LiveService(apiKey: apiKey, connector: value ?? _defaultConnector);

  static Future<WebSocketChannel> _defaultConnector(
          Uri uri, Map<String, dynamic> headers) async =>
      WebSocketChannel.connect(uri, protocols: headers.entries
          .map((e) => '${e.key}=${e.value}')
          .toList());

  final _events = StreamController<ServerEvent>.broadcast();
  StreamSubscription<LiveServerMessage>? _messages;
  LiveSession? _session;

  /// The four agent tools declared to the model, as [Tool] objects so the
  /// SDK serializes them with full function declarations.
  static final List<Tool> tools = [
    Tool(
      functionDeclarations: [
        for (final declaration in AgentToolDeclarations.functionDeclarations)
          FunctionDeclaration(
            name: declaration['name'] as String,
            description: declaration['description'] as String,
            parameters: declaration['parameters'] as Map<String, Object?>,
            behavior: declaration['behavior'] == 'NON_BLOCKING'
                ? Behavior.NON_BLOCKING
                : Behavior.BLOCKING,
          ),
      ],
    ),
  ];

  @override
  Stream<ServerEvent> get events => _events.stream;

  /// Errors the transport surfaces to its event stream.
  Stream<Object> get errors => _events.stream.handleError((e) => e);

  @override
  Future<void> connect() async {
    final session = await _service.connect(
      LiveConnectParameters(
        model: model,
        tools: tools,
        callbacks: LiveCallbacks(
          onError: (error, _) => _fail(error),
        ),
        inputAudioTranscription: AudioTranscriptionConfig(),
        outputAudioTranscription: AudioTranscriptionConfig(),
      ),
    );
    _session = session;
    _messages = session.messages.listen(
      (message) {
        for (final event in mapServerMessage(message)) {
          _events.add(event);
        }
      },
      onError: (Object error) => _fail(error),
    );
  }

  void _fail(Object error) {
    if (!_events.isClosed) {
      _events.addError(error);
    }
  }

  @override
  void sendAudio(List<int> pcm) {
    _session?.sendAudio(pcm);
  }

  @override
  Future<void> sendFunctionResponse(ToolCall call, ToolResult result) async {
    final session = _session;
    if (session == null) return;
    session.sendFunctionResponse(
      id: call.id,
      name: call.name,
      response: {
        'status': switch (result.status) {
          ToolExecutionStatus.success => 'ok',
          ToolExecutionStatus.error => 'error',
          ToolExecutionStatus.rejected => 'rejected',
        },
        'output': result.output,
      },
    );
  }

  @override
  Future<void> disconnect() async {
    await _messages?.cancel();
    _messages = null;
    _session = null;
    if (!_events.isClosed) {
      await _events.close();
    }
  }
}