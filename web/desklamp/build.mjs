import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';

const APP = ['core', 'access', 'folders', 'check', 'reading', 'headings', 'repeats', 'filters', 'results', 'resultlist', 'selection', 'recents', 'scope', 'sources', 'progress', 'indexfile', 'settings', 'start'];
const WORKER = ['pack', 'state', 'rank', 'handlers'];

const file = (path, encoding = 'utf8') => readFileSync(new URL(path, import.meta.url), encoding);
const library = (path) => file(`node_modules/${path}`).replace(/\/\/# sourceMappingURL=\S*\s*$/, '');
const decoder = (name) => file(`node_modules/pdfjs-dist/wasm/${name}.wasm`, 'base64');
const join = (folder, names) => names.map((name) => file(`src/${folder}/${name}.js`)).join('\n');
// A page opened from a file can only start classic workers, so the export at the end of each library is removed.
const withoutExport = (code, name) => {
  const out = code.replace(/export\s*\{[^}]*\};?\s*$/, '');
  if (out === code || /\bimport\.meta\b|^\s*(import|export)\s/m.test(out)) throw new Error(`${name} still has module syntax`);
  return out;
};

const licences = ['pdfjs-dist/LICENSE', 'minisearch/LICENSE.txt', ...['OPENJPEG', 'PDFJS_OPENJPEG', 'JBIG2', 'PDFJS_JBIG2'].map((name) => `pdfjs-dist/wasm/LICENSE_${name}`)];
const parts = {
  VERSION: process.env.VERSION || 'dev',
  STYLES: file('src/styles.css'),
  LICENCES: licences.map((path) => `${path}\n\n${file(`node_modules/${path}`)}`).join('\n\n'),
  PDFJS: library('pdfjs-dist/build/pdf.min.mjs'),
  PDFJS_WORKER: withoutExport(library('pdfjs-dist/build/pdf.worker.min.mjs').replaceAll('import.meta.url', 'self.location.href'), 'PDF.js'),
  OPENJPEG: decoder('openjpeg'),
  JBIG2: decoder('jbig2'),
  INDEX_WORKER: [withoutExport(library('minisearch/dist/es/index.js'), 'MiniSearch'), file('src/search.js'), join('worker', WORKER)].join('\n'),
  SEARCH: file('src/search.js'),
  DEBUG: file('src/debug.js'),
  APP: join('app', APP),
};

let page = file('src/index.html');
for (const [name, text] of Object.entries(parts)) {
  const mark = `/*${name}*/`;
  if (page.split(mark).length !== 2) throw new Error(`expected one ${mark}`);
  if (/<\/script|<!--/i.test(text)) throw new Error(`${name} contains text that would break the page`);
  page = page.split(mark).join(text);
}
mkdirSync(new URL('dist/', import.meta.url), { recursive: true });
writeFileSync(new URL('dist/DeskLamp.html', import.meta.url), page);
