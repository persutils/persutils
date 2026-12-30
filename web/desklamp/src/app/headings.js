/**
 * A friendly name from the first page: the text set clearly larger than the rest (a heading),
 * skipping a short banner above it, else the PDF's own title if it looks like a real one,
 * else '' (the file name is used).
 * @param {any[]} items @param {unknown} meta
 */
function titleOf(items, meta) {
  const runs = items.filter((i) => i.str?.trim()).map((i) => ({ s: i.str.trim(), h: Math.round(Math.hypot(i.transform[2], i.transform[3])) }));
  const sizes = runs.map((r) => r.h).sort((a, b) => a - b);
  const typical = sizes[Math.floor(sizes.length / 10)] || 0; // body text: near the small end
  const groups = [...new Set(sizes)].filter((h) => h > typical * 1.25).sort((a, b) => b - a)
    .map((h) => runs.filter((r) => r.h === h).map((r) => r.s).join(' ').replace(/\s+/g, ' ').trim())
    .filter((t) => /\p{L}{2}/u.test(t) && !/^(confidential|restricted|proprietary)\b/i.test(t) && !NOT_TITLE.test(t));
  const words = (/** @type {string} */ t) => t.split(' ').length;
  const t = groups.length > 1 && words(groups[0]) <= 3 ? groups[1] : groups[0];
  if (t && t.length > 3) return t.slice(0, 120);
  const m = typeof meta === 'string' ? meta.trim() : '';
  return m.length > 3 && !/^(microsoft|untitled)|\.(docx?|pdf|xlsx?)$/i.test(m) && !NOT_TITLE.test(m) && !PATHLIKE.test(m) ? m.slice(0, 120) : '';
}

const TITLE_FIELDS = /\s+(?:[-\u2013\u2014:|,]\s*)?(?:revision|rev\.?|issue|edition|date\s+of\s+(?:issue|revision)|revision\s+date|effective\s+date)\b.*$/i;

/** @param {string} t */
function cleanTitle(t) {
  const c = t.replace(TITLE_FIELDS, '').replace(/[\s\-\u2013\u2014:|,]+$/, '').trim();
  return /\p{L}{2}/u.test(c) && c.length > 3 ? c : '';
}

const NOT_TITLE = /^(?:(?:table\s+of\s+)?contents?|index|list\s+of\s+(?:figures|tables|effective\s+pages)|record\s+of\s+revisions?|revision\s+(?:history|record)|page\s+\d+)\s*$/i;
const PATHLIKE = /^(?:[A-Za-z]:[\\/]|\\\\|\/|~\/)|[\\/][^\\/]+\.\w{2,5}$/;

/**
 * The document's bookmarks as [page, depth, title], in page order (up to 500), leaving out those
 * that are not headings (a bare number, a bracketed label like "[NOTE]").
 * @param {any} doc @returns {Promise<any[][]>}
 */
async function sectionsOf(doc) {
  /** @type {any[][]} */
  const out = [];
  /** @param {any[]} items @param {number} depth */
  const walk = async (items, depth) => {
    for (const it of items || []) {
      if (out.length >= 500) return;
      try {
        const dest = typeof it.dest === 'string' ? await doc.getDestination(it.dest) : it.dest;
        const ref = Array.isArray(dest) ? dest[0] : null;
        const page = ref === null ? 0 : typeof ref === 'number' ? ref + 1 : (await doc.getPageIndex(ref)) + 1;
        const title = String(it.title || '').trim().replace(/\s+/g, ' ');
        if (page && title && !junkHeading(title)) out.push([page, depth, title]);
      } catch { }
      if (depth < 3) await walk(it.items, depth + 1);
    }
  };
  await walk(await doc.getOutline().catch(() => null), 0);
  return out.sort((a, b) => a[0] - b[0]);
}

/** @param {string} t */
const junkHeading = (t) => /^[\d\s.()\-\u2013]*$/.test(t) || /^[[(][^\])]{1,30}[\])]:?$/.test(t) || !/\p{L}/u.test(t);

/** @param {string} text */
function edgeCount(text) {
  const lines = text.split('\n').map((l) => l.trim()).filter(Boolean);
  for (const l of [...lines.slice(-2).reverse(), ...lines.slice(0, 2)]) {
    const m = l.match(/(?:\bpage\s*)?\b(\d{1,4})\s*(?:of|\/)\s*(\d{1,4})$/i);
    if (m && Number(m[1]) >= 1 && Number(m[1]) <= Number(m[2])) return String(Number(m[1]));
  }
  return '';
}

/**
 * Numbered headings on a page ("3.4 Removal") set larger than its body text, as [depth, title].
 * Used for documents without bookmarks. A number set alone on its line ("3.") is joined with the
 * heading text on the next line; other numbers and bracketed labels are left out.
 * @param {any[]} items @returns {[number, string][]}
 */
