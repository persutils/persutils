// Opened from a file, with documents and the index file in a synced folder: files can be offline or locked, the browser
// asks for access each time, and the page is easily opened twice.
import { test, expect } from '@playwright/test';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';
import { makePdf, writeDocuments } from './fixtures.mjs';
import { fakeDiskFolder, fakeIndexFile, readTree } from './fakes.mjs';
import { JBIG2, JPEG2000 } from './scans.mjs';

const PAGE = pathToFileURL(join(import.meta.dirname, '..', 'dist', 'DeskLamp.html')).href;
const FILE = 'Oscillator Unit OU-200.pdf', WORDS = 'oscillator unit';
let dir = '', tree;
test.beforeAll(() => { dir = mkdtempSync(join(tmpdir(), 'local-')); writeDocuments(join(dir, 'Documents')); });
test.beforeEach(() => { tree = readTree(join(dir, 'Documents')); });
test.afterAll(() => rmSync(dir, { recursive: true, force: true }));

const pdf = (words, name) => ({ b64: Buffer.from(makePdf([[words]], name)).toString('base64'), t: 1.7e12 });
async function open(context, seed = null, folder = tree) {
  const page = await context.newPage();
  await page.addInitScript(fakeIndexFile, seed);
  await page.addInitScript(fakeDiskFolder, folder);
  await page.goto(PAGE);
  return page;
}
const settled = async (page, n) => {
  await expect(page.locator('#count')).toContainText(n ? `${n} documents` : /[1-9]\d* documents/, { timeout: 30000 });
  await expect(page.locator('#progress')).toBeEmpty();
};
/** A PC that has read the documents and keeps its index file. */
async function pc(context) {
  const page = await open(context);
  await page.locator('#pick').click();
  await settled(page);
  await page.locator('#setup-save').click();
  await expect(page.locator('#file-status')).toContainText('Index synced');
  return page;
}
async function top(page, words) {
  await page.locator('#q').fill('');
  await page.locator('#q').fill(words);
  await expect(page.locator('#results')).toHaveAttribute('data-q', words);
  return page.locator('#results .top');
}
async function check(page, folder) {
  await page.evaluate((t) => window.setTree(t), folder);
  if (await page.locator('#settings').isHidden()) await page.locator('#settings-open').click();
  const before = await page.locator('#log').textContent();
  await page.getByRole('button', { name: /^Check for changes/ }).first().click();
  await expect(page.locator('#log')).not.toHaveText(before ?? '');
  await expect(page.locator('#reading-note')).toContainText('Last checked');
  await page.waitForTimeout(600);
}
async function correct(page, words, name) {
  await expect(await top(page, words)).toBeVisible();
  await page.locator('#q').press('F2');
  await page.locator('#edit-title').fill(name);
  await page.locator('#edit button[value="save"]').click();
  await expect(page.locator('#results .top h2')).toHaveText(name);
}
/** Makes the index file ask before it is written, as Edge does each time a local page is opened. */
const askToWrite = (page) => page.evaluate(() => {
  const pick = window.showOpenFilePicker;
  window.showOpenFilePicker = async (o) => {
    const [f] = await pick(o);
    let allowed = false;
    f.queryPermission = async ({ mode }) => (mode === 'read' || allowed ? 'granted' : 'prompt');
    f.requestPermission = async () => { allowed = true; return 'granted'; };
    return [f];
  };
});

test('a changed document that cannot be read keeps its text, and is read once it can be', async ({ context }) => {
  const page = await pc(context);
  tree.files[FILE] = { ...pdf('Replacement yodel text', 'New'), fail: 'read' };
  await check(page, tree);
  await expect(page.locator('#reading-note')).toContainText('1 document could not be opened and will be tried again');
  await expect(await top(page, WORDS)).toHaveAttribute('data-path', FILE);
  delete tree.files[FILE].fail;
  await check(page, tree);
  await expect(await top(page, 'yodel')).toHaveAttribute('data-path', FILE);
  await expect(page.locator('#reading-note')).not.toContainText('could not be opened');
});

for (const [name, why, damage] of [
  ['is cut short', 'could not be read', (s) => s.slice(0, 200)],
  ['fails partway through its pages', 'could not be read', (s) => s.replace(' 7 0 R]', ' 99 0 R]')],
  ['needs a password', 'password protected', (s) => s.replace('trailer\n<<', `trailer\n<< /ID [<00> <00>] /Encrypt << /Filter /Standard /V 1 /R 2 /P -4 /O <${'11'.repeat(32)}> /U <${'22'.repeat(32)}> >>`)],
]) {
  test(`a changed document that ${name} keeps its text, and is read once it can be`, async ({ context }) => {
    const page = await pc(context);
    const replacement = makePdf([['Replacement yodel text'], ['Second page about a yodel']], 'New').toString('latin1');
    const broken = damage(replacement);
    expect(broken).not.toBe(replacement);
    const saved = await page.evaluate(() => window.indexData);
    tree.files[FILE] = { b64: Buffer.from(broken, 'latin1').toString('base64'), t: 1.7e12 };
    for (let i = 0; i < 2; i++) {
      await check(page, tree);
      await expect(page.locator('#problems-list')).toContainText(`${FILE}: ${why}; its earlier text is kept`);
      await expect(await top(page, WORDS)).toHaveAttribute('data-path', FILE);
    }
    expect(await page.evaluate(() => window.indexData)).toEqual(saved);
    tree.files[FILE] = { ...tree.files[FILE], b64: Buffer.from(replacement, 'latin1').toString('base64') };
    await check(page, tree);
    await expect(await top(page, 'yodel')).toHaveAttribute('data-path', FILE);
    await expect(page.locator('#problems-list')).not.toContainText(FILE);
  });
}

