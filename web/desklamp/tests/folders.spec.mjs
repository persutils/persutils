import { test, expect } from '@playwright/test';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { DOCS, makePdf } from './fixtures.mjs';
import { noIndexFile } from './fakes.mjs';
import { withLibrary, shared, PAGE, openSettings, search, topHit } from './helpers.mjs';

withLibrary();

/** A stand-in documents folder in memory. @param {{name: string, files: Record<string, string>}[]} folders base64 PDFs by name */
function fakeDocumentFolders(folders) {
  const make = ({ name, files }) => {
    const dir = {
      kind: 'directory', name,
      queryPermission: async () => 'granted', requestPermission: async () => 'granted', isSameEntry: async (o) => o === dir,
      getFileHandle: async (n) => {
        if (!(n in files)) throw new DOMException('missing', 'NotFoundError');
        return { kind: 'file', name: n, getFile: async () => new File([Uint8Array.from(atob(files[n]), (c) => c.charCodeAt(0))], n, { lastModified: 1000 }) };
      },
      values: async function* () {
        for (const [n, b] of Object.entries(files)) {
          const blob = new Blob([Uint8Array.from(atob(b), (c) => c.charCodeAt(0))]);
          yield { kind: 'file', name: n, getFile: async () => new File([blob], n, { lastModified: 1000 }) };
        }
      },
    };
    return dir;
  };
  const queue = folders.map(make);
  window.showDirectoryPicker = async () => queue.shift();
}

/** A stand-in folder tree in memory. @param {{root: any, picks: string[]}} a files are base64 PDFs; picks are the paths the picker returns in turn */
function fakeTree({ root, picks }) {
  const nodes = new Map();
  const build = (name, spec, parent) => {
    const node = {
      kind: 'directory', name, parent, kids: new Map(),
      queryPermission: async () => 'granted', requestPermission: async () => 'granted',
      isSameEntry: async (o) => o === node,
      resolve: async (o) => { const p = []; for (let n = o; n; n = n.parent) { if (n === node) return p.reverse(); p.unshift(n.name); } return null; },
      getDirectoryHandle: async (n) => { const k = node.kids.get(n); if (k?.kind !== 'directory') throw new DOMException('missing', 'NotFoundError'); return k; },
      getFileHandle: async (n) => { const k = node.kids.get(n); if (k?.kind !== 'file') throw new DOMException('missing', 'NotFoundError'); return k; },
      values: async function* () { yield* node.kids.values(); },
    };
    for (const [n, v] of Object.entries(spec)) {
      if (typeof v === 'string') {
        const blob = new Blob([Uint8Array.from(atob(v), (c) => c.charCodeAt(0))]);
        node.kids.set(n, { kind: 'file', name: n, getFile: async () => new File([blob], n, { lastModified: 1000 }) });
      } else node.kids.set(n, build(n, v, node));
    }
    return node;
  };
  const top = build('Cloud', root, null);
  const find = (path) => path.split('/').filter(Boolean).reduce((n, p) => n.kids.get(p), top);
  const queue = picks.map((p) => (p ? find(p) : top));
  window.showDirectoryPicker = async () => queue.shift();
}

test('several documents folders are searched together and can be removed', async ({ browser }) => {
  const b64 = (name) => readFileSync(join(shared.dir, 'Documents', name)).toString('base64');
  const readable = Object.keys(DOCS).filter((n) => !n.includes('/'));
  const extra = makePdf([['Lamp shade sequence', 'Turn in a star pattern']], 'Lamp Guide').toString('base64');
  const folders = [
    { name: 'Documents', files: Object.fromEntries(readable.map((n) => [n, b64(n)])) },
    { name: 'Extra', files: { 'Lamp Guide.pdf': extra } },
  ];
  const open = async (list) => {
    const page = await (await browser.newContext()).newPage();
    await page.addInitScript(noIndexFile);
    const errors = [];
    page.on('pageerror', (e) => errors.push(e.message));
    await page.addInitScript(fakeDocumentFolders, list);
    await page.goto(PAGE);
    return { page, errors };
  };
  const { page: a, errors } = await open(folders);
  await a.locator('#pick').click();
  await expect(a.locator('#count')).toContainText(`${readable.length} documents`, { timeout: 30000 });
  await openSettings(a);
  await a.locator('#add-folder').click();
  await expect(a.locator('#folders-list li')).toHaveCount(2);
  await a.keyboard.press('Escape');
  await expect(a.locator('#count')).toContainText(`${readable.length + 1} documents`, { timeout: 30000 });
  await expect(a.locator('#progress')).toBeEmpty();
  await search(a, 'lamp shade');
  expect(await topHit(a)).toBe('Extra:Lamp Guide.pdf p1');
  await search(a, '45-1120');
  expect(await topHit(a)).toBe('Oscillator Unit OU-200.pdf p2');
  // Removing a folder drops its documents.
  await openSettings(a);
  const rm = a.locator('#folders-list li').nth(1).getByRole('button', { name: /^Remove/ });
  await rm.click();
  await rm.click();
  await expect(a.locator('#folders-list li')).toHaveCount(1);
  await a.keyboard.press('Escape');
  await search(a, 'lamp shade');
  await expect(a.locator('#results .group[data-path^="Extra:"]')).toHaveCount(0);
  await search(a, '45-1120');
  expect(await topHit(a)).toBe('Oscillator Unit OU-200.pdf p2');
  expect(errors).toEqual([]);
});

