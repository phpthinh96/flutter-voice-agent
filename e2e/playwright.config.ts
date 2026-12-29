import { defineConfig } from '@playwright/test';

const baseUrl = process.env.E2E_BASE_URL ?? 'http://localhost:5000';

// Serves the Flutter web build (build/web) statically. Enable with:
//   E2E_STATIC_SERVE=1 npm test
// The Flutter app has no dev server of its own, so we serve `flutter build web`
// output instead of a Flutter-managed dev server.
const staticServeEnabled = process.env.E2E_STATIC_SERVE === '1';

export default defineConfig({
  testDir: './tests',
  timeout: 30_000,
  retries: 1,
  reporter: [['list'], ['html', { open: 'never' }]],
  use: {
    baseUrl,
    trace: 'retain-on-failure',
    screenshot: 'only-on-failure',
  },
  projects: [
    {
      name: 'chromium',
      use: { browserName: 'chromium' },
    },
  ],
  webServer: staticServeEnabled
    ? {
        command: 'npx http-server build/web -p 5000 -s',
        url: baseUrl,
        cwd: __dirname,
        reuseExistingServer: true,
        timeout: 30_000,
      }
    : undefined,
});