function headingsOf(items) {
  /** @type {Map<number, {h: number, t: string}>} */
  const lines = new Map();
  /** @type {Map<number, number>} */
  const chars = new Map();
  for (const it of items) {
    if (!it.str?.trim()) continue;
    const h = Math.round(Math.hypot(it.transform[2], it.transform[3]));
    chars.set(h, (chars.get(h) || 0) + it.str.length);
    const y = Math.round(it.transform[5] / 2);
    const l = lines.get(y) || { h: 0, t: '' };
    l.h = Math.max(l.h, h);
    l.t += `${l.t ? ' ' : ''}${it.str.trim()}`;
    lines.set(y, l);
  }
  const body = [...chars].sort((a, b) => b[1] - a[1])[0]?.[0] || 0;
  /** @type {[number, string][]} */
  const out = [];
  const rows = [...lines].sort((a, b) => b[0] - a[0]).map((r) => r[1]).filter((l) => l.h >= body * 1.15);
  for (let i = 0; i < rows.length; i++) {
    let text = rows[i].t;
    if (/^\d{1,2}(?:\.\d{1,2}){0,3}\.?$/.test(text) && rows[i + 1]) text += ` ${rows[++i].t}`;
    const h = headingLine(text);
    if (h) out.push(h);
  }
  return out;
}

/**
 * Reads one line as a heading, as [depth, title]: "3.4 Removal", "3. Removal", or a keyword form
 * such as "Chapter 3: Removal", "Section 2 - Removal", "Appendix B Data". Else null.
 * @param {string} text @returns {[number, string] | null}
 */
function headingLine(text) {
  const t = text.replace(/\s+/g, ' ').trim();
  const title = "(\\p{Lu}[\\p{L}\\p{N} ,&/()'-]{2,80})";
  const num = t.match(new RegExp(`^((\\d{1,2})(\\.\\d{1,2}){0,3})\\.?\\s+${title}$`, 'u'));
  if (num) return [num[1].split('.').length - 1, `${num[1]} ${num[4].trim()}`];
  const word = t.match(new RegExp(`^((?:chapter|section|part|appendix|annex)\\s+(?:\\d{1,2}|[A-Z]|[IVXL]{1,5}))\\s*[:.\\u2013\\u2014-]?\\s*${title}?$`, 'iu'));
  if (word) return [0, `${word[1]}${word[2] ? ` ${word[2].trim()}` : ''}`];
  return null;
}

/** @param {string} text @param {string} file */
function revisionOf(text, file) {
  const code = file.replace(/\.pdf$/i, '').replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  const foot = text.match(new RegExp(`${code}\\s+([A-Z0-9]{1,3})\\s+\\d+\\s*/\\s*\\d+`));
  // Values are capitals/digits only, so "revision is ..." in a sentence is not read as a revision.
  const value = '([A-Z]{1,2}\\d{0,2}|\\d{1,3}(?:\\.\\d{1,2})?)\\b';
  const rev = '(?:[Rr]ev(?:ision)?|REV(?:ISION)?)\\b\\.?';
  const label = text.match(new RegExp(`${rev}\\s*(?:[Nn]o\\.?|[Nn]umber|[Ll]evel|[Ll]etter)?\\s*[:.]?\\s*${value}`)) ||
    text.match(new RegExp(`\\b(?:[Vv]ersion|VERSION|[Ii]ssue|ISSUE|[Ee]dition|EDITION|[Aa]mendment|AMENDMENT)\\s*(?:[Nn]o\\.?|[Nn]umber)?\\s*[:.]?\\s*${value}`));
  return (foot?.[1] || label?.[1] || '').toUpperCase();
}

/** @param {string} text @param {number} pages */
function printedPage(text, pages) {
  const ends = `${text.slice(0, 300)}\n${text.slice(-400)}`;
  for (const m of ends.matchAll(/\b(?:page\s*)?(\d{1,4})\s*(?:of|\/)\s*(\d{1,4})\b/gi)) {
    const x = Number(m[1]), y = Number(m[2]);
    if (x >= 1 && x <= y && Math.abs(y - pages) <= Math.max(5, pages * 0.2)) return `${x} of ${y}`;
  }
  return '';
}

/** @param {string} text */
function bareNumber(text) {
  const lines = text.split('\n').map((l) => l.trim()).filter(Boolean);
  for (const l of [...lines.slice(-2).reverse(), ...lines.slice(0, 2)]) {
    const m = l.match(/^(?:(?:page|pg\.?|p\.?)\s*)?[-\u2013\u2014]?\s*(\d{1,4})\s*[-\u2013\u2014]?$/i);
    if (m && Number(m[1]) > 0) return String(Number(m[1]));
  }
  return '';
}
