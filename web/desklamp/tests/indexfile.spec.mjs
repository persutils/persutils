import { test, expect } from '@playwright/test';
import { gzipSync } from 'node:zlib';
import { withLibrary, shared, READABLE, closeSettings, newPc, openSettings, search, topHit } from './helpers.mjs';

withLibrary();

test('the welcome screen asks where to keep the index, and another PC opens it instead of reading every document', async ({ browser }) => {
  const { page: a, errors } = await newPc(browser, null);
  await expect(a.locator('#setup-hint')).toContainText('behind the picker window');
  await a.locator('#pick').click();
  // Step 1 done: reading starts, and the welcome screen waits for step 2.
  await expect(a.locator('#setup-folder-done')).toContainText('✓ Documents');
  await expect(a.locator('#count')).toContainText(`${READABLE + shared.extra} documents`, { timeout: 30000 });
  await expect(a.locator('#setup')).toBeVisible();
  await a.locator('#setup-save').click();
  await expect(a.locator('#setup')).toBeHidden();
  await openSettings(a);
  await expect(a.locator('#s-file')).toHaveText('Index location');
  await expect(a.locator('#file-state')).toContainText('DeskLamp index.dlx · Up to date · saved');
  await expect(a.locator('#file-state')).toContainText('by this PC');
  await expect(a.locator('#file-open')).toHaveText('Open another index file');
  const saved = await a.evaluate(() => window.indexData);
  expect(saved.b64.length).toBeGreaterThan(1000);

  const { page: b, errors: errorsB } = await newPc(browser, saved);
  await b.locator('#setup-open').click();
  await expect(b.locator('#setup-file-text')).toContainText(`${READABLE + shared.extra} documents loaded`);
  // Both pickers filter on the index extension only, and the suggested name has it, so a saved file shows by default.
  for (const o of [...(await a.evaluate(() => window.pickerOptions)), ...(await b.evaluate(() => window.pickerOptions))]) {
    expect(o.types).toEqual([{ description: 'DeskLamp index', accept: { 'application/x-desklamp-index': ['.dlx'] } }]);
    expect(o.excludeAcceptAllOption ?? false).toBe(false);
    if (o.suggestedName) expect(o.suggestedName).toMatch(/\.dlx$/);
  }
  await b.locator('#pick').click();
  await expect(b.locator('#setup')).toBeHidden();
  await expect(b.locator('#count')).toContainText(`${READABLE + shared.extra} documents`);
  await search(b, 'oscillator unit');
  expect(await topHit(b)).toBe('Oscillator Unit OU-200.pdf p1');
  expect(await b.evaluate(() => window.progress.some((p) => p?.includes('Reading documents')))).toBe(false);
  await expect(b.locator('#file-allow')).toBeHidden();
  await expect(b.locator('#file-status')).toContainText('Index synced');
  await openSettings(b);
  await expect(b.locator('#file-state')).toContainText('by another PC');
  await expect(b.locator('#folders-list li')).toHaveCount(1);

  // A correction saved on one PC reaches the other when it comes back to DeskLamp.
  await closeSettings(a);
  await search(a, 'oscillator unit');
  await a.keyboard.press('F2');
  await a.locator('#edit-title').fill('Bench oscillator');
  await a.locator('#edit button[value="save"]').click();
  await expect.poll(() => a.evaluate(() => window.indexData.t)).toBeGreaterThan(saved.t);
  const newer = await a.evaluate(() => window.indexData);
  await b.evaluate((d) => { window.setIndexFile(d); document.dispatchEvent(new Event('visibilitychange')); }, newer);
  await closeSettings(b);
  await search(b, 'oscillator unit');
  await expect(b.locator('#results .top h2')).toHaveText('Bench oscillator');
  await openSettings(b);

  await b.locator('#file-stop').click();
  await expect(b.locator('#file-state')).toContainText('No location chosen');
  expect([...errors, ...errorsB]).toEqual([]);
});

