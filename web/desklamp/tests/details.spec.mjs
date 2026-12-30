import { test, expect } from '@playwright/test';
import { withLibrary, closeSettings, openSettings, ready, search } from './helpers.mjs';

withLibrary();

/** Clicks "Copy details" and returns what was copied. @param {import('@playwright/test').Page} page */
async function copiedDetails(page) {
  await page.evaluate(() => { navigator.clipboard.writeText = async (/** @type {string} */ s) => { /** @type {any} */ (window).copied = s; }; });
  await openSettings(page);
  await page.locator('#copy-details').click();
  await expect(page.locator('#copy-note')).toHaveText('Copied');
  return page.evaluate(() => /** @type {any} */ (window).copied);
}

test('a background refresh of Details leaves a folder control that is being used alone', async ({ page }) => {
  const errors = await ready(page);
  await openSettings(page);
  const rm = page.locator('#folders-list li').first().getByRole('button', { name: /^Remove/ });
  await rm.click();
  await expect(rm).toContainText('from the index?');
  // Let the page refresh Details itself, as it does while documents are being read.
  await page.evaluate(() => new Promise((done) => { document.getElementById('q').dispatchEvent(new Event('input')); setTimeout(done, 1200); }));
  await expect(page.locator('#folders-list li').first().getByRole('button', { name: /from the index\?/ })).toBeFocused();
  expect(errors).toEqual([]);
});

test('the progress bar in Details keeps filling while documents are read, and is not rebuilt', async ({ page }) => {
  const errors = await ready(page);
  await openSettings(page);
  // Slow each document down so the read lasts several refreshes of Details.
  await page.evaluate(() => {
    const read = Blob.prototype.arrayBuffer;
    Blob.prototype.arrayBuffer = async function () { await new Promise((r) => setTimeout(r, 300)); return read.call(this); };
  });
  await page.locator('#rebuild').click();
  await page.locator('#rebuild').click();
  const bar = page.locator('#settings-waits .bar').first();
  await expect(bar).toBeVisible();
  await bar.evaluate((el) => {
    /** @type {any} */ (el).dataset.mark = '1';
    /** @type {any} */ (window).barValues = [];
    new MutationObserver(() => /** @type {any} */ (window).barValues.push(Number(el.getAttribute('aria-valuenow')))).observe(el, { attributes: true, attributeFilter: ['aria-valuenow'] });
  });
  await expect(page.locator('#progress')).toBeEmpty({ timeout: 30000 });
  const seen = await page.evaluate(() => /** @type {any} */ (window).barValues);
  expect(seen.length).toBeGreaterThan(1);
  expect(seen).toEqual([...seen].sort((a, b) => a - b));
  expect(errors).toEqual([]);
});

test('reading shows a progress bar with a count, a percentage and an accessible value, then clears', async ({ page }) => {
  await page.addInitScript(() => {
    window.bars = [];
    new MutationObserver(() => {
      const b = document.querySelector('#bar');
      if (b && !b.hidden && b.getAttribute('aria-valuenow') !== null) window.bars.push({ now: b.getAttribute('aria-valuenow'), label: b.getAttribute('aria-label') });
    }).observe(document, { subtree: true, attributes: true, childList: true, characterData: true });
  });
  await ready(page);
  const bars = await page.evaluate(() => window.bars);
  expect(bars.length).toBeGreaterThan(0);
  expect(bars.every((b) => /^Reading documents: \d+ of \d+ \(\d+%\)/.test(b.label) && Number(b.now) >= 0 && Number(b.now) <= 100)).toBe(true);
  await expect(page.locator('#boot')).toHaveCount(0);
  await expect(page.locator('#wait')).toBeHidden();
});

test('the main window is search and a bottom bar; the Details panel under it holds the controls', async ({ page }) => {
  await ready(page);
  await expect(page.locator('#settings')).toBeHidden();
  for (const id of ['#reindex', '#add-folder', '#copy-details']) await expect(page.locator(id)).toBeHidden();
  await expect(page.locator('footer button:visible')).toHaveCount(1);
  await expect(page.locator('#settings-open')).toHaveAttribute('aria-expanded', 'false');
  await openSettings(page);
  await expect(page.locator('#settings-open')).toHaveAttribute('aria-expanded', 'true');
  await expect(page.locator('#q')).toBeVisible();
  await expect(page.locator('#settings h2')).toHaveText(['Library', 'Sources', 'Index location', 'Technical details']);
  await expect(page.locator('#problems-count')).toHaveText('3');
  await expect(page.locator('#reindex')).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(page.locator('#settings')).toBeHidden();
  await expect(page.locator('#q')).toBeFocused();
  await page.keyboard.press('Control+,');
  await expect(page.locator('#settings')).toBeVisible();
});

