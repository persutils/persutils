let busy = false, again = false, lastRefresh = 0;
async function runSearch(keepId = 0) {
  if (busy) { again = true; return; }
  busy = true;
  const slow = window.setTimeout(showResultsSkeleton, 120);
  do {
    again = false;
    if (scope && !sourceIds().includes(scope.src)) setScope(null);
    const { text: q, filters } = parseFilters($('q').value);
    showChips(filters);
    const t0 = performance.now();
    const byFilter = filters.some((f) => f.key !== 'page');
    const ids = (/** @type {(m: Doc) => boolean} */ keep) => [...documents.values()].filter(keep).map((m) => m.id);
    const r = !q.trim() && filters.length ? filterOnly(filters) : q.trim() ? await call('search', {
      q,
      docs: byFilter ? ids((m) => passes(m, filters)) : undefined,
      scoped: scope ? ids((m) => inScope(m)) : undefined,
    }) : null;
    if (r && filters.some((f) => f.key === 'page')) { r.hits = r.hits.filter((/** @type {Hit} */ h) => pagePasses(pageOf(h.id), filters)); r.total = r.hits.length; }
    if (r) { timed('search', performance.now() - t0); trail(`search, ${r.total} matching pages`); }
    if (again) continue;
    const keep = keepId && r?.hits.findIndex((/** @type {Hit} */ h) => h.id === keepId);
    res = r;
    if (isOpen($('scope-pop'))) fillScope(true);
    if (!keepId) { expanded.clear(); copies.clear(); }
    render(keep && keep > 0 ? keepId : 0);
  } while (again);
  clearTimeout(slow);
  hideResultsSkeleton();
  busy = false;
}

function showResultsSkeleton() {
  const sk = $('results-sk');
  if (!sk.hidden || !$('q').value.trim()) return;
  sk.replaceChildren(...Array.from({ length: 3 }, () => {
    const g = document.createElement('div');
    g.className = 'group';
    g.append(...skLines('w60 lg', 'w30'));
    for (let i = 0; i < 2; i++) {
      const row = document.createElement('div'), txt = document.createElement('div');
      row.className = 'skrow';
      txt.append(...skLines('', 'w80'));
      row.append(...skLines('w100'), txt);
      g.append(row);
    }
    return g;
  }));
  sk.hidden = false;
  $('list').setAttribute('aria-busy', 'true');
}
function hideResultsSkeleton() {
  $('results-sk').hidden = true;
  $('list').removeAttribute('aria-busy');
}

/** @param {boolean} [now] */
function refreshSoon(now = false) {
  if (!$('q').value.trim() || (!now && performance.now() - lastRefresh < 3000)) return;
  lastRefresh = performance.now();
  runSearch(opts[selected]?.hit?.id || -1);
}

/** @param {HTMLElement} el @param {{h: string, hm: number[][], t: string, m: number[][]}|undefined} s */
function fillSnippet(el, s) {
  if (!s) { el.textContent = ''; return; }
  /** @param {HTMLElement} to @param {string} t @param {number[][]} m */
  const put = (to, t, m) => {
    let at = 0;
    for (const [a, b] of m) {
      to.append(t.slice(at, a));
      const mk = document.createElement('mark');
      mk.textContent = t.slice(a, b);
      to.append(mk);
      at = b;
    }
    to.append(t.slice(at));
  };
  if (s.h) {
    const h = document.createElement('strong');
    h.className = 'sh';
    put(h, s.h, s.hm);
    el.append(h);
  }
  const body = document.createElement('span');
  body.className = 'sb';
  put(body, s.t, s.m);
  el.append(body);
}
