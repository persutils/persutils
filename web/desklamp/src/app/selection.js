/** @param {number[]} ids */
async function loadSnippets(ids) {
  const r = res;
  if (!r) return;
  const byHit = new Map(r.hits.map((h) => [h.id, h]));
  const got = await call('snippets', { q: parseFilters($('q').value).text, hits: ids.map((id) => ({ id, terms: byHit.get(id)?.terms || [] })) });
  if (r !== res) return;
  Object.assign(r.snippets, got);
  for (const o of opts) {
    if (o.hit && !got[o.hit.id]) o.el.querySelector('.sn .sk-lines')?.remove();
    if (o.hit && got[o.hit.id]) { const sn = /** @type {HTMLElement} */ (o.el.querySelector('.sn')); sn.replaceChildren(); fillSnippet(sn, got[o.hit.id]); }
  }
}

/** @param {string} key */
function showCopies(key) {
  copies.add(key);
  render(opts[selected]?.hit?.id || 0);
}

/** @param {number} mid */
function expand(mid) {
  expanded.add(mid);
  render(opts[selected]?.hit?.id || 0);
  const inGroup = opts.map((o, i) => (i > 0 && o.hit && documentOf(o.hit.id) === mid ? i : -1)).filter((i) => i >= 0);
  if (inGroup[PAGES_SHOWN] !== undefined) select(inGroup[PAGES_SHOWN]);
}

/** @param {number} i @param {boolean} [quiet] keep the preview if the same page */
function select(i, quiet = false) {
  if (!opts.length) return;
  selected = Math.max(0, Math.min(opts.length - 1, i));
  opts.forEach((o, k) => o.el.setAttribute('aria-selected', String(k === selected)));
  const o = opts[selected];
  $('q').setAttribute('aria-activedescendant', o.el.id);
  o.el.scrollIntoView({ block: 'nearest' });
  if (!quiet || o.hit?.id !== shownId) schedulePreview();
}

/** @param {Hit} h */
async function openHit(h) {
  const m = byId.get(documentOf(h.id));
  if (!m) return;
  trail('open result in a new tab');
  rememberSearch();
  remember2('recentDocs', m.path);
  const f = await fileOf(m);
  if (!f) return;
  const url = URL.createObjectURL(f);
  window.open(`${url}#page=${pageOf(h.id)}`, '_blank');
  setTimeout(() => URL.revokeObjectURL(url), 300000);
  call('opened', { documentId: m.id });
}

/** @param {Hit} h */
function rename(h) {
  trail('edit details');
  const m = byId.get(documentOf(h.id));
  if (!m) return;
  const d = $('edit');
  const f = fixOf(m);
  $('edit-file').textContent = m.path;
  $('edit-title').value = f.title || '';
  $('edit-title').placeholder = m.title || m.name.replace(/\.pdf$/i, '');
  $('edit-rev').value = f.rev || '';
  $('edit-rev').placeholder = m.rev || 'none found';
  $('edit-type').value = f.type || '';
  $('edit-type').placeholder = autoType(m) || 'none found';
  const code = typeOf(m);
  $('edit-typename-wrap').hidden = !code;
  $('edit-typename-code').textContent = code;
  $('edit-typename').value = settings.typeNames[code] || '';
  d.returnValue = '';
  d.onclose = async () => {
    if (d.returnValue !== 'save') return;
    const fix = { title: $('edit-title').value.trim(), rev: $('edit-rev').value.trim(), type: $('edit-type').value.trim().toUpperCase() };
    const type = { code: fix.type || autoType(m), name: $('edit-typename').value.trim() };
    settings = await call('fix', { document: m, fix, typeName: type });
    pushIndex();
    render(h.id);
  };
  d.showModal();
}

const canvas = $('pv-canvas'), markCanvas = $('pv-marks');
/** @type {{path: string, task: any, doc: any}|null} */ let pv = null;
/** @type {any} */ let pvWorker = null;
/** @type {any} */ let renderTask = null;
let pvTimer = 0, pvSeq = 0, shownId = 0;
const schedulePreview = () => { clearTimeout(pvTimer); pvTimer = setTimeout(preview, 100); };

/** @param {string} path */
function locationOf(path) {
  const id = sourceOf(path);
  return [sourceLabel(id), ...path.slice(id ? id.length + 1 : 0).split('/')];
}
