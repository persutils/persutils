/**
 * Edge asks again for folder access each time a local page is opened. Rather than a separate
 * button press, each click or key press on a result asks for the next folder still waiting.
 */
/** @type {Set<Folder>} */ const declined = new Set();
async function askNext() {
  // Ask for every folder still waiting together, so one click covers all of them.
  /** @type {[Folder, 'read', string][]} */
  const all = [...folders].filter(([id]) => sourceIds().includes(id)).map(([id, d]) => [d, 'read', id]);
  const waiting = [];
  for (const [d, mode, id] of all) {
    if (!declined.has(d) && !(await granted(d, mode))) waiting.push(d.requestPermission({ mode }).then((r) => /** @type {const} */ ([d, r, id])));
  }
  const file = indexFile && !declined.has(/** @type {any} */ (indexFile)) && !(await granted(/** @type {any} */ (indexFile), 'readwrite')) ? indexFile : null;
  const asked = file?.requestPermission({ mode: 'readwrite' });
  for (const [d, r, id] of await Promise.all(waiting)) {
    trail(`documents folder access ${r}`);
    if (r !== 'granted') declined.add(d);
    else connect(id);
  }
  if (file) {
    const r = await asked;
    trail(`index file access ${r}`);
    if (r !== 'granted') declined.add(/** @type {any} */ (file));
    else loadNewer().then(() => { if (unsaved) pushIndex(); });
  }
  await showAccess();
}

async function showAccess() {
  let waiting = false;
  for (const id of sourceIds()) { const d = folders.get(id); if (d && !(await granted(d, 'read'))) waiting = true; }
  await showFileBar();
  $('reconnect').hidden = !waiting;
  $('settings-flag').hidden = !waiting;
  $('settings-open').classList.toggle('attn', waiting);
}

/** @param {string} [only] just this source @returns {Promise<boolean>} whether any folder could be read */
async function connect(only) {
  await showAccess();
  let any = false;
  /** @type {Check} */ const total = { at: Date.now(), added: 0, changed: 0, removed: 0, unlisted: [] };
  for (const id of only === undefined ? sourceIds() : [only]) {
    const d = folders.get(id);
    if (!d || !(await granted(d, 'read'))) continue;
    any = true;
    const t0 = performance.now();
    /** @type {Listing} */ let found;
    try { found = await listWithProgress(d, 'Checking for new or changed documents'); } catch (err) {
      noteConsole('documents folder', errName(err));
      total.unlisted.push(sourceLabel(id));
      continue;
    }
    const all = found.entries;
    total.unlisted.push(...found.skipped.map((p) => shownPath(inSource(id, p.slice(0, -1)))));
    timed(`list ${all.length} files`, performance.now() - t0);
    listings.set(id, subfolderCounts(all));
    const f = await sync(all.filter((e) => !isLeftOut(id, e.path)).map((e) => ({ ...e, path: inSource(id, e.path) })), [id], found.skipped.map((p) => inSource(id, p)));
    total.added += f.added; total.changed += f.changed; total.removed += f.removed;
  }
  if (any) {
    watchSources();
    lastCheck = total;
    scheduleSettings();
  }
  return any;
}

/** @type {Map<string, {dir: Folder, observer: any, timer: number}>} */
const watchers = new Map();
const WATCH_DELAY = 3000; // wait for a burst of changes (a sync, a copy) to settle before checking

/** @param {string} id @param {any} r */
function matters(id, r) {
  if (r.type === 'errored' || r.type === 'unknown') return true;
  const parts = [...(r.relativePathComponents || [])];
  if (r.changedHandle?.kind === 'directory') return true; // a folder moved or removed takes its documents with it
  const name = String(parts.at(-1) || r.changedHandle?.name || '');
  return /\.pdf$/i.test(name) && !isLeftOut(id, parts.join('/'));
}

/** @param {string} id */
function recheckSoon(id) {
  const w = watchers.get(id);
  if (!w) return;
  clearTimeout(w.timer);
  w.timer = window.setTimeout(async () => {
    if (watchers.get(id) !== w) return;
    if (reading) { recheckSoon(id); return; }
    trail('documents folder changed, checking');
    await connect(id);
  }, WATCH_DELAY);
}

/**
 * Keeps the index up to date while the page is open: when documents appear, change or go, the folder is checked again.
 * Where the browser cannot watch folders (or a folder is not allowed yet) nothing changes: Reindex and the check at
 * startup still work. @param {string} id
 */
async function watchSource(id) {
  const Observer = /** @type {any} */ (window).FileSystemObserver;
  const dir = folders.get(id);
  if (!Observer || !dir || watchers.has(id) || !(await granted(dir, 'read'))) return;
  /** @type {{dir: Folder, observer: any, timer: number}} */
  const w = { dir, observer: null, timer: 0 };
  w.observer = new Observer((/** @type {any[]} */ records) => {
    if (!sourceIds().includes(id) || folders.get(id) !== dir) { w.observer.disconnect(); watchers.delete(id); return; }
    if (records.some((r) => matters(id, r))) recheckSoon(id);
  });
  watchers.set(id, w);
  try { await w.observer.observe(dir, { recursive: true }); trail('watching a documents folder'); } catch { watchers.delete(id); }
}

const watchSources = () => Promise.all(sourceIds().map(watchSource));
