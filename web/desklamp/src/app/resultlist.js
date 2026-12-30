function mixedTiers() {
  const hits = res?.hits;
  return !!hits && hits.some((x) => x.tier !== hits[0].tier);
}

/** @param {Hit} h */
function optEl(h) {
  const el = document.createElement('div');
  el.className = 'opt';
  el.setAttribute('role', 'option');
  el.id = `r${h.id}`;
  const n = pageOf(h.id);
  const m = byId.get(documentOf(h.id));
  const printed = m?.printed?.[n - 1];
  const pg = document.createElement('span');
  pg.className = 'p';
  pg.textContent = `p. ${n}`;
  if (printed && parseInt(printed, 10) !== n) pg.title = `Printed page ${printed}`, pg.textContent += ` (${printed})`;
  const sec = sectionAt(m?.sections, n);
  const section = `${sec ? `${m?.detected ? '≈ ' : ''}${sec}` : ''}${h.tier < (res?.hits[0]?.tier ?? 0) ? `${sec ? ' · ' : ''}${['', 'some words', 'all words'][h.tier]}` : ''}`;
  const sc = document.createElement('span');
  sc.className = 's';
  sc.textContent = section;
  sc.title = section;
  const sn = document.createElement('div');
  sn.className = 'sn';
  fillSnippet(sn, res?.snippets[h.id]);
  if (!res?.snippets[h.id]) { const l = document.createElement('div'); l.className = 'sk-lines'; l.append(...skLines('', 'w80')); sn.append(l); }
  el.append(pg, ...(section ? [sc] : []), sn);
  const i = opts.length;
  opts.push({ el, hit: h });
  el.onclick = () => { askNext(); select(i); $('q').focus(); };
  el.ondblclick = () => openHit(h);
  return el;
}

/** @param {Doc|undefined} m @param {string} [label] */
function groupEl(m, label) {
  const g = document.createElement('div');
  g.className = 'group';
  g.setAttribute('role', 'group');
  if (label) {
    g.classList.add('top');
    const l = document.createElement('div');
    l.className = 'label';
    l.setAttribute('aria-hidden', 'true');
    l.textContent = label;
    g.append(l);
  }
  const head = document.createElement('div');
  head.className = 'gh';
  head.setAttribute('aria-hidden', 'true'); // the group's aria-label carries the same text; a listbox may only hold options
  const h2 = document.createElement('h2');
  h2.textContent = m ? display(m) : 'Document';
  head.append(h2);
  const rev = m && revOf(m);
  if (rev) head.append(Object.assign(document.createElement('span'), { className: 'rev', textContent: `Rev ${rev}` }));
  const spoken = [h2.textContent, rev && `Rev ${rev}`].filter(Boolean).join(', ');
  g.append(head);
  if (m) {
    g.dataset.path = m.path;
    const loc = shownPath(m.path).replace(/\.pdf$/i, '');
    const l = document.createElement('div');
    l.className = 'loc';
    l.setAttribute('aria-hidden', 'true');
    l.textContent = loc;
    l.title = locationOf(m.path).join(' › ');
    g.append(l);
  }
  g.setAttribute('aria-label', [spoken, m && shownPath(m.path).replace(/\.pdf$/i, '')].filter(Boolean).join(', '));
  return g;
}

/** @param {number} [keepId] */
/** @type {'best'|'newest'|'name'} */
let sortBy = (() => { const v = (() => { try { return localStorage.getItem('sortBy'); } catch { return null; } })(); return v === 'newest' || v === 'name' ? v : 'best'; })();

/** @param {Hit[]} hits */
function sorted(hits) {
  if (sortBy === 'best') return hits;
  const first = new Map(); // document -> its pages, in the order they were found
  for (const h of hits) { const id = documentOf(h.id); if (!first.has(id)) first.set(id, []); first.get(id).push(h); }
  const doc = (/** @type {number} */ id) => byId.get(id);
  const ids = [...first.keys()].sort(sortBy === 'newest'
    ? (x, y) => (doc(y)?.modified || 0) - (doc(x)?.modified || 0)
    : (x, y) => {
      const dx = doc(x), dy = doc(y);
      return (dx ? display(dx) : '').localeCompare(dy ? display(dy) : '', undefined, { numeric: true, sensitivity: 'base' });
    });
  return ids.flatMap((id) => first.get(id));
}

