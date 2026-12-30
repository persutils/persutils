const handlers = {
  async init() {
    opens = new Map((await tx(db, 'kv', 'readonly', (t) => t.objectStore('kv').get('opens'))) || []);
    settings = { fixes: {}, typeNames: {}, ...(await tx(db, 'kv', 'readonly', (t) => t.objectStore('kv').get('settings'))) };
    const format = await tx(db, 'kv', 'readonly', (t) => t.objectStore('kv').get('format'));
    await tx(db, 'kv', 'readwrite', (t) => { for (const k of ['changelog', 'lastChanges', 'groups']) t.objectStore('kv').delete(k); }); // left by older versions
    try {
      if (format === FORMAT) {
        /** @type {[string, PackedIndex][]} */
        const saved = [];
        await tx(db, 'kv', 'readonly', (t) => {
          const s = t.objectStore('kv');
          s.getAllKeys(INDEX_KEYS).onsuccess = (e) => {
            for (const k of /** @type {string[]} */ (/** @type {IDBRequest} */ (e.target).result)) s.get(k).onsuccess = (g) => saved.push([k.slice(6), /** @type {IDBRequest} */ (g.target).result]);
          };
        });
        indexes = new Map();
        for (const [id, packed] of saved) indexes.set(id, unpackIndex(packed));
        await mend(await tx(db, 'documents', 'readonly', (t) => t.objectStore('documents').getAll()));
        return { pages: pageCount(), settings, format: FORMAT };
      }
    } catch { }
    await handlers.reset();
    return { pages: 0, settings, format: FORMAT };
  },

  /** @param {{document: any, pages: string[]}} a */
  async add({ document, pages }) {
    const old = await tx(db, 'documents', 'readonly', (t) => t.objectStore('documents').get(document.path));
    if (old) discard(old);
    docCache.clear();
    const packed = await gzip(JSON.stringify(pages));
    const mark = unsavedMark(srcOf(document.path), Math.max(old?.pages || 0, document.pages));
    await tx(db, ['pages', 'documents', 'kv'], 'readwrite', (t) => {
      const s = t.objectStore('pages');
      if (old && old.id !== document.id) { s.delete(old.id); t.objectStore('kv').put(mark, `unsaved:${old.id}`); }
      t.objectStore('kv').put(mark, `unsaved:${document.id}`);
      s.put(packed, document.id);
      t.objectStore('documents').put(document, document.path);
    });
    indexOf(srcOf(document.path)).addAll(entries(document, pages));
    if (old && old.id !== document.id) unsaved.set(old.id, mark);
    unsaved.set(document.id, mark);
    dirty.add(srcOf(document.path));
  },

  /** @param {{document: any}} a */
  async remove({ document }) {
    discard(document);
    docCache.clear();
    const mark = unsavedMark(srcOf(document.path), document.pages);
    await tx(db, ['pages', 'documents', 'kv'], 'readwrite', (t) => {
      t.objectStore('kv').put(mark, `unsaved:${document.id}`);
      t.objectStore('pages').delete(document.id);
      t.objectStore('documents').delete(document.path);
    });
    unsaved.set(document.id, mark);
    dirty.add(srcOf(document.path));
  },

  async reset() {
    indexes = new Map();
    docCache.clear();
    await tx(db, ['pages', 'documents', 'kv'], 'readwrite', (t) => {
      t.objectStore('pages').clear();
      t.objectStore('documents').clear();
      t.objectStore('kv').delete(INDEX_KEYS);
      t.objectStore('kv').delete(UNSAVED_KEYS);
      t.objectStore('kv').delete('index'); // left by older versions
    });
    dirty.clear();
    unsaved.clear();
  },

  async save() {
    const ids = [...dirty];
    dirty.clear();
    for (const id of ids) {
      const ms = indexes.get(id);
      const packed = ms?.documentCount ? packIndex(ms) : null;
      if (!ms?.documentCount) indexes.delete(id);
      const marks = [...unsaved].filter(([, m]) => m.src === id);
      await tx(db, 'kv', 'readwrite', (t) => {
        if (packed) t.objectStore('kv').put(packed, `index:${id}`);
        else t.objectStore('kv').delete(`index:${id}`);
        const kv = t.objectStore('kv');
        kv.put(FORMAT, 'format');
        // A document changed again meanwhile has a newer mark, which stays for the next save.
        for (const [doc, m] of marks) kv.get(`unsaved:${doc}`).onsuccess = (e) => { if (/** @type {IDBRequest} */ (e.target).result?.n === m.n) kv.delete(`unsaved:${doc}`); };
      });
      for (const [doc, m] of marks) if (unsaved.get(doc) === m) unsaved.delete(doc);
    }
  },

  /**
   * Everything another PC needs, as one gzip file: a length-prefixed JSON header (settings, documents, and each
   * index without its typed arrays), then the typed arrays of each index, then each document's stored page text.
   * Also returns the settings as they are in the file. @returns {Promise<{blob: Blob, settings: typeof settings}>}
   */
  async exportBlob() {
    await handlers.save();
    /** @type {any[]} */ let documents = [];
    /** @type {number[]} */ let keys = [];
    /** @type {ArrayBuffer[]} */ let blocks = [];
    /** @type {string[]} */ let indexKeys = [];
    /** @type {PackedIndex[]} */ let packed = [];
    await tx(db, ['documents', 'pages', 'kv'], 'readonly', (t) => {
      const res = (/** @type {Event} */ e) => /** @type {IDBRequest} */ (e.target).result;
      t.objectStore('documents').getAll().onsuccess = (e) => { documents = res(e); };
      t.objectStore('pages').getAllKeys().onsuccess = (e) => { keys = res(e); };
      t.objectStore('pages').getAll().onsuccess = (e) => { blocks = res(e); };
      t.objectStore('kv').getAllKeys(INDEX_KEYS).onsuccess = (e) => { indexKeys = res(e); };
      t.objectStore('kv').getAll(INDEX_KEYS).onsuccess = (e) => { packed = res(e); };
    });
    const kept = structuredClone(settings);
    const header = new TextEncoder().encode(JSON.stringify({
      kind: 'desklamp-index', format: FORMAT, settings: kept, opens: [...opens], documents,
      indexes: indexKeys.map((k, i) => ({ id: k.slice(6), meta: packed[i].meta, terms: packed[i].terms, sizes: ARRAYS.map((a) => packed[i][a].length) })),
      pages: keys, pageBytes: blocks.map((b) => b.byteLength),
    }));
    /** @type {BlobPart[]} */
    const parts = [new Uint32Array([header.length]), header];
    for (const p of packed) for (const a of ARRAYS) parts.push(/** @type {ArrayBufferView<ArrayBuffer>} */ (p[a]));
    parts.push(...blocks);
    return { blob: await new Response(new Blob(parts).stream().pipeThrough(new CompressionStream('gzip'))).blob(), settings: kept };
  },

  /**
   * Replaces this PC's index with one saved by exportBlob, keeping corrections and folder choices made here that the file
   * does not have yet (see mergeSettings). Returns what the page needs, or null if the file is not an index this version
   * can use; nothing is changed then. @param {{blob: Blob, base: typeof settings | null}} a
   */
  async importBlob({ blob, base }) {
    const buf = await new Response(blob.stream().pipeThrough(new DecompressionStream('gzip'))).arrayBuffer();
    const size = new DataView(buf).getUint32(0, true);
    const meta = JSON.parse(new TextDecoder().decode(new Uint8Array(buf, 4, size)));
    if (meta.kind !== 'desklamp-index' || meta.format !== FORMAT) return null;
    let at = 4 + size;
    /** @param {number} bytes */
    const take = (bytes) => { const b = buf.slice(at, at + bytes); at += bytes; return b; };
    /** @type {[string, PackedIndex][]} */
    const saved = meta.indexes.map((/** @type {any} */ x) => {
      const [masks, lens, ids, freqs] = ARRAYS.map((a, i) => new TYPES[i](take(x.sizes[i] * TYPES[i].BYTES_PER_ELEMENT)));
      return [x.id, { meta: x.meta, terms: x.terms, masks, lens, ids, freqs }];
    });
    await handlers.reset();
    for (let i = 0; i < meta.pages.length; i += 200) {
      const batch = meta.pages.slice(i, i + 200).map((/** @type {number} */ id, /** @type {number} */ k) => [id, take(meta.pageBytes[i + k])]);
      await tx(db, 'pages', 'readwrite', (t) => { for (const [id, b] of batch) t.objectStore('pages').put(b, id); });
    }
    /** @type {typeof settings} */ const theirs = { fixes: {}, typeNames: {}, ...meta.settings };
    settings = mergeSettings(base, settings, theirs);
    opens = new Map(meta.opens || []);
    await tx(db, ['documents', 'kv'], 'readwrite', (t) => {
      for (const m of meta.documents) t.objectStore('documents').put(m, m.path);
      const kv = t.objectStore('kv');
      for (const [id, p] of saved) kv.put(p, `index:${id}`);
      kv.put(settings, 'settings');
      kv.put([...opens], 'opens');
      kv.put(FORMAT, 'format');
    });
    indexes = new Map(saved.map(([id, p]) => [id, unpackIndex(p)]));
    // Corrected names are searchable, so documents whose correction differs from the file's are indexed again.
    for (const m of meta.documents) if (JSON.stringify(settings.fixes[m.path]) !== JSON.stringify(theirs.fixes[m.path])) await reindex(m);
    const left = new Set(settings.sources || ['']);
    const documents = meta.documents.filter((/** @type {any} */ m) => left.has(srcOf(m.path)));
    for (const m of meta.documents) if (!left.has(srcOf(m.path))) await handlers.remove({ document: m });
    await mend(documents);
    await handlers.save();
    return { documents, settings, theirs, ahead: JSON.stringify(settings) !== JSON.stringify(theirs) };
  },

  /** @param {{document: any, fix: {title?: string, rev?: string, type?: string}, typeName?: {code: string, name: string}}} a */
  async fix({ document, fix, typeName: type }) {
    const clean = Object.fromEntries(Object.entries(fix).filter(([, v]) => v));
    if (Object.keys(clean).length) settings.fixes[document.path] = clean;
    else delete settings.fixes[document.path];
    if (type?.code) {
      if (type.name) settings.typeNames[type.code] = type.name;
      else delete settings.typeNames[type.code];
    }
    await saveSettings();
    await reindex(document);
    await handlers.save();
    return settings;
  },

  /** @param {{sources: string[], exclude?: Record<string, string[]>, merged?: Record<string, string[]>}} a */
  async setSources({ sources, exclude, merged }) {
    settings.sources = sources;
    if (exclude) settings.exclude = exclude;
    if (merged) settings.merged = merged;
    await saveSettings();
    return settings;
  },

  /** @param {{moves: {document: any, path: string}[]}} a @returns {Promise<any[]>} the documents with their new paths */
  async moveDocuments({ moves }) {
    /** @type {any[]} */ const out = [];
    for (const { document: old, path } of moves) {
      discard(old);
      dirty.add(srcOf(old.path));
      const document = { ...old, path };
      const mark = unsavedMark(srcOf(old.path), old.pages);
      if (settings.fixes[old.path]) { settings.fixes[path] = settings.fixes[old.path]; delete settings.fixes[old.path]; }
      const t = await texts(Array.from({ length: document.pages }, (_, i) => document.id * PAGE_ID + i + 1));
      docCache.clear();
      indexOf(srcOf(path)).addAll(entries(document, [...t.values()]));
      dirty.add(srcOf(path));
      await tx(db, ['documents', 'kv'], 'readwrite', (tr) => { tr.objectStore('documents').delete(old.path); tr.objectStore('documents').put(document, path); tr.objectStore('kv').put(mark, `unsaved:${old.id}`); });
      unsaved.set(old.id, mark);
      out.push(document);
    }
    await saveSettings();
    return out;
  },

  /** @param {{documentId: number}} a */
  async opened({ documentId }) {
    opens.set(documentId, (opens.get(documentId) || 0) + 1);
    await tx(db, 'kv', 'readwrite', (t) => t.objectStore('kv').put([...opens], 'opens'));
  },

  search: searchPages,
  snippets: snippetsFor,
};

onmessage = async ({ data }) => {
  try {
    const result = await handlers[/** @type {keyof typeof handlers} */ (data.type)](data);
    postMessage({ id: data.id, result });
  } catch (e) {
    postMessage({ id: data.id, error: String(/** @type {any} */ (e)?.stack || e) });
  }
};
