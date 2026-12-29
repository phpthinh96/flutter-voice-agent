import 'package:flutter_test/flutter_test.dart';
import 'package:gemini_live/gemini_live.dart';
import 'package:voice_agent/src/voice_session.dart';
import 'package:voice_agent/src/live_mapping.dart';

LiveServerContent content({
  Transcription? input,
  Transcription? interimInput,
  Transcription? output,
  bool? turnComplete,
  List<Part>? modelTurnParts,
}) =>
    LiveServerContent(
      inputTranscription: input,
      interimInputTranscription: interimInput,
      outputTranscription: output,
      turnComplete: turnComplete,
      modelTurn: modelTurnParts == null ? null : Content(parts: modelTurnParts),
    );

void main() {
  group('server message mapping', () {
    test('interim user input becomes a partial user transcript', () {
      final events = mapServerMessage(LiveServerMessage(
        serverContent: content(
            interimInput: Transcription(text: 'What is the weather')),
      ));
      expect(events, [
        ServerEvent.transcript(
            kind: 'partial', speaker: 'user', text: 'What is the weather'),
      ]);
    });

    test('finished user input becomes a complete user transcript', () {
      final events = mapServerMessage(LiveServerMessage(
        serverContent: content(
            input: Transcription(text: 'What is the weather today?', finished: true)),
      ));
      expect(events, [
        ServerEvent.transcript(
            kind: 'complete',
            speaker: 'user',
            text: 'What is the weather today?'),
      ]);
    });

    test('output transcription becomes model text and triggers speaking',
        () {
      final events = mapServerMessage(LiveServerMessage(
        serverContent: content(output: Transcription(text: 'It is sunny.')),
      ));
      expect(events, [
        ServerEvent.transcript(
            kind: 'complete', speaker: 'model', text: 'It is sunny.'),
        ServerEvent.audio(),
      ]);
    });

    test('model turn text parts become model text', () {
      final events = mapServerMessage(LiveServerMessage(
        serverContent: content(
            modelTurnParts: [Part(text: 'Hello '), Part(text: 'there!')]),
      ));
      expect(events, [
        ServerEvent.transcript(
            kind: 'complete', speaker: 'model', text: 'Hello there!'),
        ServerEvent.audio(),
      ]);
    });

    test('audio parts carry decoded PCM bytes', () {
      final events = mapServerMessage(LiveServerMessage(
        serverContent: content(modelTurnParts: [
          Part(inlineData: Blob(mimeType: 'audio/pcm', data: 'AAA='))
        ]),
      ));
      expect(events.single.audioPcm, [0, 0]);
    });

    test('text without audio still marks the model as speaking', () {
      final events = mapServerMessage(LiveServerMessage(
        serverContent: content(
            modelTurnParts: [
          Part(inlineData: Blob(mimeType: 'audio/pcm', data: 'AAA='))
        ]),
      ));
      expect(events, [ServerEvent.audio(pcm: [0, 0])]);
    });

    test('turn complete flips the session back to listening', () {
      final events = mapServerMessage(
          LiveServerMessage(serverContent: content(turnComplete: true)));
      expect(events, [ServerEvent.turnComplete()]);
    });

    test('server errors surface as error events', () {
      final events = mapServerMessage(LiveServerMessage(
        error: LiveServerError(code: 400, message: 'bad request'),
      ));
      expect(events, [ServerEvent.error('bad request')]);
    });

    test('unrelated messages map to no events', () {
      expect(mapServerMessage(LiveServerMessage()), isEmpty);
    });
  });
}