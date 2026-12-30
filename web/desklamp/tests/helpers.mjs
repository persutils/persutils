import { test, expect } from '@playwright/test';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { DOCS, writeDocuments } from './fixtures.mjs';
import { fakeDiskFolder, fakeIndexFile, noIndexFile, readTree } from './fakes.mjs';

export const PAGE = pathToFileURL(join(import.meta.dirname, '..', 'dist', 'DeskLamp.html')).href;
export const READABLE = Object.keys(DOCS).length;
/** The documents folder on disk that a test file shares, and how many documents a test has added to it. */
export const shared = { dir: '', extra: 0 };
/** Makes the folder before the tests of a file and removes it after them. */
export function withLibrary() {
  test.beforeAll(() => { shared.dir = mkdtempSync(join(tmpdir(), 'documents-')); writeDocuments(join(shared.dir, 'Documents')); });
  test.afterAll(() => rmSync(shared.dir, { recursive: true, force: true }));
  // Without index file pickers the welcome screen closes once a documents folder is chosen; index file tests add their own.
  test.beforeEach(({ context }) => context.addInitScript(noIndexFile));
}

/** @param {string} text */
export function parseCsv(text) {
  const rows = [];
  for (const line of text.split(/\r?\n/).slice(1)) {
    if (!line.trim()) continue;
    const cells = [];
    let cell = '', quoted = false;
    for (let i = 0; i < line.length; i++) {
      const c = line[i];
      if (quoted) {
        if (c === '"' && line[i + 1] === '"') { cell += '"'; i++; } else if (c === '"') quoted = false; else cell += c;
      } else if (c === '"') quoted = true;
      else if (c === ',') { cells.push(cell); cell = ''; } else cell += c;
    }
    cells.push(cell);
    rows.push({ search: cells[0], document: cells[1], page: cells[2] ? Number(cells[2]) : 0 }); // blank page: any page
  }
  return rows;
}

/**
 * Opens the page and chooses the documents folder with a stand-in picker.
 * @param {import('@playwright/test').Page} page @param {string} [folder]
 */
export async function ready(page, folder = join(shared.dir, 'Documents')) {
  const errors = [];
  page.on('pageerror', (e) => errors.push(e.message));
  await page.addInitScript(fakeDiskFolder, readTree(folder));
  await page.addInitScript(() => {
    window.copied = [];
    navigator.clipboard.writeText = async (t) => { window.copied.push(t); };
    // Record what gets opened: the test browser has no PDF viewer, so the new tab itself may stay blank.
    window.opened = [];
    const open = window.open.bind(window);
    window.open = (url, ...rest) => { window.opened.push(String(url)); return open(url, ...rest); };
    window.progress = [];
    new MutationObserver(() => window.progress.push(document.querySelector('#progress')?.textContent)).observe(document, { subtree: true, childList: true, characterData: true });
  });
  await page.goto(PAGE);
  await expect(page.locator('#setup')).toBeVisible();
  if (await page.locator('#setup').isVisible()) await page.locator('#pick').click();
  await expect(page.locator('#setup')).toBeHidden();
  await expect(page.locator('#count')).toContainText(`${READABLE + shared.extra} documents`, { timeout: 30000 });
  await expect(page.locator('#progress')).toBeEmpty();
  return errors;
}

/** Replaces what the stand-in documents folder holds, as if files changed on disk. @param {import('@playwright/test').Page} page @param {string} folder */
export const changeOnDisk = (page, folder) => page.evaluate((t) => window.setTree(t), readTree(folder));

/** Opens the Details panel. @param {import('@playwright/test').Page} page */
export async function openSettings(page) {
  await page.locator('#settings-open').click();
  await expect(page.locator('#settings')).toBeVisible();
}

/** Closes the Details panel. @param {import('@playwright/test').Page} page */
export async function closeSettings(page) {
  await page.locator('#settings-open').click();
  await expect(page.locator('#settings')).toBeHidden();
}

/** @param {import('@playwright/test').Page} page @param {string} q */
export async function search(page, q) {
  await page.locator('#q').fill(q);
  await expect(page.locator('#results')).toHaveAttribute('data-q', q);
}

export const topHit = (page) => page.evaluate(() => {
  const g = document.querySelector('#results .top');
  return g ? `${g.dataset.path} p${g.querySelector('.p')?.textContent?.match(/p\. (\d+)/)?.[1]}` : 'no results';
});

/** Opens a new PC's page with the index file stand-in. @param {import('@playwright/test').Browser} browser @param {any} seed */
export async function newPc(browser, seed) {
  const page = await (await browser.newContext()).newPage();
  const errors = [];
  page.on('pageerror', (e) => errors.push(e.message));
  await page.addInitScript(fakeIndexFile, seed);
  await page.addInitScript(fakeDiskFolder, readTree(join(shared.dir, 'Documents')));
  await page.addInitScript(() => {
    window.progress = [];
    new MutationObserver(() => window.progress.push(document.querySelector('#progress')?.textContent)).observe(document, { subtree: true, childList: true, characterData: true });
  });
  await page.goto(PAGE);
  return { page, errors };
}