function render(keepId = 0) {
  renderStart();
  const box = $('results');
  box.replaceChildren();
  box.dataset.q = res ? $('q').value : '';
  opts = [];
  $('q').setAttribute('aria-expanded', String(!!res?.hits.length));
  $('empty').textContent = res && !res.hits.length ? `No results for “${$('q').value.trim()}”${scope ? ` in ${scopeName()}` : ''}.` : '';
  renderTips();
  $('sortbar').hidden = !res?.hits.length;
  $('sort').value = sortBy;
  if (!res?.hits.length) { selected = 0; $('types').replaceChildren(); showStatus(); preview(); return; }
  const hits = sorted(typeButtons(res.hits));
  /** @type {Map<number, Hit[]>} */
  const groups = new Map();
  for (const h of hits) {
    const id = documentOf(h.id);
    if (!groups.has(id)) groups.set(id, []);
    groups.get(id)?.push(h);
  }
  const top = hits[0];
  const tg = groupEl(byId.get(documentOf(top.id)), sortBy === 'best' ? 'Top Hit' : sortBy === 'newest' ? 'Newest' : 'First by name');
  tg.append(optEl(top));
  box.append(tg);
  /** @type {number[]} */
  const need = res.snippets[top.id] ? [] : [top.id];
  // Copies of one document (same file name in another folder or revision) are folded under the first one found.
  /** @type {Map<string, number[]>} */
  const byKey = new Map([[copyKey(byId.get(documentOf(top.id)) || /** @type {Doc} */ ({ name: '' })), [documentOf(top.id)]]]);
  for (const mid of groups.keys()) {
    const k = copyKey(byId.get(mid) || /** @type {Doc} */ ({ name: '' }));
    const list = byKey.get(k);
    if (!list) byKey.set(k, [mid]); else if (!list.includes(mid)) list.push(mid);
  }
  /** @param {number} mid @param {Hit[]} rest @param {HTMLElement} g */
  const addPages = (mid, rest, g) => {
    const all = expanded.has(mid);
    for (const h of all ? rest : rest.slice(0, PAGES_SHOWN)) {
      g.append(optEl(h));
      if (!res?.snippets[h.id]) need.push(h.id);
    }
    if (rest.length > PAGES_SHOWN && !all) {
      const more = document.createElement('div');
      more.className = 'opt more';
      more.setAttribute('role', 'option');
      more.id = `m${mid}`;
      more.textContent = `Show ${rest.length - PAGES_SHOWN} more pages`;
      const i = opts.length;
      opts.push({ el: more, more: mid });
      more.onclick = () => { select(i); expand(mid); $('q').focus(); };
      g.append(more);
    }
  };
  /** @param {string} key @param {HTMLElement} g */
  const addCopies = (key, g) => {
    const others = (byKey.get(key) || []).slice(1);
    if (!others.length || copies.has(key)) return;
    const el = document.createElement('div');
    el.className = 'opt also';
    el.setAttribute('role', 'option');
    el.id = `c${others[0]}`;
    const where = others.map((o) => {
      const d = byId.get(o);
      return d ? [locationOf(d.path).slice(0, -1).join(' › '), revOf(d) && `Rev ${revOf(d)}`].filter(Boolean).join(' · ') : '';
    }).join('; ');
    const pages = others.reduce((n, o) => n + (groups.get(o)?.length || 0), 0);
    el.textContent = `Also in ${where} (${pages} matching page${pages === 1 ? '' : 's'})`;
    const i = opts.length;
    opts.push({ el, copies: key });
    el.onclick = () => { select(i); showCopies(key); $('q').focus(); };
    g.append(el);
  };
  const topKey = copyKey(byId.get(documentOf(top.id)) || /** @type {Doc} */ ({ name: '' }));
  let topLine = true;
  let shown = 0;
  for (const [mid, hs] of groups) {
    const d = byId.get(mid);
    const key = d ? copyKey(d) : '';
    const list = byKey.get(key) || [mid];
    if (list[0] !== mid && !copies.has(key)) continue;
    const rest = hs.filter((h) => h !== top);
    if (!rest.length) continue;
    if (++shown > 40) break;
    const g = groupEl(d);
    addPages(mid, rest, g);
    if (list[0] === mid) { addCopies(key, g); if (key === topKey) topLine = false; }
    box.append(g);
  }
  if (topLine && byKey.get(topKey)) addCopies(topKey, tg);
  if (need.length) loadSnippets(need);
  const k = keepId ? opts.findIndex((o) => o.hit?.id === keepId) : -1;
  select(k >= 0 ? k : 0, k >= 0);
  showStatus();
}

/** @param {Hit[]} hits */
function typeButtons(hits) {
  /** @type {Map<string, Set<number>>} */
  const types = new Map();
  for (const h of hits) {
    const m = byId.get(documentOf(h.id));
    const t = m ? typeOf(m) : '';
    if (!types.has(t)) types.set(t, new Set());
    types.get(t)?.add(documentOf(h.id));
  }
  if (!types.has(typeFilter)) typeFilter = '*';
  const bar = $('types');
  bar.replaceChildren();
  if (types.size > 1) {
    const all = new Set(hits.map((h) => documentOf(h.id))).size;
    for (const [t, n] of [['*', all], ...[...types].sort((a, b) => b[1].size - a[1].size).map(([t, ms]) => [t, ms.size])]) {
      const b = document.createElement('button');
      b.textContent = `${t === '*' ? 'All' : t ? typeName(String(t)) : 'Other'} ${n}`;
      b.setAttribute('aria-pressed', String(t === typeFilter));
      b.dataset.type = String(t);
      b.onclick = () => { typeFilter = String(t); render(); $('q').focus(); };
      bar.append(b);
    }
  }
  return typeFilter === '*' ? hits : hits.filter((h) => { const m = byId.get(documentOf(h.id)); return (m ? typeOf(m) : '') === typeFilter; });
}
