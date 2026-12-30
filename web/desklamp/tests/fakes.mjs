// Stand-ins for what the browser asks a person to pick: the documents folder and the index file.
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { basename, join } from 'node:path';

/** Without index file pickers the welcome screen closes once a documents folder is chosen; index file tests add their own. */
export function noIndexFile() {
  for (const k of ['showOpenFilePicker', 'showSaveFilePicker']) { delete Object.getPrototypeOf(window)[k]; delete window[k]; }
}

/** Reads a folder from disk as nested base64 files, for the stand-in folder picker. @param {string} folder @returns {any} */
export function readTree(folder) {
  const out = { name: basename(folder), files: {}, dirs: {} };
  for (const e of readdirSync(folder, { withFileTypes: true })) {
    const p = join(folder, e.name);
    if (e.isDirectory()) out.dirs[e.name] = readTree(p);
    else out.files[e.name] = { b64: readFileSync(p).toString('base64'), t: statSync(p).mtimeMs };
  }
  return out;
}

/**
 * Stands in for the documents folder picker: serves a folder tree held in memory. window.setTree replaces the
 * tree, as if documents were changed on disk. @param {any} tree
 */
export function fakeDiskFolder(tree) {
  const bytes = (b) => Uint8Array.from(atob(b), (c) => c.charCodeAt(0));
  // fail: 'open' for a locked file, 'read' for one that is listed but can't be read (online only while offline).
  const open = (f, n) => {
    if (f.fail === 'open') throw new DOMException('locked', 'NotReadableError');
    const file = new File([bytes(f.b64)], n, { lastModified: f.t });
    if (f.fail === 'read') file.arrayBuffer = async () => { throw new DOMException('offline', 'NotReadableError'); };
    return file;
  };
  const make = (get) => {
    const dir = {
      kind: 'directory', get name() { return get().name; },
      queryPermission: async () => 'granted', requestPermission: async () => 'granted', isSameEntry: async (o) => o === dir,
      getFileHandle: async (n) => {
        const f = get().files[n];
        if (!f) throw new DOMException('missing', 'NotFoundError');
        return { kind: 'file', name: n, getFile: async () => open(f, n) };
      },
      getDirectoryHandle: async (n) => {
        if (!get().dirs[n]) throw new DOMException('missing', 'NotFoundError');
        return make(() => get().dirs[n]);
      },
      values: async function* () {
        if (get().fail) throw new DOMException('locked', 'NotReadableError');
        for (const [n, f] of Object.entries(get().files)) yield { kind: 'file', name: n, getFile: async () => open(f, n) };
        for (const n of Object.keys(get().dirs)) yield make(() => get().dirs[n]);
      },
      entries: async function* () { for await (const h of dir.values()) yield [h.name, h]; },
    };
    return dir;
  };
  let current = tree;
  window.setTree = (t) => { current = t; };
  const root = make(() => current);
  window.showDirectoryPicker = async () => root;
}

/**
 * Stands in for the index file pickers: one file held in memory. window.indexData holds its base64 bytes and modified
 * time, and window.setIndexFile replaces it, as if another PC saved it. @param {{b64: string, t: number}|null} seed
 */
export function fakeIndexFile(seed) {
  window.indexData = seed;
  window.setIndexFile = (d) => { window.indexData = d; };
  const bytes = (b) => Uint8Array.from(atob(b), (c) => c.charCodeAt(0));
  const file = {
    kind: 'file', name: 'DeskLamp index.dlx',
    queryPermission: async () => 'granted', requestPermission: async () => 'granted', isSameEntry: async (o) => o === file,
    getFile: async () => new File(window.indexData ? [bytes(window.indexData.b64)] : [], 'DeskLamp index.dlx', { lastModified: window.indexData?.t ?? 0 }),
    createWritable: async () => {
      const parts = [];
      return {
        write: async (d) => { parts.push(d); },
        close: async () => {
          const u8 = new Uint8Array(await new Blob(parts).arrayBuffer());
          let s = '';
          for (let i = 0; i < u8.length; i += 0x8000) s += String.fromCharCode(...u8.subarray(i, i + 0x8000));
          window.indexData = { b64: btoa(s), t: Math.max(Date.now(), (window.indexData?.t ?? 0) + 1) };
        },
      };
    },
  };
  window.pickerOptions = [];
  window.showSaveFilePicker = async (o) => { window.pickerOptions.push(o); return file; };
  window.showOpenFilePicker = async (o) => { window.pickerOptions.push(o); return [file]; };
}