test('a locked file or subfolder does not stop the check, and keeps its documents', async ({ context }) => {
  const page = await pc(context);
  tree.files[FILE].fail = 'open';
  tree.dirs.sub.fail = true;
  tree.files['New.pdf'] = pdf('Zanzibar bracket kit', 'New');
  await check(page, tree);
  await expect(await top(page, 'zanzibar')).toHaveAttribute('data-path', 'New.pdf');
  await expect(await top(page, WORDS)).toHaveAttribute('data-path', FILE);
  await expect(page.locator('#reading-note')).toContainText('Last checked');
  await expect(page.locator('#reading-note')).toContainText('1 new');
  await expect(page.locator('#reading-note')).toContainText('Could not look inside "sub"');
  await expect(page.locator('#problems-list')).toContainText(`${FILE}: could not be opened just now`);
});

async function rebuild(page) {
  if (await page.locator('#settings').isHidden()) await page.locator('#settings-open').click();
  await page.locator('#rebuild').click();
  await page.locator('#rebuild').click();
}

test('Rebuild keeps documents that cannot be read, also for other PCs, and drops deleted ones', async ({ browser }) => {
  const page = await pc(await browser.newContext());
  const saved = await page.evaluate(() => window.indexData.t);
  tree.files[FILE].fail = 'read';
  tree.dirs.sub.fail = true;
  delete tree.files['Shelf Bracket.pdf'];
  await page.evaluate((t) => window.setTree(t), tree);
  await rebuild(page);
  await expect.poll(() => page.evaluate(() => window.indexData.t)).toBeGreaterThan(saved);
  const other = await open(await browser.newContext(), await page.evaluate(() => window.indexData));
  await other.locator('#setup-open').click();
  await expect(other.locator('#setup-file-text')).toContainText('documents loaded');
  await other.locator('#pick').click();
  for (const p of [page, other]) {
    await expect(await top(p, WORDS)).toHaveAttribute('data-path', FILE);
    await expect(await top(p, 'cable layout')).toHaveAttribute('data-path', 'sub/Cable Layout.pdf');
    await top(p, 'shelf bracket');
    await expect(p.locator('.group[data-path="Shelf Bracket.pdf"]')).toHaveCount(0);
  }
  delete tree.files[FILE].fail;
  await check(page, tree);
  await expect(page.locator('#reading-note')).toContainText('1 changed');
  await check(page, tree);
  await expect(page.locator('#reading-note')).not.toContainText('changed');
});

test('Rebuild without access to the documents folder keeps the index', async ({ context }) => {
  const page = await pc(context);
  await page.reload();
  await settled(page);
  await rebuild(page);
  await expect(page.locator('#reading-note')).toContainText('Allow access to a documents folder first');
  await expect(await top(page, WORDS)).toHaveAttribute('data-path', FILE);
});

test('an index file that could not be opened is never saved over', async ({ browser }) => {
  const a = await pc(await browser.newContext());
  await correct(a, WORDS, 'Shared name');
  await a.waitForTimeout(500);
  const shared = await a.evaluate(() => window.indexData);
  const b = await open(await browser.newContext(), shared);
  await b.evaluate(() => {
    const pick = window.showOpenFilePicker;
    let first = true;
    window.showOpenFilePicker = async (o) => {
      const [f] = await pick(o), get = f.getFile;
      f.getFile = async () => { if (first) { first = false; throw new DOMException('offline', 'NotReadableError'); } return get(); };
      return [f];
    };
  });
  await b.locator('#setup-open').click();
  await expect(b.locator('#setup-status')).toContainText('could not be opened');
  await b.locator('#pick').click();
  await settled(b);
  await b.waitForTimeout(800);
  expect(await b.evaluate(() => window.indexData)).toEqual(shared);
  await b.locator('#setup-open').click();
  await expect(b.locator('#setup')).toBeHidden();
  await expect((await top(b, WORDS)).locator('h2')).toHaveText('Shared name');
});

