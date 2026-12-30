/**
 * Ranks pages: exact phrase first, then pages with every word, then any word.
 * Within a tier: MiniSearch's score (rare words and title matches count more),
 * nudged up for documents opened often.
 * @param {{q: string, limit?: number, docs?: number[], scoped?: number[]}} a
 */
async function searchPages({ q, limit = 300, docs, scoped }) {
  const allowed = docs && new Set(docs);
  const pq = parseQuery(q);
  if (!pq.slots.length) return { hits: [], pq };
  const last = pq.slots.length - 1;
  const typingLast = !/\s$/.test(q);
  /** @type {Map<number, {id: number, score: number, slots: number, terms: Set<string>, tier: number}>} */
  const acc = new Map();
  pq.slots.forEach((slot, i) => {
    const options = {
      prefix: (/** @type {string} */ term) => i === last && typingLast && term.length >= 3,
      fuzzy: (/** @type {string} */ term) => (/\d/.test(term) ? false : term.length >= 7 ? 2 : term.length >= 5 ? 1 : false),
      boost: { title: 3, section: 2 },
      ...(allowed && { filter: (/** @type {{id: number}} */ r) => allowed.has(Math.floor(r.id / PAGE_ID)) }),
    };
    // A page is in one source only, so the sources' results never overlap.
    const res = [...indexes.values()].flatMap((ms) => ms.search(slot, options));
    for (const r of res) {
      let a = acc.get(r.id);
      if (!a) acc.set(r.id, (a = { id: r.id, score: 0, slots: 0, terms: new Set(), tier: 1 }));
      a.score += r.score;
      a.slots++;
      for (const t of r.terms) a.terms.add(t);
    }
  });
  const n = pq.slots.length;
  // Every document with a match, before the search is narrowed to a folder, for the folder counts.
  const matched = [...new Set([...acc.keys()].map((id) => Math.floor(id / PAGE_ID)))];
  if (scoped) {
    const inFolder = new Set(scoped);
    for (const id of [...acc.keys()]) if (!inFolder.has(Math.floor(id / PAGE_ID))) acc.delete(id);
  }
  const list = [...acc.values()].sort((a, b) => b.slots - a.slots || b.score - a.score);
  const top = list.slice(0, 200);
  const tx1 = await texts(top.map((h) => h.id));
  const literal = n > 1 || pq.phrase !== pq.words[0];
  for (const h of list) {
    const text = tx1.get(h.id);
    h.tier = text !== undefined && literal && fold(text).replace(/\s+/g, ' ').includes(pq.phrase) ? 3 : h.slots === n ? 2 : 1;
    h.score *= 1 + 0.15 * Math.log2(1 + (opens.get(Math.floor(h.id / PAGE_ID)) || 0));
  }
  list.sort((a, b) => b.tier - a.tier || b.score - a.score);
  // Rank whole documents: their best page's match type, then the strength of their best pages
  // together, so a document that covers the subject throughout beats one stray page.
  // Rank whole documents: first by their best match type (exact phrase, all words, some words),
  // then by how many strong pages they have of that type, so a document that covers the subject
  // throughout beats one with a single passing mention.
  /** @type {Map<number, {tier: number, score: number, n: number}>} */
  const man = new Map();
  for (const h of list) {
    const id = Math.floor(h.id / PAGE_ID);
    const m = man.get(id) || { tier: h.tier, score: 0, n: 0 };
    if (h.tier === m.tier && m.n < 5) m.score += h.score / ++m.n;
    man.set(id, m);
  }
  const rank = (/** @type {{id: number}} */ h) => /** @type {{tier: number, score: number}} */ (man.get(Math.floor(h.id / PAGE_ID)));
  list.sort((a, b) => {
    const ma = rank(a), mb = rank(b);
    return mb.tier - ma.tier || mb.score - ma.score || Math.floor(a.id / PAGE_ID) - Math.floor(b.id / PAGE_ID) || b.tier - a.tier || b.score - a.score;
  });
  const hits = list.slice(0, limit).map((h) => ({ id: h.id, tier: h.tier, terms: [...h.terms] }));
  /** @type {Map<number, number>} */
  const perDocument = new Map();
  const want = hits.filter((h) => {
    const m = Math.floor(h.id / PAGE_ID);
    const c = perDocument.get(m) || 0;
    if (perDocument.size >= 40 && !c) return false;
    perDocument.set(m, c + 1);
    return c < 3;
  });
  const missing = want.filter((h) => !tx1.has(h.id)).map((h) => h.id);
  const tx2 = missing.length ? await texts(missing) : new Map();
  /** @type {Record<number, {h: string, hm: number[][], t: string, m: number[][]}>} */
  const snippets = {};
  for (const h of want) snippets[h.id] = snippet(tx1.get(h.id) ?? tx2.get(h.id) ?? '', { ...pq, terms: h.terms });
  return { hits, snippets, pq, total: list.length, matched };
}

/** @param {{q: string, hits: {id: number, terms: string[]}[]}} a */
async function snippetsFor({ q, hits }) {
  const pq = parseQuery(q);
  const t = await texts(hits.map((h) => h.id));
  /** @type {Record<number, {h: string, hm: number[][], t: string, m: number[][]}>} */
  const out = {};
  for (const h of hits) out[h.id] = snippet(t.get(h.id) ?? '', { ...pq, terms: h.terms });
  return out;
}
