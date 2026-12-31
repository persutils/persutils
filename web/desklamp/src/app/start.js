$('sort').onchange = () => {
  sortBy = $('sort').value;
  try { localStorage.setItem('sortBy', sortBy); } catch { }
  trail(`sort: ${sortBy}`);
  render(opts[selected]?.hit?.id || 0);
};
let typingTimer = 0;
// Wait a moment after the last key so a fast typist triggers one search, not one per letter.
$('q').addEventListener('focus', fillRecentSearches);
$('q').addEventListener('click', fillRecentSearches);
$('q').addEventListener('input', () => {
  fillRecentSearches();
  clearTimeout(typingTimer);
  typingTimer = window.setTimeout(() => runSearch(), 60);
});
$('q').addEventListener('keydown', (/** @type {KeyboardEvent} */ e) => {
  const o = opts[selected];
  if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
    e.preventDefault();
    askNext();
    select(selected + (e.key === 'ArrowDown' ? 1 : -1));
  } else if (e.key === 'Enter') {
    e.preventDefault();
    rememberSearch();
    if (o?.more) expand(o.more);
    else if (o?.copies) showCopies(o.copies);
    else if (o?.hit) openHit(o.hit);
  } else if (e.key === 'Escape') {
    e.preventDefault();
    closePop($('recent-pop'));
    $('q').value = '';
    runSearch();
  } else if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'c' && $('q').selectionStart === $('q').selectionEnd && o?.hit) {
    e.preventDefault();
    const m = byId.get(documentOf(o.hit.id));
    if (m) navigator.clipboard.writeText(`${display(m)} (${m.name.replace(/\.pdf$/i, '')}), page ${pageOf(o.hit.id)}`);
  } else if (e.key === 'F2' && o?.hit) {
    e.preventDefault();
    rename(o.hit);
  }
});
$('pick').onclick = $('add-folder').onclick = () => picked(async () => {
  const h = await /** @type {any} */ (window).showDirectoryPicker({ id: 'documents', mode: 'read', startIn: 'documents' });
  setupStatus(`Opening "${h.name}"…`);
  await useFolder(h);
  setupStatus('');
}, (text) => { setupStatus(text); sourcesNote(text); });
$('reconnect').onclick = askNext;
const NO_ACCESS = 'Allow access to a documents folder first (see Sources below).';
$('reindex').onclick = async () => {
  trail('reindex');
  if (reading) return;
  if (!(await connect())) $('reading-note').textContent = NO_ACCESS;
};
$('rebuild').onclick = async () => {
  const b = $('rebuild');
  if (!b.dataset.sure) {
    b.dataset.sure = '1';
    b.textContent = 'Read every document again?';
    b.onblur = () => { delete b.dataset.sure; b.textContent = 'Rebuild'; };
    return;
  }
  b.onblur = null;
  delete b.dataset.sure;
  b.textContent = 'Rebuild';
  trail('rebuild');
  const entries = [...files.values()];
  gen++;
  reading = null;
  for (const path of documents.keys()) rereads.add(path);
  if (await connect()) return;
  if (entries.length) sync(entries, [...new Set(entries.map((e) => sourceOf(e.path)))]);
  else if (documents.size) $('reading-note').textContent = NO_ACCESS;
  else { $('setup').hidden = false; showSettings(false); }
};
addEventListener('resize', schedulePreview);

export {}; // the only part that waits at the top level, so the only part that is a module for the type check
setWait('load', 'Loading the index…', undefined, { settingsOnly: true });
await takeOver();
const initStart = performance.now();
const init = await call('init');
timed('index load from this PC', performance.now() - initStart);

indexFormat = init.format;
settings = init.settings; // init clears saved data first if an older, incompatible version made it
for (const m of await tx(db, 'documents', 'readonly', (t) => t.objectStore('documents').getAll())) remember(m);
folders = new Map(Object.entries((await kvGet('folders')) || ((await kvGet('folder')) ? { '': await kvGet('folder') } : {})));
if (!('showDirectoryPicker' in window)) {
  for (const id of ['pick', 'add-folder']) $(id).hidden = true;
  $('pick-unsupported').hidden = false;
}
if (!canUseFiles) $('setup-file').hidden = $('setup-hint').hidden = $('file-section').hidden = true;
indexFile = (await kvGet('indexFile')) || null;
fileState = (await kvGet('indexFileState')) || fileState;
fileSettings = (await kvGet('indexFileSettings')) || null;
unsaved = !!(await kvGet('indexFileUnsaved'));
watchIndexFile();
if (!folders.size && !documents.size && !files.size) $('setup').hidden = false;
await showFolders(true);
await showAccess();
showStatus();
endWait('load');
$('boot').remove();
$('q').focus();
timed('startup until ready', performance.now());
trail('page ready');
if ($('q').value.trim()) runSearch();
await pullIndex();
if (unsaved) pushIndex();
connect();

// Ask the browser to keep the saved index when disk space runs low. Not every browser or mode answers yes; searching works either way.
navigator.storage?.persist?.().then((ok) => { keptStorage = ok; }, () => {});