test('an index another PC put in place after a failed first save is never saved over', async ({ browser }) => {
  const a = await pc(await browser.newContext());
  await correct(a, WORDS, 'Shared name');
  await a.waitForTimeout(500);
  const shared = await a.evaluate(() => window.indexData);
  const unreadable = { ...shared, b64: shared.b64.slice(0, 400) };
  const b = await open(await browser.newContext());
  await b.evaluate(() => {
    const pick = window.showSaveFilePicker;
    window.showSaveFilePicker = async (o) => {
      const f = await pick(o), write = f.createWritable;
      f.createWritable = async () => { f.createWritable = write; throw new DOMException('locked', 'NoModificationAllowedError'); };
      return f;
    };
  });
  await b.locator('#pick').click();
  await settled(b);
  await b.locator('#setup-save').click();
  await expect(b.locator('#file-status')).toHaveAttribute('title', /could not be saved/);
  await b.evaluate((d) => window.setIndexFile(d), unreadable);
  await correct(b, 'cooler', 'Penguin cooler');
  await b.waitForTimeout(800);
  expect(await b.evaluate(() => window.indexData)).toEqual(unreadable);
  await expect(b.locator('#file-status')).toHaveAttribute('title', /could not be loaded/);
  await b.evaluate((d) => window.setIndexFile(d), shared);
  await correct(b, 'cooler', 'Walrus cooler');
  await expect((await top(b, WORDS)).locator('h2')).toHaveText('Shared name');
  await expect((await top(b, 'walrus')).locator('h2')).toHaveText('Walrus cooler');
  await expect(b.locator('#file-status')).toContainText('Index synced');
});

test('corrections made on two PCs before either is saved are both kept', async ({ browser }) => {
  const a = await pc(await browser.newContext());
  const b = await open(await browser.newContext(), await a.evaluate(() => window.indexData));
  await askToWrite(b);
  await b.locator('#setup-open').click();
  await expect(b.locator('#setup-file-text')).toContainText('documents loaded');
  await b.locator('#pick').click();
  await settled(b);
  await correct(b, WORDS, 'Walrus bench');
  await correct(a, 'cooler', 'Penguin cooler');
  await a.waitForTimeout(500);
  await b.evaluate((d) => window.setIndexFile(d), await a.evaluate(() => window.indexData));
  await b.locator('#file-allow').click();
  await expect(async () => expect(await (await top(b, 'walrus')).locator('h2').textContent({ timeout: 500 })).toBe('Walrus bench')).toPass({ timeout: 10000 });
  await expect((await top(b, 'penguin')).locator('h2')).toHaveText('Penguin cooler');
  // Both reach the file.
  await b.waitForTimeout(800);
  const c = await open(await browser.newContext(), await b.evaluate(() => window.indexData));
  await c.locator('#setup-open').click();
  await expect(c.locator('#setup-file-text')).toContainText('documents loaded');
  await c.locator('#pick').click();
  await expect((await top(c, 'walrus')).locator('h2')).toHaveText('Walrus bench');
  await expect((await top(c, 'penguin')).locator('h2')).toHaveText('Penguin cooler');
});

test('only the newest window works, and an older one can take over again', async ({ context }) => {
  const a = await pc(context);
  const b = await open(context);
  await settled(b);
  await expect(a.locator('#elsewhere')).toBeVisible();
  await a.keyboard.press('Escape');
  await a.keyboard.press('Escape');
  await expect(a.locator('#elsewhere')).toBeVisible();
  await expect(b.locator('#elsewhere')).toBeHidden();
  await expect(await top(b, WORDS)).toHaveAttribute('data-path', FILE);
  await a.locator('#use-here').click();
  await expect(b.locator('#elsewhere')).toBeVisible();
  await expect(await top(a, WORDS)).toHaveAttribute('data-path', FILE);
});

test('documents read just before the window closes can still be found', async ({ context }) => {
  const a = await pc(context);
  await a.locator('#settings-open').click();
  for (let i = 0; i < 40; i++) tree.files[`Extra ${i}.pdf`] = pdf(`Quagga item${i}x`, `Extra ${i}`);
  // Hold the save that follows reading, as if the window closed first.
  await a.evaluate(() => { const post = Worker.prototype.postMessage; Worker.prototype.postMessage = function (m, ...r) { if (m?.type !== 'save') post.call(this, m, ...r); }; });
  await a.evaluate((t) => window.setTree(t), tree);
  await a.getByRole('button', { name: /^Check for changes/ }).first().click();
  await expect(a.locator('#count')).toContainText('61 documents', { timeout: 30000 });
  await a.close();
  const b = await open(context);
  await settled(b, 61);
  for (const i of [0, 17, 39]) await expect(await top(b, `item${i}x`)).toHaveAttribute('data-path', `Extra ${i}.pdf`);
});

for (const [name, b64] of [['JPEG 2000', JPEG2000], ['JBIG2', JBIG2]]) {
  test(`a ${name} image shows in the preview`, async ({ context }) => {
    tree.files['Scan.pdf'] = { b64, t: 1.7e12 };
    const page = await pc(context);
    await expect(await top(page, 'sample sheet')).toHaveAttribute('data-path', 'Scan.pdf');
    await expect(page.locator('#pv-canvas')).toBeVisible();
    const dark = () => page.locator('#pv-canvas').evaluate((c) => {
      const { data } = c.getContext('2d').getImageData(0, c.height * 0.15, c.width, c.height * 0.85);
      let n = 0;
      for (let i = 0; i < data.length; i += 4) if (data[i] < 60) n++;
      return n / (data.length / 4);
    });
    await expect.poll(dark).toBeGreaterThan(0.2);
  });
}
