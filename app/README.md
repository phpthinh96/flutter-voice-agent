# voice_agent

A Flutter push-to-talk voice chat app powered by the Gemini Live API
(`gemini-live-1`): tap the mic button, speak, and stream both voice audio
(16 kHz PCM in, 24 kHz PCM out) and a live text transcript.

## Requirements

- Flutter 3.50+ (Android)
- A Gemini API key with Live API access

## Running with your API key

The API key is **never hardcoded** — it is compiled in via `--dart-define`:

```sh
flutter run --dart-define=GEMINI_API_KEY=your-key-here
```

For a debug APK:

```sh
flutter build apk --debug --dart-define=GEMINI_API_KEY=your-key-here
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

If you don't pass a key (or pass an empty one), the app shows an error
banner asking for `GEMINI_API_KEY` instead of crashing.

## Testing

```sh
flutter test      # 49 offline unit + widget tests, no device or key needed
flutter analyze   # lints clean
```

Tests use fake transports and faked mic/audio streams, so the whole state
machine (session, transcript parsing, push-to-talk controller) and the UI
are verified offline.
