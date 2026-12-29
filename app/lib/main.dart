import 'package:flutter/material.dart';

import 'src/live_transport.dart';
import 'src/push_to_talk_controller.dart';
import 'src/sound_stream_adapters.dart';
import 'src/voice_chat_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  const apiKey = String.fromEnvironment('GEMINI_API_KEY');
  final controller = PushToTalkController(
    transport: GeminiLiveTransport(apiKey: apiKey),
    mic: SoundStreamMic(),
    audio: SoundStreamAudioOutput(),
  );

  runApp(VoiceChatApp(controller: controller));
}

class VoiceChatApp extends StatelessWidget {
  const VoiceChatApp({required this.controller, super.key});

  final PushToTalkController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Gemini Voice Chat',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
      ),
      home: VoiceChatScreen(session: controller.session),
    );
  }
}