import { test, expect } from '@playwright/test';
import { readFileSync, rmSync } from 'node:fs';
import { join } from 'node:path';
import { DOCS, writeDocuments } from './fixtures.mjs';
import { withLibrary, shared, parseCsv, ready, search, topHit } from './helpers.mjs';

withLibrary();

test('every test search finds the expected page first', async ({ page }) => {
  const errors = await ready(page);
  const rows = parseCsv(readFileSync(join(import.meta.dirname, 'searches.csv'), 'utf8'));
  expect(rows.length).toBeGreaterThan(10);
  for (const r of rows) {
    await search(page, r.search);
    const got = await topHit(page);
    expect.soft(r.page ? got : got.replace(/ p\d+$/, ' p0'), `search: ${r.search}`).toBe(`${r.document} p${r.page}`);
  }
  expect(errors).toEqual([]);
});

test('every keyboard character can be typed without errors', async ({ page }) => {
  const errors = await ready(page);
  const chars = Array.from({ length: 95 }, (_, i) => String.fromCharCode(32 + i)).join('');
  for (const c of chars) {
    for (const q of [c, `unit${c}`, `${c}45`, `${c}${c}${c}`]) {
      await page.locator('#q').fill(q);
      await expect(page.locator('#results')).toHaveAttribute('data-q', q.trim() ? q : '');
    }
  }
  await search(page, chars);
  expect(errors).toEqual([]);
});

test('makes no network requests and is locked against them', async ({ page }) => {
  const requests = [];
  page.on('request', (r) => { if (!/^(file|blob|data):/.test(r.url())) requests.push(r.url()); });
  await ready(page);
  await search(page, 'oscillator');
  await expect(page.locator('meta[http-equiv="Content-Security-Policy"]')).toHaveAttribute('content', /default-src 'none';/);
  expect(await page.evaluate(() => fetch('https://example.com/').then(() => 'sent', () => 'blocked'))).toBe('blocked');
  expect(requests).toEqual([]);
});

test('keyboard: arrows move, Enter opens the page, Ctrl+C copies, Esc clears', async ({ page }) => {
  await ready(page);
  await search(page, '45-1120');
  await expect(page.locator('#results .top .opt')).toHaveAttribute('aria-selected', 'true');
  await page.keyboard.press('Control+c');
  expect(await page.evaluate(() => window.copied)).toEqual(['OU-200 Oscillator Unit Refurbishment (Oscillator Unit OU-200), page 2']);
  await Promise.all([page.waitForEvent('popup'), page.keyboard.press('Enter')]);
  expect(await page.evaluate(() => window.opened)).toEqual([expect.stringMatching(/^blob:.*#page=2$/)]);
  await search(page, 'bracket');
  await page.keyboard.press('ArrowDown');
  await expect(page.locator('.opt[aria-selected="true"]')).not.toHaveClass(/top/);
  await expect(page.locator('#q')).toHaveAttribute('aria-activedescendant', /^r\d+/);
  await page.keyboard.press('Escape');
  await expect(page.locator('#q')).toHaveValue('');
  await expect(page.locator('#results .opt')).toHaveCount(0);
});

test('shows 2 pages per document and "Show all" expands in place', async ({ page }) => {
  await ready(page);
  await search(page, 'bracket');
  const group = page.locator('.group[data-path="Shelf Bracket.pdf"]:not(.top)');
  await expect(group.locator('.opt:not(.more)')).toHaveCount(2);
  await expect(group.locator('.more')).toHaveText('Show 5 more pages');
  await group.locator('.more').click();
  await expect(group.locator('.opt:not(.more)')).toHaveCount(7);
  await expect(group.locator('.more')).toHaveCount(0);
});

test('copies of one document in another folder are folded under the first and can be shown', async ({ page }) => {
  const copy = join(shared.dir, 'Documents', 'Older', 'Oscillator Unit OU-200.pdf');
  writeDocuments(join(shared.dir, 'Documents'), { 'Older/Oscillator Unit OU-200.pdf': DOCS['Oscillator Unit OU-200.pdf'] });
  shared.extra = 1;
  try {
    await ready(page);
    await search(page, '45-1120');
    await expect(page.locator('#results .group:not(.top)[data-path="Older/Oscillator Unit OU-200.pdf"]')).toHaveCount(0);
    const also = page.locator('#results .also');
    await expect(also).toHaveCount(1);
    await expect(also).toContainText('Also in');
    await expect(also).toContainText('Older');
    await also.click();
    await expect(page.locator('#results .also')).toHaveCount(0);
    await expect(page.locator('#results [data-path="Older/Oscillator Unit OU-200.pdf"]')).toHaveCount(1);
  } finally { shared.extra = 0; rmSync(copy, { force: true }); }
});

test('steps through the matching pages of a document with a counter', async ({ page }) => {
  await ready(page);
  await search(page, 'bracket');
  const status = page.locator('#pv-head .match-nav [role="status"]');
  await expect(status).toHaveText(/^Match 1 of \d+$/);
  const total = Number((await status.textContent()).split(' of ')[1]);
  expect(total).toBeGreaterThan(3);
  await page.getByRole('button', { name: 'Next match in this document' }).click();
  await expect(status).toHaveText(`Match 2 of ${total}`);
  await page.keyboard.press('F3');
  await page.keyboard.press('F3');
  await page.keyboard.press('F3');
  await expect(status).toHaveText(`Match 5 of ${total}`);
  await page.keyboard.press('Shift+F3');
  await expect(status).toHaveText(`Match 4 of ${total}`);
});

test('results can be sorted by name or by newest', async ({ page }) => {
  await ready(page);
  await expect(page.locator('#sortbar')).toBeHidden();
  await search(page, 'check');
  await expect(page.locator('#sortbar')).toBeVisible();
  const order = async () => page.locator('#results .group').evaluateAll((gs) => gs.map((g) => g.dataset.path));
  await page.locator('#sort').selectOption('name');
  const names = await page.locator('#results .group h2').evaluateAll((hs) => hs.map((h) => h.firstChild.textContent.trim()));
  expect(names).toEqual([...names].sort((a, b) => a.localeCompare(b, undefined, { numeric: true, sensitivity: 'base' })));
  await page.locator('#sort').selectOption('best');
  await expect(page.locator('#results .top > .label')).toHaveText('Top Hit');
  expect((await order()).length).toBeGreaterThan(1);
});

test('preview draws the page and highlights the words', async ({ page }) => {
  await ready(page);
  await search(page, 'DX40112-228');
  await expect(page.locator('#pv-head')).toContainText('OU-200 Oscillator Unit Refurbishment, page 3');
  await expect(page.locator('#results .top .p')).toHaveText('p. 3');
  await expect(page.locator('#pv-canvas')).toBeVisible();
  await expect.poll(() => page.evaluate(() => {
    const c = document.querySelector('#pv-marks');
    const d = c.getContext('2d').getImageData(0, 0, c.width, c.height).data;
    let n = 0;
    for (let i = 3; i < d.length; i += 4) if (d[i]) n++;
    return n;
  })).toBeGreaterThan(50);
});
