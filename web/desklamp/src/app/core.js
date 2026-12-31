/** A file found in a folder; locked: it could not be opened, so its size and date are unknown. @typedef {{path: string, name: string, size: number, modified: number, locked?: boolean, file: () => Promise<File>}} Entry */
/** The files in a folder, and the subfolders that could not be listed (paths ending in "/"). @typedef {{entries: Entry[], skipped: string[]}} Listing */
/**
 * @typedef {{id: number, path: string, name: string, title: string, size: number, modified: number, pages: number, empty: number,
 *   error?: string, rev?: string, sections?: any[][], detected?: boolean, printed?: string[]}} Doc
 */
/** What a check found; unlisted: folders that could not be listed. @typedef {{at: number, added: number, changed: number, removed: number, unlisted: string[]}} Check */
/** @typedef {{id: number, tier: number, terms: string[]}} Hit */
/** @typedef {FileSystemDirectoryHandle & {queryPermission(o: object): Promise<string>, requestPermission(o: object): Promise<string>}} Folder */
/** @typedef {{hits: Hit[], snippets: Record<number, {h: string, hm: number[][], t: string, m: number[][]}>, pq: Query, total: number, matched?: number[]}} Results */

const $ = (/** @type {string} */ id) => /** @type {any} */ (document.getElementById(id));

/** @param {HTMLElement} pop */
const isOpen = (pop) => pop.matches(':popover-open');
/** @param {HTMLElement} pop @param {HTMLElement} source */
const openPop = (pop, source) => { if (!isOpen(pop)) /** @type {any} */ (pop).showPopover({ source }); };
/** @param {HTMLElement} pop */
const closePop = (pop) => { if (isOpen(pop)) pop.hidePopover(); };
const libUrl = (/** @type {string} */ id) => URL.createObjectURL(new Blob([$(id).textContent], { type: 'text/javascript' }));

/** @type {typeof import('pdfjs-dist')} */
let pdfjs; // loaded the first time a document is read or previewed (loadPdf), so opening the page does not wait for it
/** @type {Promise<void> | null} */
let pdfLoading = null;
const loadPdf = () => (pdfLoading ??= import(libUrl('lib-pdf')).then((m) => { pdfjs = m; }));
let pdfWorkerUrl = '';
const newPdfWorker = () => new pdfjs.PDFWorker({ port: /** @type {any} */ (new Worker(pdfWorkerUrl ||= libUrl('lib-pdf-worker'))) });
class BuiltInData {
  /** @param {{filename: string}} what @returns {Promise<Uint8Array>} */
  async fetch({ filename }) {
    const el = $(`lib-${filename.replace('.wasm', '')}`);
    if (!el) throw new Error('not built in');
    return Uint8Array.from(atob(el.textContent), (c) => c.charCodeAt(0));
  }
}
const DOC_OPTS = { isEvalSupported: false, enableXfa: false, stopAtErrors: false, useWasm: true, useWorkerFetch: false, wasmUrl: 'built-in/', BinaryDataFactory: BuiltInData };
const db = openDb();
/** Whether the browser promised to keep the saved index when disk space is low (null: not answered yet). @type {boolean | null} */
let keptStorage = null;
const pageOf = (/** @type {number} */ id) => id % PAGE_ID;
const documentOf = (/** @type {number} */ id) => Math.floor(id / PAGE_ID);
let indexFormat = 0;
/**
 * Your corrections (by file path) and plain names for document types.
 * sources: names of the documents folders (see Folders below).
 * exclude: subfolders left out of a source, as paths ending in "/" inside it. merged: folders that were folded into a source, same form.
 * @type {{fixes: Record<string, {title?: string, rev?: string, type?: string}>, typeNames: Record<string, string>, sources?: string[], exclude?: Record<string, string[]>, merged?: Record<string, string[]>}}
 */
let settings = { fixes: {}, typeNames: {} };
const fixOf = (/** @type {Doc} */ m) => settings.fixes[m.path] || {};
const display = (/** @type {Doc} */ m) => fixOf(m).title || m.title || m.name.replace(/\.pdf$/i, '');
const revOf = (/** @type {Doc} */ m) => fixOf(m).rev || m.rev || '';
/** Document type code from file names like XX-YY-07-FO-0004 (two letters after a two-digit group). */
const autoType = (/** @type {Doc} */ m) => m.name.match(/-\d{2}-([A-Za-z]{2,3})-\d/)?.[1].toUpperCase() || '';
const typeOf = (/** @type {Doc} */ m) => fixOf(m).type || autoType(m);
const typeName = (/** @type {string} */ code) => settings.typeNames[code] || code;

