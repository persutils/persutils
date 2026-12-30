/** @type {typeof import('minisearch').default} */
// @ts-ignore MiniSearch is defined by the library loaded just before this file.
const Index = MiniSearch;

const db = openDb();
const OPTIONS = {
  fields: ['title', 'section', 'text'],
  idField: 'id',
  tokenize: indexTokens,
  processTerm: (/** @type {string} */ t) => t,
  searchOptions: { tokenize: (/** @type {string} */ s) => [s], processTerm: (/** @type {string} */ t) => t },
};
// Bump when an update changes how text is indexed; older saved indexes are then rebuilt.
// 9: the index is saved as typed arrays (see packIndex), which open without parsing; 8 saved it as gzip JSON.
// 8: one index per source folder (kv key "index:<source>"); 7 and older kept a single index for all of them.
const FORMAT = 9;
/** @param {string} path */
const srcOf = (path) => { const i = path.indexOf(':'); return i < 0 ? '' : path.slice(0, i); };
/**
 * Documents changed since the index was last saved, by id. They are noted in the database together with the change, so a
 * window closed before the next save loses nothing: mend indexes them again from their stored text.
 * @typedef {{src: string, pages: number, n: string}} Unsaved
 */
/** @type {Map<number, Unsaved>} */
const unsaved = new Map();
const UNSAVED_KEYS = IDBKeyRange.bound('unsaved:', 'unsaved:\uffff');
let stamp = 0;
/** @param {string} src @param {number} pages @returns {Unsaved} */
const unsavedMark = (src, pages) => ({ src, pages, n: `${Date.now()}-${++stamp}` });
const INDEX_KEYS = IDBKeyRange.bound('index:', 'index:\uffff');
const ARRAYS = /** @type {const} */ (['masks', 'lens', 'ids', 'freqs']);
const TYPES = [Uint8Array, Uint32Array, Uint32Array, Uint16Array];

/** @param {string} s @returns {Promise<ArrayBuffer>} gzip-compressed text */
const gzip = (s) => new Response(new Blob([s]).stream().pipeThrough(new CompressionStream('gzip'))).arrayBuffer();
/** @param {ArrayBuffer|Blob} b @returns {Promise<string>} */
const gunzip = (b) => new Response(new Blob([b]).stream().pipeThrough(new DecompressionStream('gzip'))).text();
/**
 * The fields of one term in a loaded index, turned into maps only when a search or a change first touches the term.
 * Building every map of a big index takes seconds, while a search touches a few terms, so opening does not wait for it.
 */
class LazyTerm extends Map {
  /** @param {PackedIndex} p @param {number} mask fields that have the term @param {number} at first entry in p.lens @param {number} pos first posting */
  constructor(p, mask, at, pos) {
    super();
    /** @type {{p: PackedIndex, mask: number, at: number, pos: number} | null} */
    this.raw = { p, mask, at, pos };
  }
  fill() {
    const r = this.raw;
    if (!r) return;
    this.raw = null;
    let { at, pos } = r;
    for (let f = 0; f < 8; f++) {
      if (!(r.mask & (1 << f))) continue;
      const m = new Map();
      for (const end = pos + r.p.lens[at++]; pos < end; pos++) m.set(r.p.ids[pos], r.p.freqs[pos]);
      super.set(f, m);
    }
  }
  get size() { this.fill(); return super.size; }
  /** @param {any} k */ get(k) { this.fill(); return super.get(k); }
  /** @param {any} k */ has(k) { this.fill(); return super.has(k); }
  /** @param {any} k @param {any} v */ set(k, v) { this.fill(); return super.set(k, v); }
  /** @param {any} k */ delete(k) { this.fill(); return super.delete(k); }
  clear() { this.raw = null; super.clear(); }
  keys() { this.fill(); return super.keys(); }
  values() { this.fill(); return super.values(); }
  entries() { this.fill(); return super.entries(); }
  [Symbol.iterator]() { return this.entries(); }
  /** @param {(v: any, k: any, m: Map<any, any>) => void} fn */ forEach(fn) { this.fill(); super.forEach(fn); }
}

/**
 * A saved index: MiniSearch's own JSON without the terms, which are kept in flat typed arrays instead. For each term
 * in `terms`, `masks` has a bit per field that has it, and `lens` the number of pages for each of those fields; `ids`
 * and `freqs` list those pages (MiniSearch's short ids) and how often the term is on them.
 * @typedef {{meta: any, terms: string[], masks: Uint8Array, lens: Uint32Array, ids: Uint32Array, freqs: Uint16Array}} PackedIndex
 */

/** @param {any} ms MiniSearch @returns {PackedIndex} */
function packIndex(ms) {
  const meta = ms.toJSON.call({ ...ms, _index: [] });
  /** @type {string[]} */
  const terms = [];
  /** @type {number[]} */
  const masks = [], lens = [];
  let total = 0;
  /** @type {[any, number, number][]} what to copy: a field map, or a packed term not yet turned into maps */
  const parts = [];
  for (const [term, data] of ms._index) {
    let mask = 0;
    if (data instanceof LazyTerm && data.raw) {
      const { p, at, pos } = data.raw;
      mask = data.raw.mask;
      let n = 0;
      for (let f = 0, i = at; f < 8; f++) if (mask & (1 << f)) { lens.push(p.lens[i]); n += p.lens[i++]; }
      parts.push([p, pos, n]);
      total += n;
    } else {
      for (const [f, m] of data) { if (!m.size) continue; mask |= 1 << f; lens.push(m.size); parts.push([m, 0, m.size]); total += m.size; }
    }
    if (!mask) continue;
    terms.push(term);
    masks.push(mask);
  }
  const ids = new Uint32Array(total), freqs = new Uint16Array(total);
  let o = 0;
  for (const [src, pos, n] of parts) {
    if (src instanceof Map) for (const [id, fr] of src) { ids[o] = id; freqs[o++] = Math.min(fr, 65535); }
    else { ids.set(src.ids.subarray(pos, pos + n), o); freqs.set(src.freqs.subarray(pos, pos + n), o); o += n; }
  }
  return { meta, terms, masks: Uint8Array.from(masks), lens: Uint32Array.from(lens), ids, freqs };
}

/** @param {PackedIndex} p @returns {any} MiniSearch */
function unpackIndex(p) {
  const ms = /** @type {any} */ (Index.loadJS({ ...p.meta, index: [] }, OPTIONS));
  let at = 0, pos = 0;
  for (let t = 0; t < p.terms.length; t++) {
    const lazy = new LazyTerm(p, p.masks[t], at, pos);
    for (let f = 0; f < 8; f++) if (p.masks[t] & (1 << f)) pos += p.lens[at++];
    ms._index.set(p.terms[t], lazy);
  }
  return ms;
}
