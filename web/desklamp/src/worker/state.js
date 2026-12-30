/** @type {Map<string, any>} */
let indexes = new Map();
/** @type {Set<string>} */
const dirty = new Set();
/** @param {string} id */
const indexOf = (id) => { let i = indexes.get(id); if (!i) indexes.set(id, (i = new Index(OPTIONS))); return i; };
/** @param {any} document @param {string[]} pages */
const entries = (document, pages) => {
  const title = `${settings.fixes[document.path]?.title || ''} ${document.title} ${document.name}`;
  return pages.map((text, i) => ({ id: document.id * PAGE_ID + i + 1, title, section: sectionAt(document.sections, i + 1), text }));
};
/** @type {Map<number, number>} document id -> times opened */
let opens = new Map();
/** @type {{fixes: Record<string, {title?: string, rev?: string, type?: string}>, typeNames: Record<string, string>, sources?: string[], exclude?: Record<string, string[]>, merged?: Record<string, string[]>}} */
let settings = { fixes: {}, typeNames: {} };
/**
 * Combines settings changed both here and in the index file since they last matched (base). A change made here wins over
 * the file; anything not changed here follows the file. Without a base (the file is new to this PC) the file wins, and
 * corrections it does not have are added.
 * @param {typeof settings | null} base @param {typeof settings} mine @param {typeof settings} theirs @returns {typeof settings}
 */
function mergeSettings(base, mine, theirs) {
  const same = (/** @type {any} */ a, /** @type {any} */ b) => JSON.stringify(a) === JSON.stringify(b);
  /** @param {Record<string, any>} b @param {Record<string, any>} m @param {Record<string, any>} t */
  const byKey = (b, m, t) => {
    const out = { ...t };
    for (const k of new Set([...Object.keys(b), ...Object.keys(m)])) if (!same(b[k], m[k])) { if (k in m) out[k] = m[k]; else delete out[k]; }
    return out;
  };
  if (!base) return { ...theirs, fixes: { ...mine.fixes, ...theirs.fixes }, typeNames: { ...mine.typeNames, ...theirs.typeNames } };
  const out = { ...theirs, fixes: byKey(base.fixes, mine.fixes, theirs.fixes), typeNames: byKey(base.typeNames, mine.typeNames, theirs.typeNames) };
  if (!same(base.sources, mine.sources)) {
    const was = base.sources || [], now = mine.sources || [];
    out.sources = [...new Set([...(theirs.sources || []).filter((s) => now.includes(s) || !was.includes(s)), ...now.filter((s) => !was.includes(s))])];
  }
  if (!same(base.exclude, mine.exclude)) out.exclude = byKey(base.exclude || {}, mine.exclude || {}, theirs.exclude || {});
  if (!same(base.merged, mine.merged)) out.merged = byKey(base.merged || {}, mine.merged || {}, theirs.merged || {});
  return out;
}
const saveSettings = () => tx(db, 'kv', 'readwrite', (t) => t.objectStore('kv').put(settings, 'settings'));

/** @param {any} m document record: discard its pages from the index */
function discard(m) {
  const ms = indexes.get(srcOf(m.path));
  if (!ms) return;
  for (let p = 1; p <= m.pages; p++) {
    const id = m.id * PAGE_ID + p;
    if (ms.has(id)) ms.discard(id);
  }
}

const pageCount = () => [...indexes.values()].reduce((n, i) => n + i.documentCount, 0);

/**
 * Page text is stored as one gzip block per document (a JSON array of its pages), so it takes a
 * fraction of the space. Page ids are document id * PAGE_ID + page number.
 * @param {number[]} ids @returns {Promise<Map<number, string>>}
 */
async function texts(ids) {
  const need = [...new Set(ids.map((id) => Math.floor(id / PAGE_ID)))].filter((m) => !docCache.has(m));
  if (need.length) {
    /** @type {Map<number, ArrayBuffer>} */
    const raw = new Map();
    await tx(db, 'pages', 'readonly', (t) => {
      const s = t.objectStore('pages');
      for (const m of need) s.get(m).onsuccess = (e) => { const r = /** @type {IDBRequest} */ (e.target).result; if (r) raw.set(m, r); };
    });
    for (const m of need) {
      const b = raw.get(m);
      docCache.set(m, b ? JSON.parse(await gunzip(b)) : []);
    }
  }
  /** @type {Map<number, string>} */
  const out = new Map();
  for (const id of ids) {
    const m = Math.floor(id / PAGE_ID);
    const doc = docCache.get(m);
    out.set(id, doc?.[id - m * PAGE_ID - 1] ?? '');
  }
  // Most recently used last, so the oldest documents are the ones dropped.
  for (const m of new Set(ids.map((id) => Math.floor(id / PAGE_ID)))) {
    const doc = docCache.get(m);
    if (doc) { docCache.delete(m); docCache.set(m, doc); }
  }
  while (docCache.size > 150) docCache.delete(/** @type {number} */ (docCache.keys().next().value));
  return out;
}
/** @type {Map<number, string[]>} */
const docCache = new Map();

/** @param {any} document */
async function reindex(document) {
  const ids = Array.from({ length: document.pages }, (_, i) => document.id * PAGE_ID + i + 1);
  const t = await texts(ids);
  await handlers.add({ document, pages: ids.map((id) => t.get(id) ?? '') });
}

/**
 * Repairs an index that does not match the stored documents: a window was closed, or two windows were reading, before it
 * was saved. @param {any[]} documents
 */
async function mend(documents) {
  /** @type {[string, Unsaved][]} */ const marks = [];
  await tx(db, 'kv', 'readonly', (t) => {
    const s = t.objectStore('kv');
    s.getAllKeys(UNSAVED_KEYS).onsuccess = (e) => {
      for (const k of /** @type {string[]} */ (/** @type {IDBRequest} */ (e.target).result)) s.get(k).onsuccess = (g) => marks.push([k, /** @type {IDBRequest} */ (g.target).result]);
    };
  });
  const again = new Set();
  for (const [k, mark] of marks) {
    const id = Number(k.slice('unsaved:'.length));
    again.add(id);
    unsaved.set(id, mark);
    dirty.add(mark.src);
    for (const [src, ms] of indexes) for (let p = 1; p <= mark.pages; p++) if (ms.has(id * PAGE_ID + p)) { ms.discard(id * PAGE_ID + p); dirty.add(src); }
  }
  for (const m of documents) if (m.pages && (again.has(m.id) || !indexes.get(srcOf(m.path))?.has(m.id * PAGE_ID + 1))) await reindex(m);
  if (dirty.size) await handlers.save();
}