// ---- One window at a time ----
// Two windows would each keep an index of their own and save over each other's, so the window opened last takes over and
// the other one stops. It is asked first, so it can stop cleanly, and is made to if it does not answer.
let stopped = false;
/** @type {() => void} */ let release = () => {};
function stopHere() {
  if (stopped) return;
  stopped = true;
  gen++;
  indexer.terminate();
  release();
  const d = $('elsewhere');
  d.onclose = () => d.showModal(); // Escape must not bring back a window that no longer works
  $('use-here').onclick = () => location.reload();
  document.querySelector('dialog[open]')?.removeAttribute('open');
  d.showModal();
}
/** @returns {Promise<void>} */
function takeOver() {
  return new Promise((ready) => {
    if (!navigator.locks) { ready(); return; }
    const me = Date.now() + Math.random(), channel = new BroadcastChannel('desklamp-window'), waiting = new AbortController();
    const hold = () => stopped ? undefined : new Promise((/** @type {(v?: any) => void} */ done) => { clearTimeout(timer); release = done; ready(); });
    const timer = setTimeout(() => { if (stopped) return; waiting.abort('asking took too long'); navigator.locks.request('desklamp', { steal: true }, hold).catch(stopHere); }, 2000);
    channel.onmessage = ({ data }) => { if (data > me) { clearTimeout(timer); waiting.abort('a newer window'); stopHere(); } };
    navigator.locks.request('desklamp', { signal: waiting.signal }, hold).catch((err) => { if (err?.name === 'AbortError') stopHere(); });
    channel.postMessage(me);
  });
}

const indexer = new Worker(libUrl('lib-index-worker'));
let callNo = 0;
/** @type {Map<number, {resolve: (v: any) => void, reject: (e: Error) => void}>} */
const pending = new Map();
indexer.onmessage = ({ data }) => {
  const p = pending.get(data.id);
  pending.delete(data.id);
  if (data.error) noteConsole('worker', data.error);
  if (data.error) p?.reject(new Error(data.error));
  else p?.resolve(data.result);
};
indexer.onerror = (e) => noteConsole('worker', e.message);
/** @param {string} type @param {object} [args] @returns {Promise<any>} */
const call = (type, args = {}) => new Promise((resolve, reject) => {
  const id = ++callNo;
  pending.set(id, { resolve, reject });
  indexer.postMessage({ id, type, ...args });
});

/** @type {Map<string, Doc>} */ const documents = new Map();
/** @type {Map<number, Doc>} */ const byId = new Map();
/** @type {Map<string, Entry>} */ let files = new Map();
/** Files the last check could not open or read, by path: they keep what was read before and are tried again at the next check. @type {Map<string, {path: string, name: string, error?: string}>} */ const notOpened = new Map();
/** Documents that Rebuild still has to read again, by path: each keeps its earlier text until then. @type {Set<string>} */ const rereads = new Set();
/** @type {Map<string, Folder>} */ let folders = new Map();
let nextId = 1;
let gen = 0; // bumped by Rebuild so older reading stops
/** @type {{done: number, total: number, bytes: number, totalBytes: number, start: number}|null} */
let reading = null;
/** @type {Results|null} */ let res = null;
/** @type {{el: HTMLElement, hit?: Hit, more?: number, copies?: string}[]} */ let opts = [];
let selected = 0;
/** @type {Set<number>} */ const expanded = new Set();
/** @type {Set<string>} */ const copies = new Set();
const PAGES_SHOWN = 2;
/** @param {Doc} m */
const copyKey = (m) => m.name.replace(/\.pdf$/i, '').toLowerCase();
let typeFilter = '*';

// A source is one documents folder. Its name is saved with the index; the folder itself is chosen on this PC.
// A document's path is "name:folder/file.pdf" (names can't hold ":" and file names can't on Windows), or
// just "folder/file.pdf" for the first source, so indexes made before there were sources keep working.
const sourceIds = () => settings.sources || [''];
const sourceOf = (/** @type {string} */ path) => { const i = path.indexOf(':'); return i < 0 ? '' : path.slice(0, i); };
const inSource = (/** @type {string} */ id, /** @type {string} */ rel) => (id ? `${id}:${rel}` : rel);
const sourceLabel = (/** @type {string} */ id) => id || folders.get('')?.name || 'Main folder';
/** @param {string} path */
const shownPath = (path) => { const id = sourceOf(path); return id ? `${id} › ${path.slice(id.length + 1)}` : path; };

