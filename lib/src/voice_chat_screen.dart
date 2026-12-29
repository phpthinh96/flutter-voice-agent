import 'dart:async';

import 'package:flutter/material.dart';

import 'push_to_talk_controller.dart';
import 'transcript.dart';
import 'voice_session.dart';

/// The single push-to-talk screen: a big mic button, live transcript,
/// status chip and error banners.
class VoiceChatScreen extends StatefulWidget {
  const VoiceChatScreen({
    required this.session,
    this.pushToTalk,
    this.apiKeyProvider,
    this.autoStart = false,
    super.key,
  });

  final VoiceSession session;

  /// The push-to-talk controller that owns mic capture and audio playback.
  /// When provided, start/stop go through it so the mic actually records.
  final PushToTalkController? pushToTalk;

  /// Supplies the API key when the session starts. Defaults to the build-time
  /// `GEMINI_API_KEY` dart-define; tests inject a fixed key instead.
  final String? Function()? apiKeyProvider;

  /// When true the screen engages the mic immediately on open, used by the
  /// Android AssistantRole entry which launches straight into a voice turn.
  final bool autoStart;

  @override
  State<VoiceChatScreen> createState() => _VoiceChatScreenState();
}

class _VoiceChatScreenState extends State<VoiceChatScreen> {
  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSessionChanged);
    if (widget.autoStart) unawaited(_toggle());
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSessionChanged);
    super.dispose();
  }

  void _onSessionChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _toggle() async {
    final controller = widget.pushToTalk;
    if (controller != null) {
      if (widget.session.isListening) {
        await controller.end();
      } else {
        await controller.begin();
      }
      return;
    }
    if (widget.session.isListening) {
      await widget.session.stop();
    } else {
      await widget.session.start(
          apiKey: (widget.apiKeyProvider ??
              () => const String.fromEnvironment('GEMINI_API_KEY'))());
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final fabVisible = session.state == VoiceSessionState.idle;
    final theme = Theme.of(context);
    final (icon, label) = switch (session.state) {
      VoiceSessionState.idle => (Icons.mic_none_rounded, 'Hold to talk'),
      VoiceSessionState.connecting => (
          Icons.sync_rounded,
          'Connecting…'
        ),
      VoiceSessionState.listening => (
          Icons.mic_rounded,
          'Tap to stop'
        ),
      VoiceSessionState.speaking => (
          Icons.volume_up_rounded,
          'Gemini is speaking…'
        ),
    };

    return Scaffold(
      appBar: AppBar(title: const Text('Gemini Voice Chat')),
      floatingActionButton: fabVisible
          ? FloatingActionButton(
              key: const Key('voice-assistant-fab'),
              tooltip: 'Ask the assistant',
              heroTag: 'voice-assistant-fab',
              onPressed: _toggle,
              child: const Icon(Icons.mic_rounded),
            )
          : null,
      body: Column(
        children: [
          if (session.errorMessage != null)
            _ErrorBanner(message: session.errorMessage!),
          Padding(
            padding: const EdgeInsets.all(24),
            child: _StatusChip(
              state: session.state,
              connectionError: session.isConnectionError,
            ),
          ),
          Expanded(
            child: session.transcript.isEmpty
                ? const _TranscriptEmptyState()
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: session.transcript.length,
                    itemBuilder: (context, index) => _TranscriptLine(
                      line: session.transcript[index],
                    ),
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: FilledButton.icon(
                onPressed: session.state == VoiceSessionState.connecting
                    ? null
                    : _toggle,
                icon: Icon(icon, size: 36),
                label: Text(label, style: theme.textTheme.titleLarge),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(72),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.state, this.connectionError = false});

  final VoiceSessionState state;

  /// True when the last session error was a WebSocket connection failure;
  /// the chip switches to the red connection-failed variant.
  final bool connectionError;

  String get _label => switch (state) {
        VoiceSessionState.idle => 'Idle',
        VoiceSessionState.connecting => 'Connecting',
        VoiceSessionState.listening => 'Listening…',
        VoiceSessionState.speaking => 'Speaking',
      };

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: connectionError
          ? Chip(
              label: Text('Không kết nối được',
                  style: TextStyle(color: colorScheme.onErrorContainer)),
              backgroundColor: colorScheme.errorContainer,
              avatar: Icon(Icons.error_outline_rounded,
                  size: 18, color: colorScheme.onErrorContainer),
            )
          : Chip(
              label: Text(_label),
              backgroundColor:
                  Theme.of(context).colorScheme.surfaceContainerHigh,
            ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: colorScheme.onErrorContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: TextStyle(color: colorScheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}

class _TranscriptEmptyState extends StatelessWidget {
  const _TranscriptEmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 48),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('🎙️'),
            const SizedBox(height: 12),
            Text(
              'Your conversation transcript will appear here.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ],
        ),
      ),
    );
  }
}

class _TranscriptLine extends StatelessWidget {
  const _TranscriptLine({required this.line});

  final ConversationLine line;

  @override
  Widget build(BuildContext context) {
    final isUser = line.role == Speaker.user;
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        constraints: const BoxConstraints(maxWidth: 320),
        decoration: BoxDecoration(
          color: isUser
              ? Theme.of(context).colorScheme.primaryContainer
              : Theme.of(context).colorScheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(line.text),
      ),
    );
  }
}