test('lists problem documents', async ({ page }) => {
  await ready(page);
  await openSettings(page);
  await expect(page.locator('#problems')).not.toHaveAttribute('open', '');
  await expect(page.locator('#problems summary')).toHaveText('Documents with problems (3)');
  await page.locator('#problems summary').click();
  await expect(page.locator('#problems-list li')).toHaveText([
    'broken.pdf: could not be read',
    'Oscillator Unit OU-200.pdf: 1 of 6 pages have no text',
    'Scanned Sheet.pdf: no searchable text (scanned images); search cannot find anything in it',
  ]);
});

test('copied details have debug info and state, without any document words', async ({ page }) => {
  await ready(page);
  await search(page, 'oscillator');
  const report = await copiedDetails(page);
  for (const heading of ['Summary', 'Debug info', 'Timings', 'Recent actions']) expect(report).toContain(`== ${heading}`);
  expect(report).toMatch(/browser: .*Chromium/);
  expect(report).toMatch(/devicePixelRatio/);
  expect(report).toMatch(/theme (light|dark)/);
  expect(report).toMatch(/index format \d+/);
  expect(report).toMatch(/\d+ documents, \d+ pages/);
  expect(report).toMatch(/\d+ with problems, \d+ unreadable; 0 errors or warnings/);
  expect(report).not.toContain('== Errors and warnings');
  expect(report).toMatch(/startup until ready: 1x/);
  expect(report).toMatch(/search, \d+ matching pages/);
  expect(report).not.toContain('search, oscillator');
  // Neither the file names, the search word nor any document text may appear.
  expect(report).not.toMatch(/broken\.pdf|oscillator|OU-200/i);
});

test('copied details keep error types but mask error words', async ({ page }) => {
  await ready(page);
  await page.evaluate(() => {
    console.error(new TypeError('Cannot read secret-search-term of Oscillator-Unit.pdf'));
    console.warn('Warning: could not open "Oscillator Document OU-200.pdf" for term pressure');
    setTimeout(() => { throw new RangeError('Boom oscillatorword'); }, 0);
  });
  await page.waitForFunction(() => document.readyState === 'complete');
  await page.evaluate(() => new Promise((r) => setTimeout(r, 0)));
  const report = await copiedDetails(page);
  expect(report).toContain('== Errors and warnings');
  expect(report).toMatch(/error: TypeError \[Words\]/);
  expect(report).toMatch(/uncaught: RangeError \[Words\]/);
  expect(report).not.toMatch(/secret|oscillator|pressure|OU-200/i);
});

test('Details opens and closes with a fade, or at once when less motion is asked for', async ({ page }) => {
  const errors = await ready(page);
  await page.evaluate(() => {
    window.fades = 0;
    const start = document.startViewTransition.bind(document);
    document.startViewTransition = (f) => { window.fades++; return start(f); };
  });
  await openSettings(page);
  await closeSettings(page);
  expect(await page.evaluate(() => window.fades)).toBe(2);
  await page.emulateMedia({ reducedMotion: 'reduce' });
  await openSettings(page);
  expect(await page.evaluate(() => window.fades)).toBe(2);
  // Without View Transitions at all (an older browser) the screens still change.
  await closeSettings(page);
  await page.evaluate(() => { document.startViewTransition = undefined; });
  await page.emulateMedia({ reducedMotion: 'no-preference' });
  await openSettings(page);
  await closeSettings(page);
  expect(errors).toEqual([]);
});

test('short steps show in Details only, never in the footer', async ({ page }) => {
  const errors = await ready(page);
  const seen = await page.evaluate(() => window.progress.filter(Boolean));
  expect(seen.filter((t) => /Loading the index|Saving the index|documents found/.test(t))).toEqual([]);
  expect(seen.some((t) => t.startsWith('Reading'))).toBe(true);
  expect(errors).toEqual([]);
});
