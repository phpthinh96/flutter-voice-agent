import 'package:flutter_test/flutter_test.dart';
import 'package:voice_agent/src/transcript.dart';

void main() {
  group('TranscriptParser', () {
    test('parses a partial user event into a TranscriptUpdate', () {
      final update = TranscriptParser.parse(
          'partial', 'user', 'Hello there')!;
      expect(update.speaker, Speaker.user);
      expect(update.isFinal, isFalse);
      expect(update.text, 'Hello there');
    });

    test('parses a final model event', () {
      final update = TranscriptParser.parse('complete', 'model', 'Hi!')!;
      expect(update.speaker, Speaker.model);
      expect(update.isFinal, isTrue);
      expect(update.text, 'Hi!');
    });

    test('returns null for malformed events', () {
      expect(TranscriptParser.parse('partial', 'ghost', 'x'), isNull);
      expect(TranscriptParser.parse('nonsense', 'user', 'x'), isNull);
      expect(TranscriptParser.parse('complete', 'user', '   '), isNull);
    });
  });

  group('ConversationTranscript', () {
    test('merges consecutive partials from the same speaker', () {
      final t = ConversationTranscript();
      t.apply(TranscriptUpdate.partial(Speaker.user, 'Hel'));
      t.apply(TranscriptUpdate.partial(Speaker.user, 'Hello'));
      expect(t.lines, [ConversationLine(role: Speaker.user, text: 'Hello')]);
    });

    test('finalizes a partial line in place', () {
      final t = ConversationTranscript();
      t.apply(TranscriptUpdate.partial(Speaker.model, 'Hi '));
      t.apply(TranscriptUpdate.final_(Speaker.model, 'Hi there!'));
      expect(t.lines, [ConversationLine(role: Speaker.model, text: 'Hi there!')]);
    });

    test('finalizing an unknown speaker appends a fresh line', () {
      final t = ConversationTranscript();
      t.apply(TranscriptUpdate.final_(Speaker.user, 'Question?'));
      t.apply(TranscriptUpdate.final_(Speaker.model, 'Answer.'));
      expect(t.lines.length, 2);
      expect(t.lines.last.text, 'Answer.');
    });

    test('new speaker after partial opens a new line', () {
      final t = ConversationTranscript();
      t.apply(TranscriptUpdate.partial(Speaker.user, 'um '));
      t.apply(TranscriptUpdate.partial(Speaker.model, 'I think '));
      expect(t.lines.length, 2);
      expect(t.lines.first.text, 'um ');
    });

    test('empty updates are ignored', () {
      final t = ConversationTranscript();
      t.apply(TranscriptUpdate.partial(Speaker.user, ''));
      expect(t.lines, isEmpty);
    });
  });
}