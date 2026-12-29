/// Compile-time configuration for the voice agent app.
///
/// Secrets never live in source: [resolveGeminiApiKey] reads the value from
/// the build, injected with `--dart-define=GEMINI_API_KEY=...`.
library;

/// The Gemini API key baked in at build time, or null when not provided.
String? resolveGeminiApiKey() =>
    const String.fromEnvironment('GEMINI_API_KEY').trim();

/// Packages the model may ask the agent to launch via `launch_app`.
///
/// A fixed allowlist so a misbehaving model can never start arbitrary apps.
const Set<String> allowedToolPackages = <String>{
  'com.android.settings',
  'com.google.android.apps.youtube.music',
  'com.google.android.youtube',
  'com.android.chrome',
  'com.google.android.apps.maps',
  'com.google.android.calendar',
  'com.google.android.deskclock',
  'com.android.contacts',
  'com.google.android.dialer',
  'com.android.camera2',
  'com.android.calculator2',
  'com.whatsapp',
  'com.facebook.lite',
  'com.zingmp3',
};