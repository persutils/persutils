/**
 * Drops lines that repeat across many pages of one document while sitting at the top or bottom of
 * the page: running headers, footers, banners and legal notices. Digits, case and punctuation are
 * ignored when comparing, so "page 3" and "page 4" count as the same line. The first 5 lines at
 * each edge qualify on their own; a longer wrapped notice is followed up to 15 lines in as long as
 * the lines stay repeated, and a line that is only a piece of a repeated notice (wrapped
 * differently on another page) goes too. Revision and page numbers are read from the full text
 * before this runs.
 * @param {string[]} pages @returns {string[]}
 */
function stripRepeats(pages) {
  const EDGE = 5, REACH = 15;
  const key = (/** @type {string} */ l) => l.toLowerCase().replace(/\d+/g, '#').replace(/[^\p{L}\p{N}#]/gu, '');
  const split = pages.map((t) => t.split('\n'));
  const reach = (/** @type {string[]} */ lines, /** @type {number} */ dir) => {
    const out = [];
    for (let i = dir > 0 ? 0 : lines.length - 1; i >= 0 && i < lines.length && out.length < REACH; i += dir) if (key(lines[i])) out.push(i);
    return out;
  };
  const zones = split.map((lines) => [reach(lines, 1), reach(lines, -1)]);
  /** @type {Map<string, number>} */
  const seen = new Map();
  split.forEach((lines, p) => {
    for (const k of new Set(zones[p].flat().map((i) => key(lines[i])))) seen.set(k, (seen.get(k) || 0) + 1);
  });
  const need = Math.max(2, Math.ceil(pages.length * 0.3));
  /** @param {string[]} lines @param {number[]} order @param {(k: string) => boolean} isRepeat */
  const walk = (lines, order, isRepeat) => {
    /** @type {number[]} */
    const out = [];
    let last = -3;
    for (let n = 0; n < order.length; n++) {
      if (n >= EDGE && n - last > 2) break;
      if (isRepeat(key(lines[order[n]]))) { out.push(order[n]); last = n; }
    }
    return out;
  };
  const exact = (/** @type {string} */ k) => (seen.get(k) || 0) >= need;
  // Pieces of repeated notices, to recognise the same notice wrapped differently on another page.
  const blobs = new Set();
  split.forEach((lines, p) => {
    for (const order of zones[p]) {
      const run = walk(lines, order, exact).sort((a, b) => a - b).map((i) => key(lines[i])).join('');
      if (run.length >= 12 && blobs.size < 20) blobs.add(run);
    }
  });
  const piece = (/** @type {string} */ k) => exact(k) || (k.length >= 12 && [...blobs].some((b) => b.includes(k)));
  return split.map((lines, p) => {
    const drop = new Set(zones[p].flatMap((order) => walk(lines, order, piece)));
    return lines.filter((_, i) => !drop.has(i)).join('\n');
  });
}

/** @param {any[]} items */
function pageText(items) {
  let out = '';
  /** @type {any} */ let prev = null;
  for (const it of items) {
    if (!('str' in it)) continue;
    if (prev && !prev.hasEOL && out && !/\s$/.test(out) && !/^\s/.test(it.str)) {
      const h = Math.hypot(it.transform[2], it.transform[3]) || 10;
      const gap = it.transform[4] - (prev.transform[4] + prev.width);
      if (Math.abs(it.transform[5] - prev.transform[5]) > h / 2 || gap > h * 0.15) out += ' ';
    }
    out += it.str + (it.hasEOL ? '\n' : '');
    prev = it;
  }
  return cleanText(out);
}
