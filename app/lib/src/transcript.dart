/// Who produced a piece of transcribed text in a Live session.
enum Speaker { user, model }

/// A single parsed transcript event coming from the Live API stream.
class TranscriptUpdate {
  const TranscriptUpdate._(this.speaker, this.text, this.isFinal);

  static TranscriptUpdate partial(Speaker speaker, String text) =>
      TranscriptUpdate._(speaker, text, false);

  static TranscriptUpdate final_(Speaker speaker, String text) =>
      TranscriptUpdate._(speaker, text, true);

  final Speaker speaker;
  final String text;
  final bool isFinal;
}

/// Parses raw Live API transcript payloads into [TranscriptUpdate]s.
///
/// The Live API emits incremental transcript snippets tagged as `partial`
/// (streaming) or `complete` (finalized). Malformed or blank payloads parse
/// to `null` instead of throwing.
abstract final class TranscriptParser {
  static TranscriptUpdate? parse(String kind, String speaker, String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    final role = switch (speaker) {
      'user' => Speaker.user,
      'model' => Speaker.model,
      _ => null,
    };
    if (role == null) return null;
    return switch (kind) {
      'partial' => TranscriptUpdate.partial(role, text),
      'complete' => TranscriptUpdate.final_(role, text),
      _ => null,
    };
  }
}

/// One line of conversation shown in the UI.
class ConversationLine {
  const ConversationLine({required this.role, required this.text});

  final Speaker role;
  final String text;

  @override
  bool operator ==(Object other) =>
      other is ConversationLine &&
      other.role == role &&
      other.text == text;

  @override
  int get hashCode => Object.hash(role, text);
}

/// Accumulates transcript updates into conversation lines.
///
/// Consecutive partials from the same speaker merge into one line while
/// streaming. A final update replaces the same-speaker line in place (or
/// appends a fresh one), and marks it closed so later updates for that
/// speaker start a new line.
class ConversationTranscript {
  final List<ConversationLine> _lines = [];

  List<ConversationLine> get lines => List.unmodifiable(_lines);

  void apply(TranscriptUpdate update) {
    if (update.text.trim().isEmpty) return;
    final last = _lines.isEmpty ? null : _lines.last;
    if (last != null && last.role == update.speaker) {
      if (update.isFinal || _streaming) {
        _lines[_lines.length - 1] =
            ConversationLine(role: last.role, text: update.text);
        _streaming = !update.isFinal;
        return;
      }
    }
    _lines.add(ConversationLine(role: update.speaker, text: update.text));
    _streaming = !update.isFinal;
  }

  bool _streaming = false;
}