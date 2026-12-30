import { test, expect } from '@playwright/test';
import { withLibrary, READABLE, ready, search, topHit } from './helpers.mjs';

withLibrary();

test('running headers and footers are not indexed, but real content is', async ({ page }) => {
  await ready(page);
  for (const q of ['uncontrolled when printed', 'property of example corporation']) {
    await search(page, q);
    expect(await topHit(page), q).not.toContain('Cooler Servicing');
  }
  await search(page, 'lid clips');
  expect(await topHit(page)).toBe('Cooler Servicing.pdf p3');
});

test('snippets show the heading above the match and keep line breaks, without footer text', async ({ page }) => {
  await ready(page);
  await search(page, 'widget cover screws');
  const hit = page.locator('#results .top .opt');
  await expect(hit.locator('.sh')).toHaveText('11.1 Widget Replacement');
  await expect(hit.locator('.sb')).toContainText('Remove the widget cover screws.');
  const text = await hit.locator('.sn').innerText();
  expect(text).not.toMatch(/strictly prohibited|authorisation/i);
  expect(await hit.locator('.sb').innerText()).toContain('\n');
});

test('symbol-font characters are mapped, and unmappable or invisible ones and the lines they leave empty are dropped', async ({ page }) => {
  await ready(page);
  const out = await page.evaluate(() => cleanText('\uF0B7 First item\n\uF0A8 Checked\n\uE000\uE001\uE002\uE003\nKeep\u00AD\u200Bme\u0001\n\n\uFFFD'));
  expect(out).toBe('\u2022 First item\n\u2610 Checked\nKeepme\n');
  expect(await page.evaluate(() => cleanText('plain\ntext'))).toBe('plain\ntext');
});

test('snippets skip safety boxes and show the matching body line', async ({ page }) => {
  await ready(page);
  await search(page, 'power supply');
  const hit = page.locator('#results .top .opt');
  await expect(hit.locator('.sb')).toContainText('Isolate the power supply.');
  expect(await hit.locator('.sb').innerText()).not.toMatch(/DANGER|approved procedure/);
});

test('shows the name from the first page, and corrections are kept and searchable', async ({ page }) => {
  await ready(page);
  await search(page, 'cylinder servicing');
  expect(await topHit(page)).toBe('DOC-11-GD-0008.pdf p1');
  await expect(page.locator('#results .top h2')).toHaveText('Storage Cylinder Servicing');
  await search(page, 'clean water');
  await expect(page.locator('#results .top .p')).toHaveText('p. 2');
  await expect(page.locator('#results .top .s')).toHaveText('≈ 2 Prefill');
  await expect(page.locator('#results .top .loc')).toHaveText('DOC-11-GD-0008');
  await page.keyboard.press('F2');
  await page.locator('#edit-title').fill('Cylinder prefill card');
  await page.locator('#edit-rev').fill('C');
  await page.locator('#edit-typename').fill('Document');
  await page.locator('#edit button[value="save"]').click();
  await expect(page.locator('#results .top h2')).toHaveText('Cylinder prefill card');
  await expect(page.locator('#results .top .rev')).toHaveText('Rev C');
  await search(page, 'prefill card');
  expect(await topHit(page)).toMatch(/^DOC-11-GD-0008\.pdf p/);
  await page.reload();
  await expect(page.locator('#count')).toContainText(`${READABLE} documents`);
  await search(page, 'clean water');
  await expect(page.locator('#results .top h2')).toHaveText('Cylinder prefill card');
  await expect(page.locator('#results .top .rev')).toHaveText('Rev C');
});

test('field filters narrow results and show as chips that remove them', async ({ page }) => {
  await ready(page);
  await search(page, 'widget');
  const all = await page.locator('#results .group').count();
  expect(all).toBeGreaterThan(1);
  await search(page, 'widget doc:DOC-25-GD-0101');
  await expect(page.locator('#filters .chip')).toHaveCount(1);
  await expect(page.locator('#results .top')).toHaveAttribute('data-path', 'DOC-25-GD-0101.pdf');
  expect(await page.locator('#results .group').evaluateAll((g) => g.map((x) => x.dataset.path))).toEqual(expect.arrayContaining(['DOC-25-GD-0101.pdf']));
  expect(new Set(await page.locator('#results .group').evaluateAll((g) => g.map((x) => x.dataset.path))).size).toBe(1);
  await search(page, 'widget doc:DOC-25-GD-0101 rev:B type:GD page:3');
  await expect(page.locator('#filters .chip')).toHaveCount(4);
  await expect(page.locator('#results .top .p')).toHaveText('p. 3');
  await search(page, 'widget doc:DOC-25-GD-0101 rev:Z');
  await expect(page.locator('#results .opt')).toHaveCount(0);
  await search(page, `widget modified:>${new Date().getFullYear() - 1}`);
  await expect(page.locator('#results .group').first()).toBeVisible();
  await search(page, 'widget modified:<2000');
  await expect(page.locator('#results .opt')).toHaveCount(0);
  await search(page, 'widget doc:DOC-25-GD-0101');
  await page.locator('#filters .chip').click();
  await expect(page.locator('#q')).toHaveValue('widget');
  await expect(page.locator('#filters .chip')).toHaveCount(0);
  await expect.poll(() => page.locator('#results .group').count()).toBe(all);
});