const remember = (/** @type {Doc} */ m) => { documents.set(m.path, m); byId.set(m.id, m); nextId = Math.max(nextId, m.id + 1); };

/** @param {string} id @param {string} rel */
const isLeftOut = (id, rel) => !!settings.exclude?.[id]?.some((p) => rel.startsWith(p));
/**
 * Lists the documents in a folder. A file or subfolder that can't be opened is noted and passed over, so the rest is still checked.
 * @param {FileSystemDirectoryHandle} dir @param {string} path @param {Listing} out @param {(found: number) => void} [tick] @returns {Promise<Listing>}
 */
async function listFolder(dir, path = '', out = { entries: [], skipped: [] }, tick = undefined) {
  for await (const h of /** @type {any} */ (dir).values()) {
    if (h.kind === 'directory') {
      const sub = `${path}${h.name}/`;
      try { await listFolder(h, sub, out, tick); } catch (err) { if (!isGone(err)) out.skipped.push(sub); }
    } else if (/\.pdf$/i.test(h.name)) {
      const e = { path: path + h.name, name: h.name, size: 0, modified: 0, file: () => h.getFile() };
      try {
        const f = await h.getFile();
        out.entries.push({ ...e, size: f.size, modified: f.lastModified });
      } catch (err) { if (!isGone(err)) out.entries.push({ ...e, locked: true }); }
      tick?.(out.entries.length);
    }
  }
  return out;
}
/** @param {any} err */
const isGone = (err) => err?.name === 'NotFoundError';

/** @param {Folder} dir @param {string} what */
async function listWithProgress(dir, what) {
  setWait('list', `${what}…`, undefined, { quick: true, settingsOnly: true });
  try {
    return await listFolder(dir, '', undefined, (n) => { if (n % 20 === 0) setWait('list', `${what}: ${n.toLocaleString()} documents found…`, undefined, { quick: true, settingsOnly: true }); });
  } finally { endWait('list'); }
}

/**
 * A document's file, asking for the folder if needed (call from a click or key). Without ask, only a folder that is
 * already allowed is used. @param {Doc} m @param {boolean} [ask]
 */
async function fileOf(m, ask = true) {
  const e = files.get(m.path);
  if (e) return e.file();
  const id = sourceOf(m.path);
  let root = folders.get(id);
  if (!root) { if (ask) showNote(`Choose the folder "${sourceLabel(id)}" on this PC (Details, under Sources) to open this document.`); return null; }
  if (!(await granted(root, 'read'))) {
    if (!ask || (await root.requestPermission({ mode: 'read' })) !== 'granted') return null;
    connect(id);
  }
  try {
    /** @type {any} */ let h = root;
    const parts = m.path.slice(id ? id.length + 1 : 0).split('/');
    for (const p of parts.slice(0, -1)) h = await h.getDirectoryHandle(p);
    return await (await h.getFileHandle(parts.at(-1))).getFile();
  } catch {
    if (ask) showNote(`"${display(m)}" was not found in the folder "${sourceLabel(id)}". Choose the folder that holds it (Details, under Sources).`);
    return null;
  }
}

/** @param {string} id */
async function chooseFolder(id) {
  try { await useFolder(await /** @type {any} */ (window).showDirectoryPicker({ id: 'documents', mode: 'read', startIn: folders.get(id) || 'documents' }), id); } catch { }
}

const banner = (/** @type {string} */ text) => { $('banner').textContent = text; $('banner').hidden = !text; };

const kvGet = (/** @type {string} */ k) => tx(db, 'kv', 'readonly', (t) => t.objectStore('kv').get(k));
const kvPut = (/** @type {string} */ k, /** @type {any} */ v) => stopped ? Promise.resolve() : tx(db, 'kv', 'readwrite', (t) => t.objectStore('kv').put(v, k)).catch(() => {});
/** @param {Folder|null} d @param {'read'|'readwrite'} mode */
const granted = async (d, mode) => !!d && (await d.queryPermission({ mode })) === 'granted';

/** @param {...string} classes one entry per line, e.g. "w60 lg" */
function skLines(...classes) {
  return classes.map((c) => { const i = document.createElement('i'); i.className = `sk ${c}`.trim(); return i; });
}
/** @param {() => void} change @returns {Promise<void>} */
function changeScreen(change) {
  const start = /** @type {any} */ (document).startViewTransition;
  if (!start || matchMedia('(prefers-reduced-motion: reduce)').matches) { change(); return Promise.resolve(); }
  return start.call(document, change).updateCallbackDone.catch(() => {});
}

