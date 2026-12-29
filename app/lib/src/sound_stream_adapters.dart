import 'dart:typed_data';

import 'package:sound_stream/sound_stream.dart';

import 'push_to_talk_controller.dart';

/// [MicController] backed by [sound_stream]'s [RecorderStream]
/// (16 kHz 16-bit PCM chunks).
class SoundStreamMic implements MicController {
  SoundStreamMic() : _recorder = RecorderStream();

  final RecorderStream _recorder;

  @override
  Future<Stream<List<int>>> start() async {
    await _recorder.initialize(sampleRate: 16000);
    await _recorder.start();
    return _recorder.audioStream;
  }

  @override
  Future<void> stop() async {
    await _recorder.stop();
  }

  @override
  Future<void> dispose() async {
    try {
      await _recorder.stop();
    } catch (_) {
      // Best-effort teardown.
    }
  }
}

/// [ModelAudioOutput] backed by [sound_stream]'s [PlayerStream]
/// (24 kHz PCM playback).
class SoundStreamAudioOutput implements ModelAudioOutput {
  SoundStreamAudioOutput() : _player = PlayerStream();

  final PlayerStream _player;

  @override
  Future<void> initialize() async {
    await _player.initialize(sampleRate: 24000);
  }

  @override
  Future<void> start() async {
    await _player.start();
  }

  @override
  Future<void> write(List<int> pcm) async {
    if (pcm.isEmpty) return;
    await _player.writeChunk(Uint8List.fromList(pcm));
  }

  @override
  Future<void> dispose() async {
    try {
      await _player.stop();
    } catch (_) {
      // Best-effort teardown.
    }
  }
}