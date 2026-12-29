import 'dart:convert';

import 'package:gemini_live/gemini_live.dart' hide ToolCall;
import 'package:voice_agent/agent/types.dart' show ToolCall;
import 'package:voice_agent/src/voice_session.dart';

/// Maps a raw Live API [LiveServerMessage] into [ServerEvent]s for the
/// [VoiceSession] state machine.
///
/// Kept as pure Dart so the mapping logic is unit-testable without a
/// device or network. A single message can produce multiple events (for
/// example output text followed by the audio that speaks it).
List<ServerEvent> mapServerMessage(LiveServerMessage message) {
  final events = <ServerEvent>[];

  final error = message.error;
  if (error != null) {
    events.add(ServerEvent.error(
        error.message ?? 'Live API error ${error.code ?? ''}'.trim()));
    return events;
  }

  final toolCalls = message.toolCall?.functionCalls;
  if (toolCalls != null && toolCalls.isNotEmpty) {
    for (final call in toolCalls) {
      events.add(ServerEvent.functionCall(ToolCall(
        name: call.name ?? '',
        id: call.id ?? '',
        arguments: call.args?.cast<String, Object?>() ?? const {},
      )));
    }
    return events;
  }

  final content = message.serverContent;
  if (content == null) return events;

  final interim = content.interimInputTranscription?.text;
  if (interim != null && interim.trim().isNotEmpty) {
    events.add(ServerEvent.transcript(
        kind: 'partial', speaker: 'user', text: interim));
  }

  final input = content.inputTranscription;
  if (input?.finished == true &&
      input?.text != null &&
      input!.text!.trim().isNotEmpty) {
    events.add(
        ServerEvent.transcript(kind: 'complete', speaker: 'user', text: input.text!));
  }

  final output = content.outputTranscription?.text;
  if (output != null && output.trim().isNotEmpty) {
    events.add(ServerEvent.transcript(
        kind: 'complete', speaker: 'model', text: output));
    events.add(ServerEvent.audio());
  }

  var modelText = '';
  var modelPcm = <int>[];
  for (final part in content.modelTurn?.parts ?? const <Part>[]) {
    final text = part.text;
    if (text != null) modelText += text;
    final blob = part.inlineData;
    if (blob != null && blob.mimeType.startsWith('audio/')) {
      try {
        modelPcm.addAll(base64Decode(blob.data));
      } on FormatException {
        // Ignore malformed audio; the transcript is still usable.
      }
    }
  }
  if (modelText.trim().isNotEmpty) {
    events
        .add(ServerEvent.transcript(kind: 'complete', speaker: 'model', text: modelText));
  }
  if (modelPcm.isNotEmpty) {
    events.add(ServerEvent.audio(pcm: modelPcm));
  } else if (modelText.trim().isNotEmpty) {
    // Text without audio still counts as a spoken reply for state purposes.
    events.add(ServerEvent.audio());
  }

  if (content.turnComplete == true || content.isInteractionComplete) {
    events.add(ServerEvent.turnComplete());
  }

  return events;
}