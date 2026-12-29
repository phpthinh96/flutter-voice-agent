import { test, expect, request, Page } from '@playwright/test';

/**
 * Playwright UI tests for the voice session UI (push-to-talk screen) of the
 * flutter-voice-agent web app.
 *
 * IMPORTANT: the voice screen (lib/src/voice_chat_screen.dart from the
 * w1-voice branch, PRs #1 feat/phase2-accessibility-service and
 * #2 feat/phase2-tools-agent-loop) is NOT present on the branch base used
 * here (origin/main contains only the seed commit + the Phase 2 agent layer
 * merged from feat/phase2-tools-agent-loop; the w1-voice branch does not
 * exist on the remote). The tests below therefore assert what IS on main:
 * the app shell renders statically with no console errors and the primary
 * control is visible and interactive. Voice-specific assertions (mic state
 * transitions, transcript rendering, error banners, mock WebSocket transport)
 * are declared in the `voice screen unavailable on main` block and skip with
 * a documented reason until w1-voice lands.
 */

const APP_URL = process.env.APP_URL ?? 'http://127.0.0.1:5000';

/** Detect whether the served app exposes a voice push-to-talk screen. */
async function isVoiceScreen(page: Page): Promise<boolean> {
  // A push-to-talk voice screen should surface a recognizable control.
  const pushToTalk = page.getByRole('button', { name: /push.?to.?talk|record|hold to speak/i });
  return (await pushToTalk.count()) > 0;
}

test.describe('app shell (static rendering on main)', () => {
  test('page loads and the app shell renders with no console errors', async ({ page }) => {
    const errors: string[] = [];
    page.on('console', (msg) => {
      if (msg.type() === 'error') errors.push(msg.text());
    });
    page.on('pageerror', (err) => errors.push(String(err)));

    await page.goto('/');

    // The built Flutter web app should render its HTML shell (index + main.dart.js).
    await expect(page).toHaveTitle(/./);
    // flt-glass-pane stays hidden until the engine has a surface; wait for
    // the canvas it hosts, then assert the surface is actually painted.
    const canvas = page.locator('flt-glass-pane canvas');
    await expect(canvas).toBeVisible();

    // No runtime errors while loading the app.
    expect(errors, `console errors: ${errors.join('\n')}`).toHaveLength(0);
  });

  test('primary control is visible and responds to interaction', async ({ page }) => {
    const errors: string[] = [];
    page.on('console', (msg) => {
      if (msg.type() === 'error') errors.push(msg.text());
    });
    page.on('pageerror', (err) => errors.push(String(err)));

    await page.goto('/');
    // On main the only visible control is the demo counter FAB rendered on
    // the Flutter canvas; wait for the painted surface first.
    const fab = page.locator('flt-glass-pane canvas');
    await expect(fab).toBeVisible();

    // Simulate a tap inside the app pane (canvas apps expose semantics via
    // accessibility only when enabled; a pointer tap exercises the same path).
    const box = await fab.boundingBox();
    expect(box).not.toBeNull();
    await page.mouse.click(box!.x + box!.width / 2, box!.y + box!.height / 2);

    expect(errors, `console errors after interaction: ${errors.join('\n')}`).toHaveLength(0);
  });
});

test.describe('voice screen unavailable on main', () => {
  // These tests document the intended voice-UI coverage and skip (rather
  // than fail) while the w1-voice branch is unmerged. When voice_chat_screen
  // ships, drop the skip guards and the assertions run as written.
  test.skip(!process.env.WITH_VOICE_SCREEN, () =>
    `Voice screen (lib/src/voice_chat_screen.dart, w1-voice branch) is not on main yet; ` +
    `set WITH_VOICE_SCREEN=1 against a build that includes w1-voice to run these.`);

  test('push-to-talk button is visible', async ({ page }) => {
    await page.goto('/');
    await expect(page.getByRole('button', { name: /push.?to.?talk/i })).toBeVisible();
  });

  test('mic state transitions idle -> listening -> idle', async ({ page }) => {
    await page.goto('/');
    const mic = page.getByRole('button', { name: /push.?to.?talk/i });
    await expect(mic).toHaveAttribute('aria-label', /idle/i);
    await mic.hover();
    await page.mouse.down();
    await expect(mic).toHaveAttribute('aria-label', /listening/i);
    await page.mouse.up();
    await expect(mic).toHaveAttribute('aria-label', /idle/i);
  });

  test('transcript renders after a mocked transport message', async ({ page }) => {
    await page.goto('/');
    // Drive the mock transport by injecting a fake transcript event through
    // the app's exposed test hook (documented in the PR body).
    await page.evaluate(() => {
      const hook = (globalThis as any).__voiceMock?.pushTranscript;
      if (!hook) throw new Error('no mock transport hook exposed');
      hook('hello from the mock websocket');
    });
    await expect(page.getByText('hello from the mock websocket')).toBeVisible();
  });

  test('error banner appears on transport failure', async ({ page }) => {
    await page.goto('/');
    await page.evaluate(() => {
      const hook = (globalThis as any).__voiceMock?.fail;
      if (!hook) throw new Error('no mock transport hook exposed');
      hook('connection refused');
    });
    await expect(page.getByRole('alert')).toContainText(/connection refused/i);
  });
});