test('filters can be added from a list, their values are suggested, and filters alone list documents', async ({ page }) => {
  await ready(page);
  await page.locator('#addfilter').click();
  await expect(page.locator('#filter-pop')).toBeVisible();
  await page.locator('#filter-pop button', { hasText: 'rev:' }).click();
  await expect(page.locator('#q')).toHaveValue('rev:');
  await page.locator('#filter-pop button', { hasText: /^B/ }).first().click();
  await expect(page.locator('#q')).toHaveValue('rev:B ');
  await expect(page.locator('#filter-pop')).toBeHidden();
  await expect(page.locator('#filters .chip')).toHaveCount(1);
  await expect(page.locator('#results .top')).toHaveAttribute('data-path', 'DOC-25-GD-0101.pdf');
  await page.locator('#q').fill('type:');
  await expect(page.locator('#filter-pop')).toBeVisible();
  await page.keyboard.press('Escape');
  await expect(page.locator('#filter-pop')).toBeHidden();
  await search(page, 'doc:DOC-25-GD-0101 page:2-3');
  expect(await page.locator('#results .opt:not(.more) .p').allInnerTexts()).toEqual(expect.arrayContaining(['p. 2', 'p. 3']));
  await page.locator('#q').fill('rev:Z');
  await expect(page.locator('#results .opt')).toHaveCount(0);
});

test('narrows results to one document type', async ({ page }) => {
  await ready(page);
  await search(page, 'check');
  await expect(page.locator('#types button').first()).toHaveText(/^All \d+$/);
  await expect(page.locator('#types button[data-type="FO"]')).toHaveText('FO 1');
  await page.locator('#types button[data-type="FO"]').click();
  await expect(page.locator('#results .group')).toHaveCount(1);
  await expect(page.locator('#results .top')).toHaveAttribute('data-path', 'DOC-07-FO-0004.pdf');
  await expect(page.locator('#results .top h2')).toHaveText('Daily Cleaning Check Form');
  await expect(page.locator('#results .top .rev')).toHaveText('Rev A');
});

test('shows section, revision and printed page, and finds pages by section', async ({ page }) => {
  await ready(page);
  await search(page, 'compact system removal');
  await expect(page.locator('#results .top h2')).toHaveText('Component Service Guide Complete Widget Assembly');
  await expect(page.locator('#results .top .p')).toHaveText('p. 3');
  await search(page, 'widget installation');
  expect(await topHit(page)).toBe('DOC-25-GD-0101.pdf p4');
});

test('detects headings, revision, titles and printed pages from varied layouts', async ({ page }) => {
  await ready(page);
  await search(page, 'quartz alignment');
  await expect(page.locator('#results .top h2')).toHaveText('Quartz Calibrator Guide');
  await expect(page.locator('#results .top .rev')).toHaveText('Rev D');
  await expect(page.locator('#results .top .s')).toContainText('Chapter 2 Quartz alignment');
  // A "Contents" heading is not a title, so the PDF's own title is used.
  await search(page, 'introduction reference handbook');
  await expect(page.locator('#results .top h2')).toContainText('Quartz Reference Handbook');
  // A file path in the PDF's title is ignored in favour of the file name.
  await search(page, 'appendix data tables');
  await expect(page.locator('#results .top h2')).toContainText('Path Title');
  await expect(page.locator('#results .top h2')).not.toContainText('Docs');
  // Page numbers printed alone count when they keep a steady offset from the PDF page.
  await search(page, 'gauge bravo procedure');
  await expect(page.locator('#results .top .p')).toContainText('p. 2 (4)');
  // A revision field on the cover line is not part of the title.
  await search(page, 'drawer runner realignment');
  await expect(page.locator('#results .top h2')).toContainText('Drawer Refit');
  await expect(page.locator('#results .top h2')).not.toContainText('Revision');
  // Bare numbers and bracketed labels are not headings; a number alone on its line joins the next line.
  await search(page, 'fan housing');
  await expect(page.locator('#results .top .s')).toContainText('Housing Inspection');
  await expect(page.locator('#results .top .s')).not.toContainText('NOTE');
  await search(page, 'frame clamps');
  await expect(page.locator('#results .top .s')).toContainText('3 Panel Removal');
  // "n/N" footers are used when they keep a steady offset, even if N is not the document's length.
  await search(page, 'sensor mount calibration three');
  await expect(page.locator('#results .top .p')).toContainText('p. 3 (5)');
});
