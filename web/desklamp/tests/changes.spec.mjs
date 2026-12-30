import { test, expect } from '@playwright/test';
import { readFileSync, rmSync, utimesSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { DOCS, makePdf, writeDocuments } from './fixtures.mjs';
import { noIndexFile } from './fakes.mjs';
import { withLibrary, shared, PAGE, READABLE, changeOnDisk, openSettings, ready, search, topHit } from './helpers.mjs';

withLibrary();

test('remembers the index after reopening, and re-reads only changed documents', async ({ page }) => {
  const folder = join(shared.dir, 'Changing');
  writeDocuments(folder);
  await ready(page, folder);
  await page.reload();
  await expect(page.locator('#count')).toContainText(`${READABLE} documents`);
  await search(page, 'oscillator unit');
  expect(await topHit(page)).toBe('Oscillator Unit OU-200.pdf p1');

  // Change one document, remove another, add a new one, then check the folder again.
  writeFileSync(join(folder, 'Hinge Assembly.pdf'), makePdf([['Cabinet Hinge Assembly'], ['Revised spring P/N 88-4400']], 'Cabinet Hinge Assembly'));
  utimesSync(join(folder, 'Hinge Assembly.pdf'), new Date(), new Date(Date.now() + 5000));
  rmSync(join(folder, 'Shelf Bracket.pdf'));
  writeFileSync(join(folder, 'New Document.pdf'), makePdf([['Toaster lever rebuild']], 'Toasters'));
  // The stand-in folder is not remembered across a reload, so it is chosen again.
  await changeOnDisk(page, folder);
  await openSettings(page);
  await page.locator('#folders-list').getByRole('button', { name: /^Choose folder/ }).click();
  await page.keyboard.press('Escape');
  await page.locator('#q').fill('');
  await expect.poll(() => page.evaluate(() => window.progress.some((t) => t?.startsWith('Reading documents: 2 of 2 (')))).toBe(true);
  await expect(page.locator('#progress')).toBeEmpty();
  await expect(page.locator('#count')).toContainText(`${READABLE} documents, `);
  await search(page, '88-4400');
  expect(await topHit(page)).toBe('Hinge Assembly.pdf p2');
  await search(page, '77-3300');
  await expect(page.locator('#results .opt')).toHaveCount(0);
  await search(page, 'toaster');
  expect(await topHit(page)).toBe('New Document.pdf p1');
  await search(page, 'shelf');
  await expect(page.locator('.group[data-path="Shelf Bracket.pdf"]')).toHaveCount(0);
});

test('a documents folder is checked again by itself when the browser reports a change, and not for other files', async ({ page }) => {
  const folder = join(shared.dir, 'Watched');
  writeDocuments(folder);
  await page.addInitScript(() => {
    window.watchCallbacks = [];
    window.FileSystemObserver = class { constructor(cb) { window.watchCallbacks.push(cb); } async observe() {} disconnect() {} };
  });
  const errors = await ready(page, folder);
  expect(await page.evaluate(() => window.watchCallbacks.length)).toBe(1);
  const report = (type, name) => page.evaluate(([t, n]) => window.watchCallbacks.forEach((cb) => cb([{ type: t, relativePathComponents: [n], changedHandle: { kind: 'file', name: n } }])), [type, name]);
  writeFileSync(join(folder, 'New Document.pdf'), makePdf([['Toaster lever rebuild']], 'Toasters'));
  await changeOnDisk(page, folder);
  await report('appeared', 'notes.txt'); // not a document: nothing is checked
  await page.waitForTimeout(4500);
  await expect(page.locator('#count')).toContainText(`${READABLE} documents`);
  await report('appeared', 'New Document.pdf');
  await expect(page.locator('#count')).toContainText(`${READABLE + 1} documents`, { timeout: 30000 });
  await search(page, 'toaster');
  expect(await topHit(page)).toContain('New Document.pdf');
  expect(errors).toEqual([]);
});

test('Reindex reads only new or changed documents per folder, and Rebuild reads everything again', async ({ browser }) => {
  const b64 = (name) => readFileSync(join(shared.dir, 'Documents', name)).toString('base64');
  const readable = Object.keys(DOCS).filter((n) => !n.includes('/'));
  const lamp = makePdf([['Lamp shade sequence', 'Turn in a star pattern']], 'Lamp Guide').toString('base64');
  const label = makePdf([['Label replacement kit', 'Use the orange marker']], 'Label Guide').toString('base64');
  const page = await (await browser.newContext()).newPage();
  await page.addInitScript(noIndexFile);
  const errors = [];
  page.on('pageerror', (e) => errors.push(e.message));
  await page.addInitScript((initial) => {
    // A folder whose files can be changed by the test: window.docs maps name to {b64, t}.
    window.docs = Object.fromEntries(Object.entries(initial).map(([n, b]) => [n, { b64: b, t: 1000 }]));
    const bytes = (b) => Uint8Array.from(atob(b), (c) => c.charCodeAt(0));
    const dir = {
      kind: 'directory', name: 'Documents',
      queryPermission: async () => 'granted', requestPermission: async () => 'granted', isSameEntry: async (o) => o === dir,
      getFileHandle: async (n) => {
        if (!window.docs[n]) throw new DOMException('missing', 'NotFoundError');
        return { kind: 'file', name: n, getFile: async () => new File([bytes(window.docs[n].b64)], n, { lastModified: window.docs[n].t }) };
      },
      values: async function* () {
        for (const [n, d] of Object.entries(window.docs)) yield { kind: 'file', name: n, getFile: async () => new File([bytes(d.b64)], n, { lastModified: d.t }) };
      },
    };
    window.showDirectoryPicker = async () => dir;
    window.progress = [];
    new MutationObserver(() => window.progress.push(document.querySelector('#progress')?.textContent)).observe(document, { subtree: true, childList: true, characterData: true });
  }, { ...Object.fromEntries(readable.map((n) => [n, b64(n)])), 'Lamp Guide.pdf': lamp });
  await page.goto(PAGE);
  await page.locator('#pick').click();
  await expect(page.locator('#count')).toContainText(`${readable.length + 1} documents`, { timeout: 30000 });
  await expect(page.locator('#progress')).toBeEmpty();

  // Nothing changed: nothing is read.
  await openSettings(page);
  await page.evaluate(() => { window.progress = []; });
  await page.locator('#reindex').click();
  await expect(page.locator('#reading-note')).toContainText('no changes');
  expect(await page.evaluate(() => window.progress.filter((t) => t?.startsWith('Reading')))).toEqual([]);

  // One document changed, one removed, one added: only those are read.
  await page.evaluate(([s]) => {
    window.docs['Lamp Guide.pdf'].t = 5000;
    delete window.docs['Shelf Bracket.pdf'];
    window.docs['Label Guide.pdf'] = { b64: s, t: 1000 };
  }, [label]);
  await page.locator('#folders-list li').getByRole('button', { name: /^Check for changes/ }).click();
  await expect(page.locator('#reading-note')).toContainText('1 new, 1 changed, 1 removed');
  expect(await page.evaluate(() => window.progress.some((t) => t?.startsWith('Reading documents: 2 of 2 (')))).toBe(true);
  await page.keyboard.press('Escape');
  await search(page, 'orange marker');
  expect(await topHit(page)).toBe('Label Guide.pdf p1');
  await expect(page.locator('.group[data-path="Shelf Bracket.pdf"]')).toHaveCount(0);

  // Rebuild asks first, then reads every document again.
  await openSettings(page);
  await page.evaluate(() => { window.progress = []; });
  await page.locator('#rebuild').click();
  await expect(page.locator('#rebuild')).toHaveText('Read every document again?');
  await page.locator('#rebuild').click();
  await expect.poll(() => page.evaluate(() => window.progress.some((t) => /^Reading documents: \d+ of (\d+) \(/.test(t ?? '') && Number(t.split(' of ')[1].split(' ')[0]) === Object.keys(window.docs).length))).toBe(true);
  await expect(page.locator('#progress')).toBeEmpty();
  expect(errors).toEqual([]);
});

test('a saved folder that is already allowed previews at once, before the folder listing finishes', async ({ page }) => {
  // A secure origin (served from memory) lets the page keep a real folder handle between visits.
  const html = readFileSync(PAGE.replace('file://', ''));
  const origin = 'http://localhost:4173';
  await page.route(`${origin}/**`, (r) => (new URL(r.request().url()).pathname === '/'
    ? r.fulfill({ contentType: 'text/html', body: html })
    : r.fulfill({ status: 404, body: '' })));
  await page.addInitScript(() => {
    // The first visit picks a folder in browser storage; later visits list it slowly.
    window.showDirectoryPicker = async () => (await navigator.storage.getDirectory()).getDirectoryHandle('documents');
    if (localStorage.getItem('slow')) {
      const values = FileSystemDirectoryHandle.prototype.values;
      FileSystemDirectoryHandle.prototype.values = async function* () {
        await new Promise((r) => setTimeout(r, 6000));
        yield* values.call(this);
      };
    }
  });
  await page.goto(origin);
  await page.evaluate(async (files) => {
    const root = await navigator.storage.getDirectory();
    const d = await root.getDirectoryHandle('documents', { create: true });
    for (const [name, b64] of Object.entries(files)) {
      const w = await (await d.getFileHandle(name, { create: true })).createWritable();
      await w.write(Uint8Array.from(atob(b64), (c) => c.charCodeAt(0)));
      await w.close();
    }
  }, Object.fromEntries(Object.keys(DOCS).filter((n) => !n.includes('/')).map((n) => [n, readFileSync(join(shared.dir, 'Documents', n)).toString('base64')])));
  await page.locator('#pick').click();
  await expect(page.locator('#count')).toContainText('documents', { timeout: 30000 });
  await expect(page.locator('#progress')).toBeEmpty({ timeout: 30000 });
  // Wait until the index and the folder are saved, so the next visit starts from them.
  await expect.poll(() => page.evaluate(() => new Promise((res) => {
    const r = indexedDB.open('desklamp');
    r.onsuccess = () => {
      const k = r.result.transaction('kv').objectStore('kv').getAllKeys();
      k.onsuccess = () => { r.result.close(); res(k.result.includes('folders') && k.result.some((x) => String(x).startsWith('index:'))); };
    };
  }))).toBe(true);
  await page.evaluate(() => localStorage.setItem('slow', '1'));

  await page.reload();
  await search(page, 'DX40112-228');
  await expect(page.locator('#pv-head')).not.toContainText('Reconnect the folder', { timeout: 4000 });
  await expect(page.locator('#pv-canvas')).toBeVisible({ timeout: 4000 });
  await expect(page.locator('#pv-head')).not.toContainText('Reconnect the folder');
});