test('a folder that contains an existing source merges it without reading its documents again, and subfolders can be left out', async ({ page }) => {
  const b64 = (name) => readFileSync(join(shared.dir, 'Documents', name)).toString('base64');
  const readable = Object.keys(DOCS).filter((n) => !n.includes('/'));
  const library = Object.fromEntries(readable.map((n) => [n, b64(n)]));
  const root = {
    Library: library,
    Reference: { 'Lamp Guide.pdf': makePdf([['Lamp shade sequence', 'Turn in a star pattern']], 'Lamp Guide').toString('base64') },
    Photos: { 'Toaster Notes.pdf': makePdf([['Toaster lever rebuild']], 'Toasters').toString('base64') },
  };
  const errors = [];
  page.on('pageerror', (e) => errors.push(e.message));
  await page.addInitScript(() => {
    window.progress = [];
    new MutationObserver(() => window.progress.push(document.querySelector('#progress')?.textContent)).observe(document, { subtree: true, childList: true, characterData: true });
  });
  await page.addInitScript(fakeTree, { root, picks: ['Library', '', 'Library'] });
  await page.goto(PAGE);
  await page.locator('#pick').click();
  await expect(page.locator('#count')).toContainText(`${readable.length} documents`, { timeout: 30000 });
  await expect(page.locator('#progress')).toBeEmpty();
  await openSettings(page);

  // Picking the folder around it merges at once: one source, only the new documents are read.
  await page.locator('#add-folder').click();
  await expect(page.locator('#sources-note')).toContainText('"Cloud" now includes');
  await expect(page.locator('#sources-note')).toContainText('Documents already read are kept');
  await expect(page.locator('#folders-list > li')).toHaveCount(1);
  await expect(page.locator('#folders-list > li')).toContainText('Merged from 1 folder');
  await expect(page.locator('#sources-plan')).toBeHidden();
  await expect.poll(() => page.evaluate(() => window.progress.some((t) => t?.startsWith('Reading documents: 2 of 2 (')))).toBe(true);
  await expect(page.locator('#progress')).toBeEmpty();
  await page.keyboard.press('Escape');
  await expect(page.locator('#count')).toContainText(`${readable.length + 2} documents`);
  await search(page, '45-1120');
  expect(await topHit(page)).toBe('Cloud:Library/Oscillator Unit OU-200.pdf p2');
  await search(page, 'lamp shade');
  expect(await topHit(page)).toBe('Cloud:Reference/Lamp Guide.pdf p1');

  // Leaving a subfolder out drops its documents from search; ticking it brings them back.
  await openSettings(page);
  await page.locator('.subs summary').click();
  const photos = page.getByRole('checkbox', { name: 'Include Photos' });
  await photos.uncheck();
  await page.keyboard.press('Escape');
  await page.locator('#q').fill('');
  await expect(page.locator('#count')).toContainText(`${readable.length + 1} documents`);
  await search(page, 'toaster');
  await expect(page.locator('#results .opt')).toHaveCount(0);
  await openSettings(page);
  await page.getByRole('checkbox', { name: 'Include Photos' }).check();
  await page.keyboard.press('Escape');
  await page.locator('#q').fill('');
  await expect(page.locator('#count')).toContainText(`${readable.length + 2} documents`);
  await search(page, 'toaster');
  expect(await topHit(page)).toBe('Cloud:Photos/Toaster Notes.pdf p1');

  // A folder inside a source is already included.
  await openSettings(page);
  await page.locator('#add-folder').click();
  await expect(page.locator('#sources-note')).toContainText('is already included in "Cloud"');
  await expect(page.locator('#folders-list > li')).toHaveCount(1);
  expect(errors).toEqual([]);
});

test('a very large first read waits for a go-ahead and reads nothing until then', async ({ page }) => {
  const pdf = makePdf([['Sample page']], 'Sample').toString('base64');
  const many = Object.fromEntries(Array.from({ length: 2001 }, (_, i) => [`Document ${i}.pdf`, pdf]));
  await page.addInitScript(fakeTree, { root: { Big: many }, picks: ['Big'] });
  await page.goto(PAGE);
  await page.locator('#pick').click();
  await expect(page.locator('#sources-plan')).toContainText('Read 2,001 documents?');
  await expect(page.locator('#sources-plan')).toContainText('downloaded');
  await page.getByRole('button', { name: 'Not now' }).click();
  await expect(page.locator('#sources-plan')).toBeHidden();
  await expect(page.locator('#folders-list > li')).toContainText('0 documents');
});
