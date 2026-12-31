const saveIndex = async () => {
  setWait('store', 'Saving the index on this PC…', undefined, { quick: true, settingsOnly: true });
  try { return await call('save'); } finally { endWait('store'); }
};

/** @param {Entry[]} todo @param {number} g */
async function readAll(todo, g) {
  if (!todo.length) { await saveIndex(); showStatus(); return; }
  const st = reading = { done: 0, total: todo.length, bytes: 0, totalBytes: todo.reduce((s, e) => s + e.size, 0), start: performance.now() };
  const readers = Math.min(4, Math.max(1, (navigator.hardwareConcurrency || 2) - 1));
  let next = 0;
  let saved = performance.now(), pushed = performance.now();
  showStatus();
  await loadPdf();
  await Promise.all(Array.from({ length: readers }, async () => {
    const w = newPdfWorker();
    while (next < todo.length && g === gen) {
      const e = todo[next++];
      await readOne(e, w, g);
      st.done++;
      st.bytes += e.size;
      showStatus();
      refreshSoon();
      if (performance.now() - saved > 120000) { saved = performance.now(); await saveIndex(); }
      if (performance.now() - pushed > 600000) { pushed = performance.now(); pushIndex(); }
    }
    w.destroy();
  }));
  if (g !== gen) return;
  timed(`read ${todo.length} documents`, performance.now() - st.start);
  trail(`finished reading ${todo.length} documents`);
  reading = null;
  await saveIndex();
  showStatus();
  refreshSoon(true);
}

/** @param {Entry} e @param {any} w @param {number} g */
async function readOne(e, w, g) {
  const old = documents.get(e.path);
  /** @type {Doc} */
  const m = { id: old?.id ?? nextId++, path: e.path, name: e.name, title: '', size: e.size, modified: e.modified, pages: 0, empty: 0 };
  /** @type {string[]} */
  const pages = [];
  /** @type {string[]} Page numbers printed alone ("7", "Page 7", "- 7 -"), per page. */
  const bare = [];
  let task = null;
  /** @type {ArrayBuffer} */ let data;
  // A file that can't be opened now (online only while offline, or locked) or is damaged keeps what was read before. Nothing is
  // recorded for this version of it, so the next check tries again.
  try { data = await (await e.file()).arrayBuffer(); } catch { if (g === gen) notOpened.set(e.path, e); return; }
  notOpened.delete(e.path);
  try {
    task = pdfjs.getDocument({ data, worker: w, ...DOC_OPTS });
    const doc = await task.promise;
    const info = /** @type {any} */ (await doc.getMetadata().catch(() => null))?.info;
    m.sections = await sectionsOf(doc);
    m.detected = !m.sections.length;
    m.printed = [];
    for (let p = 1; p <= doc.numPages && g === gen; p++) {
      const page = await doc.getPage(p);
      const tc = await page.getTextContent();
      const t = pageText(tc.items);
      if (p === 1) {
        m.title = cleanTitle(titleOf(tc.items, info?.Title));
      }
      if (p <= 2 && !m.rev) m.rev = revisionOf(t, e.name);
      const of = printedPage(t, doc.numPages);
      m.printed.push(of);
      const alone = of ? '' : bareNumber(t) || edgeCount(t);
      bare.push(alone);
      if (m.detected && m.sections.length < 500) {
        for (const [depth, title] of headingsOf(tc.items)) m.sections.push([p, depth, title]);
      }
      page.cleanup();
      if (t.trim().length < 20) m.empty++;
      pages.push(t);
    }
  } catch (err) {
    m.error = /** @type {any} */ (err)?.name === 'PasswordException' ? 'password protected' : 'could not be read';
  } finally {
    task?.destroy();
  }
  if (g !== gen) return;
  if (m.error && old?.pages) { notOpened.set(e.path, { path: e.path, name: e.name, error: m.error }); return; }
  m.pages = pages.length;
  if (!m.sections?.length) { delete m.sections; delete m.detected; }
  // Trust printed page numbers only when most pages show them with the same total.
  const totals = (m.printed || []).map((x) => x.split(' of ')[1]).filter(Boolean);
  const total = totals.sort((a, b) => totals.filter((t) => t === b).length - totals.filter((t) => t === a).length)[0];
  if (total && totals.filter((t) => t === total).length >= Math.max(2, m.pages / 2)) {
    m.printed = (m.printed || []).map((x) => (x.endsWith(` of ${total}`) ? x : ''));
  } else {
    // Numbers printed alone are trusted when they keep a steady offset from the PDF page: the most
    // common offset across the document, or the offset of a neighbouring page (numbering may restart
    // per chapter, and cover and front matter may be unnumbered).
    const offsets = bare.map((x, i) => (x ? Number(x) - (i + 1) : NaN));
    const found = offsets.filter((o) => !Number.isNaN(o));
    const best = found.sort((a, b) => found.filter((o) => o === b).length - found.filter((o) => o === a).length)[0];
    const near = (/** @type {number} */ i) => {
      for (let d = 1; d <= 3; d++) if (offsets[i - d] === offsets[i] || offsets[i + d] === offsets[i]) return true;
      return false;
    };
    const fits = bare.map((x, i) => (x && (offsets[i] === best || near(i)) ? x : ''));
    if (fits.filter(Boolean).length >= Math.max(3, m.pages / 3)) {
      m.printed = fits;
    } else delete m.printed;
  }
  const kept = stripRepeats(pages);
  await call('add', { document: m, pages: kept });
  remember(m);
  rereads.delete(e.path);
}