test('an index file that may not be written yet shows Allow in the bottom bar, and saves once allowed', async ({ browser }) => {
  const { page: a } = await newPc(browser, null);
  await a.locator('#pick').click();
  await a.locator('#setup-save').click();
  await expect(a.locator('#setup')).toBeHidden();
  const saved = await a.evaluate(() => window.indexData);

  const { page: b, errors } = await newPc(browser, saved);
  await b.evaluate(() => {
    const open = window.showOpenFilePicker;
    window.showOpenFilePicker = async (o) => {
      const [f] = await open(o);
      let allowed = false;
      f.queryPermission = async ({ mode }) => (mode === 'read' || allowed ? 'granted' : 'prompt');
      f.requestPermission = async () => { allowed = true; return 'granted'; };
      return [f];
    };
  });
  await b.locator('#setup-open').click();
  await b.locator('#pick').click();
  await expect(b.locator('#setup')).toBeHidden();
  await expect(b.locator('#file-allow')).toBeVisible();
  await expect(b.locator('#file-status')).toHaveText("Index file can't be updated");
  await expect(b.locator('#settings-flag')).toBeHidden();
  await b.locator('#file-allow').click();
  await expect(b.locator('#file-allow')).toBeHidden();
  await expect(b.locator('#file-status')).toContainText('Index synced');
  await expect.poll(() => b.evaluate(() => window.indexData.t)).toBeGreaterThan(saved.t);
  expect(errors).toEqual([]);
});

test('a newer index file saved by another PC is loaded while DeskLamp stays open', async ({ browser }) => {
  const { page: a } = await newPc(browser, null);
  await a.locator('#pick').click();
  await expect(a.locator('#count')).toContainText(`${READABLE + shared.extra} documents`, { timeout: 30000 });
  await expect(a.locator('#progress')).toBeEmpty();
  await a.locator('#setup-save').click();
  await expect(a.locator('#setup')).toBeHidden();
  const saved = await a.evaluate(() => window.indexData);
  const { page: b, errors } = await newPc(browser, saved);
  // A stand-in for the browser's file watcher: the test reports a change the way the browser would.
  await b.evaluate(() => {
    window.FileSystemObserver = class { constructor(cb) { this.cb = cb; } async observe(h) { if (h.kind === 'file') window.fileChanged = () => this.cb([{ type: 'modified' }]); } disconnect() {} };
  });
  await b.locator('#setup-open').click();
  await b.locator('#pick').click();
  await expect(b.locator('#setup')).toBeHidden();
  expect(await b.evaluate(() => window.progress.some((p) => p?.includes('Reading documents')))).toBe(false);

  await search(a, 'oscillator unit');
  await a.keyboard.press('F2');
  await a.locator('#edit-title').fill('Bench oscillator');
  await a.locator('#edit button[value="save"]').click();
  await expect.poll(() => a.evaluate(() => window.indexData.t)).toBeGreaterThan(saved.t);
  const newer = await a.evaluate(() => window.indexData);
  await b.evaluate((d) => { window.setIndexFile(d); window.fileChanged(); }, newer);
  await search(b, 'oscillator unit');
  await expect(b.locator('#results .top h2')).toHaveText('Bench oscillator', { timeout: 10000 });
  expect(errors).toEqual([]);
});

test('a file that is not a DeskLamp index is refused and the index on this PC is kept', async ({ browser }) => {
  const { page, errors } = await newPc(browser, { b64: Buffer.from(gzipSync(Buffer.from('not an index'))).toString('base64'), t: 5 });
  await page.locator('#pick').click();
  await expect(page.locator('#count')).toContainText(`${READABLE + shared.extra} documents`, { timeout: 30000 });
  await page.locator('#setup-open').click();
  await expect(page.locator('#setup-status')).toContainText('could not be loaded');
  await expect(page.locator('#count')).toContainText(`${READABLE + shared.extra} documents`);
  expect(errors).toEqual([]);
});

test('the welcome screen says what went wrong, instead of staying silent', async ({ browser }) => {
  const { page: a, errors } = await newPc(browser, null);
  // A folder picker that fails for another reason than a cancel says so.
  await a.evaluate(() => { window.showDirectoryPicker = async () => { throw new DOMException('blocked', 'SecurityError'); }; });
  await a.locator('#pick').click();
  await expect(a.locator('#setup-status')).toContainText('That did not work (SecurityError)');
  // A cancelled picker stays quiet.
  await a.evaluate(() => { window.showDirectoryPicker = async () => { throw new DOMException('cancelled', 'AbortError'); }; });
  await a.locator('#pick').click();
  await expect(a.locator('#setup-status')).toContainText('SecurityError');
  expect(errors).toEqual([]);
});
