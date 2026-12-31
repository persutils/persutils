/**
 * @param {Entry[]} entries @param {string[]} [ids] the sources these files come from
 * @param {string[]} [skipped] subfolders that could not be listed, whose documents are kept as they are
 * @returns {Promise<{added: number, changed: number, removed: number}>}
 */
async function sync(entries, ids = sourceIds(), skipped = []) {
  const found = { added: 0, changed: 0, removed: 0 };
  if (plan?.kind === 'read') plan = null;
  const g = gen;
  for (const path of files.keys()) if (ids.includes(sourceOf(path))) files.delete(path);
  for (const path of notOpened.keys()) if (ids.includes(sourceOf(path))) notOpened.delete(path);
  for (const e of entries) { files.set(e.path, e); if (e.locked) notOpened.set(e.path, e); }
  schedulePreview();
  trail(`checking ${entries.length} files in ${ids.length} documents folder(s)`);
  const gone = [...documents.values()].filter((m) => ids.includes(sourceOf(m.path)) && !files.has(m.path) && !skipped.some((p) => m.path.startsWith(p)));
  for (const [i, m] of gone.entries()) {
    setWait('update', `Removing deleted documents from the index: ${i + 1} of ${gone.length}`, i / gone.length, { quick: true });
    await call('remove', { document: m });
    documents.delete(m.path);
    byId.delete(m.id);
    found.removed++;
  }
  endWait('update');
  const todo = entries.filter((e) => {
    const m = documents.get(e.path);
    return !e.locked && (!m || rereads.has(e.path) || m.size !== e.size || m.modified !== e.modified);
  }).sort((a, b) => a.size - b.size);
  if (g !== gen) return found;
  // A large first read may download many online-only files, so it waits for a go-ahead.
  const bytes = todo.reduce((n, e) => n + e.size, 0);
  const key = ids.join('\n');
  if (todo.length > BIG_COUNT || bytes > BIG_BYTES) {
    if (!approved.delete(key)) {
      plan = { kind: 'read', ids, entries, skipped, count: todo.length, bytes };
      setWait('plan', `${todo.length.toLocaleString()} documents are waiting for your go-ahead (Details).`, null, { bar: false });
      showFolders(true);
      return found;
    }
  }
  const known = new Set(documents.keys());
  await readAll(todo, g);
  for (const e of todo) if (!notOpened.has(e.path)) found[known.has(e.path) ? 'changed' : 'added']++;
  if (g === gen && (found.added || found.changed || found.removed)) pushIndex();
  return found;
}

const BIG_COUNT = 2000, BIG_BYTES = 4 * 1073741824;
/** @type {Set<string>} sources whose next large read is already approved */ const approved = new Set();
/** @type {null | {kind: 'read', ids: string[], entries: Entry[], skipped: string[], count: number, bytes: number}} */
let plan = null;
/** @type {Map<string, Map<string, {n: number, newest: number}>>} */
const listings = new Map();
/** @param {Entry[]} entries */
function subfolderCounts(entries) {
  /** @type {Map<string, {n: number, newest: number}>} */ const out = new Map();
  for (const e of entries) {
    const i = e.path.indexOf('/');
    const name = i < 0 ? '' : e.path.slice(0, i);
    const c = out.get(name) || { n: 0, newest: 0 };
    c.n++; c.newest = Math.max(c.newest, e.modified);
    out.set(name, c);
  }
  return out;
}
/** @param {string} text */
const sourcesNote = (text) => { $('sources-note').textContent = text; };

/** @type {Check|null} */
let lastCheck = null;
const fmtWhen = (/** @type {number} */ t) => new Date(t).toLocaleString([], { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' });
function checkNote() {
  if (!lastCheck) return '';
  const { added, changed, removed } = lastCheck;
  const time = new Date(lastCheck.at).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
  const parts = [added && `${added} new`, changed && `${changed} changed`, removed && `${removed} removed`].filter(Boolean);
  const n = notOpened.size, { unlisted } = lastCheck;
  return [
    `Last checked at ${time}: ${parts.length ? parts.join(', ') : 'no changes'}.`,
    n && `${n.toLocaleString()} document${n === 1 ? '' : 's'} could not be opened and will be tried again at the next check.`,
    unlisted.length && `Could not look inside ${unlisted.map((p) => `"${p}"`).join(', ')}. Documents already read there are kept.`,
  ].filter(Boolean).join(' ');
}
