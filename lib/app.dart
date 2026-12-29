/// The app root widget: wires the push-to-talk [VoiceChatScreen] into a
/// Material app shell.
library;

import 'package:material_ui/material_ui.dart';

import 'src/voice_session.dart';
import 'src/voice_chat_screen.dart';

/// Root of the voice agent app.
class VoiceAgentApp extends StatelessWidget {
  const VoiceAgentApp({
    required this.session,
    this.autoStart = false,
    super.key,
  });

  /// The push-to-talk session driving the chat screen.
  final VoiceSession session;

  /// Engages the mic immediately; set by the AssistantRole entry.
  final bool autoStart;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Voice Agent',
        localizationsDelegates: const [DefaultMaterialLocalizations.delegate],
        theme: ThemeData(colorSchemeSeed: const Color(0xFF1A73E8)),
        home: VoiceChatScreen(session: session, autoStart: autoStart),
      );
}