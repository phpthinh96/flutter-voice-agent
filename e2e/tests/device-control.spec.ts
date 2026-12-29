import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { expect, test } from '@playwright/test';

const here = path.dirname(fileURLToPath(import.meta.url));

// Scoped to what exists on `main` (commit c8ae0bf "chore: empty root commit"):
// the device-control UI (accessibility permission state indicators,
// tool-call confirmation UI) is NOT implemented on main yet — it ships in
// PR #1 feat/phase2-accessibility-service and PR #2 feat/phase2-tools-agent-loop.
// These tests are the UI-level contract for that surface: when the app lands
// on main (or the built web bundle is available), the same assertions should
// hold without edits. When the app is absent, tests skip with an explicit
// reason instead of failing, so the suite stays honest about coverage.

const repoRoot = path.resolve(here, '..', '..');
const webEntry = process.env.DEVICE_CONTROL_E2E_ENTRY ??
  [
    path.join(repoRoot, 'build', 'web', 'index.html'),
    path.join(repoRoot, 'web', 'index.html'),
    path.join(repoRoot, 'build', 'web', 'main.dart.js'),
  ].find((p) => fs.existsSync(p));
const hasBuiltApp = Boolean(webEntry);

const skipReason = hasBuiltApp
  ? ''
  : 'No built web app on main (no pubspec.yaml / lib/ / web build output); the ' +
    'device-control UI ships in PR #1 and PR #2, which are not merged to main.';

// Selector families for the device-control contract. Each family matches any
// reasonable implementation of the permission-state / tool-safety UI.
const permissionStateLocators = [
  'main',
  'app',
  '[data-testid*="device-control"]',
  '[data-testid*="accessibility"]',
  '[aria-label*="device control" i]',
];

const permissionIndicators = [
  'text=/accessibility/i',
  'text=/permission/i',
  '[data-testid*="permission"]',
  '[data-testid*="accessibility-status"]',
];

const safetyIndicators = [
  'text=/confirm/i',
  'text=/blocking/i',
  '[data-testid*="confirm"]',
  '[data-testid*="safety"]',
];

async function visitApp(page: import('@playwright/test').Page) {
  const consoleErrors: string[] = [];
  page.on('console', (msg) => {
    if (msg.type() === 'error') consoleErrors.push(msg.text());
  });
  await page.goto(`file://${webEntry}`);
  await page.waitForLoadState('load');
  return consoleErrors;
}

test.describe('device-control UI on main', () => {
  test.describe.configure({ mode: 'serial' });

  test('app renders without console errors', async ({ page }) => {
    test.skip(!hasBuiltApp, skipReason);
    const consoleErrors = await visitApp(page);
    expect(consoleErrors, `unexpected console errors: ${consoleErrors.join('; ')}`).toEqual([]);
  });

  test('renders the device-control entry point', async ({ page }) => {
    test.skip(!hasBuiltApp, skipReason);
    await visitApp(page);
    const found = await Promise.all(
      permissionStateLocators.map(async (selector) =>
        (await page.locator(selector).first().count()) > 0,
      ),
    );
    expect(found.some(Boolean), 'no device-control root container found').toBeTruthy();
  });

  test('surfaces an accessibility permission-state indicator', async ({ page }) => {
    test.skip(!hasBuiltApp, skipReason);
    await visitApp(page);
    const found = await Promise.all(
      permissionIndicators.map(async (selector) =>
        (await page.locator(selector).first().count()) > 0,
      ),
    );
    expect(
      found.some(Boolean),
      'no accessibility permission-state indicator rendered',
    ).toBeTruthy();
  });

  test('renders a tool-call confirmation (BLOCKING vs NON_BLOCKING) affordance', async ({ page }) => {
    test.skip(!hasBuiltApp, skipReason);
    await visitApp(page);
    const found = await Promise.all(
      safetyIndicators.map(async (selector) =>
        (await page.locator(selector).first().count()) > 0,
      ),
    );
    expect(
      found.some(Boolean),
      'no tool-call safety/confirmation UI rendered',
    ).toBeTruthy();
  });

  test('Dart tool-executor safety model is reachable from the app', async ({ page }) => {
    // The BLOCKING vs NON_BLOCKING contract lives in the Dart layer
    // (lib/agent/agent_tools.dart + lib/agent/executor.dart on PR #2). It is
    // not reachable from a static web page, so this spec documents it as a
    // widget-test-level contract owned by the Dart suite (test/tool_executor_test.dart)
    // unless a real Dart layer is wired into the served app.
    const dartLayerPresent = fs.existsSync(path.join(repoRoot, 'lib', 'agent', 'agent_tools.dart'));
    test.skip(
      !dartLayerPresent || !hasBuiltApp,
      dartLayerPresent
        ? 'Dart layer present but no built web app to serve it from.'
        : 'Dart agent layer (lib/agent/) is not on main; the BLOCKING/NON_BLOCKING ' +
          'safety model is asserted by the Dart widget/unit tests owned by the app team ' +
          '(see test/tool_executor_test.dart on PR #2 feat/phase2-tools-agent-loop).',
    );
    // If the Dart layer ever ships to main with a servable bundle, assert the
    // declarations here: mutating tools are BLOCKING, read_screen NON_BLOCKING.
    await visitApp(page);
    const declarations = await page.evaluate(() => {
      const source = document.documentElement.innerHTML;
      return {
        hasReadScreen: source.includes('read_screen'),
        hasBlockingModes: source.includes('BLOCKING') && source.includes('NON_BLOCKING'),
      };
    });
    expect(declarations.hasReadScreen).toBeTruthy();
    expect(declarations.hasBlockingModes).toBeTruthy();
  });
});