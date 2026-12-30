const keepFolders = () => { scheduleSettings(); return kvPut('folders', Object.fromEntries(folders)); };

/** @param {string[]} ids @param {Record<string, string[]>} [exclude] @param {Record<string, string[]>} [merged] */
async function setSources(ids, exclude = settings.exclude, merged = settings.merged) {
  settings = await call('setSources', { sources: ids, exclude, merged });
  showFolders(true);
  pushIndex();
}

/** @param {Folder} h @param {string} [id] */
async function useFolder(h, id) {
  if (id === undefined) {
    for (const [k, f] of folders) if (await f.isSameEntry(h)) id = k;
  }
  if (id === undefined) {
    // A source from a loaded index file that has no folder on this PC yet: the one with this name, or the first one.
    const missing = sourceIds().filter((k) => !folders.has(k));
    id = missing.find((k) => k === h.name) ?? (folders.size ? undefined : missing[0]);
  }
  if (id === undefined && folders.size && (await overlap(h))) return;
  if (id === undefined) {
    if (!settings.sources && !folders.size) id = '';
    else {
      const base = h.name.replace(/[:/\\]/g, '').trim() || 'Folder';
      let n = 1;
      while (sourceIds().includes(n > 1 ? `${base} ${n}` : base)) n++;
      id = n > 1 ? `${base} ${n}` : base;
    }
  }
  trail('documents folder chosen');
  folders.set(id, h);
  await keepFolders();
  showSetup();
  if ((!sourceIds().includes(id) || !settings.sources)) await setSources([...new Set([...sourceIds(), id])]);
  else showFolders(true);
  await connect(id);
}

/** @param {Folder} h @returns {Promise<{children: [string, string][], inside: [string, string]|null}>} ids with their path inside h */
async function relate(h) {
  /** @type {[string, string][]} */ const children = [];
  /** @type {[string, string]|null} */ let inside = null;
  for (const [k, f] of folders) {
    if (!sourceIds().includes(k)) continue;
    try {
      const down = await /** @type {any} */ (h).resolve?.(f);
      if (down?.length) { children.push([k, `${down.join('/')}/`]); continue; }
      const up = await /** @type {any} */ (f).resolve?.(h);
      if (up?.length) inside = [k, `${up.join('/')}/`];
    } catch { /* a folder that can't be compared is treated as separate */ }
  }
  return { children, inside };
}

/** @param {Folder} h @returns {Promise<boolean>} whether handled */
async function overlap(h) {
  const { children, inside } = await relate(h);
  if (inside) {
    const [k, prefix] = inside;
    const was = settings.exclude?.[k] || [];
    if (was.some((p) => prefix.startsWith(p) || p.startsWith(prefix))) {
      await setSources(sourceIds(), { ...settings.exclude, [k]: was.filter((p) => !(prefix.startsWith(p) || p.startsWith(prefix))) });
      sourcesNote(`"${h.name}" is inside "${sourceLabel(k)}" and is included again.`);
      if (!reading) await connect(k);
    } else sourcesNote(`"${h.name}" is already included in "${sourceLabel(k)}".`);
    return true;
  }
  if (!children.length) return false;
  const base = h.name.replace(/[:/\\]/g, '').trim() || 'Folder';
  const taken = sourceIds().filter((k) => !children.some(([c]) => c === k));
  let n = 1;
  while (taken.includes(n > 1 ? `${base} ${n}` : base)) n++;
  sourcesNote(`"${h.name}" now includes ${children.map(([k]) => `"${sourceLabel(k)}"`).join(', ')}. Documents already read are kept.`);
  await mergeFolders(h, n > 1 ? `${base} ${n}` : base, children);
  return true;
}

/** @param {Folder} h @param {string} id @param {[string, string][]} children source ids with their path inside h */
async function mergeFolders(h, id, children) {
  trail('documents folders merged');
  gen++;
  reading = null;
  const rest = (/** @type {string} */ k, /** @type {string} */ path) => (k ? path.slice(k.length + 1) : path);
  const moves = [...documents.values()].flatMap((m) => {
    const c = children.find(([k]) => sourceOf(m.path) === k);
    return c ? [{ document: m, path: inSource(id, c[1] + rest(c[0], m.path)) }] : [];
  });
  setWait('update', 'Merging folders into the index…', undefined, { quick: true });
  const moved = await call('moveDocuments', { moves }).finally(() => endWait('update'));
  moves.forEach((mv, i) => { documents.delete(mv.document.path); remember(moved[i]); });
  for (const [k] of children) {
    for (const path of files.keys()) if (sourceOf(path) === k) files.delete(path);
    folders.delete(k);
  }
  folders.set(id, h);
  await keepFolders();
  const exclude = { ...settings.exclude }, merged = { ...settings.merged };
  const left = children.flatMap(([k, prefix]) => (settings.exclude?.[k] || []).map((x) => prefix + x));
  for (const [k] of children) { delete exclude[k]; delete merged[k]; listings.delete(k); }
  exclude[id] = left;
  merged[id] = children.map(([, prefix]) => prefix);
  const first = Math.min(...children.map(([k]) => sourceIds().indexOf(k)));
  const next = sourceIds().filter((k) => !children.some(([c]) => c === k));
  next.splice(Math.min(first, next.length), 0, id);
  await saveIndex();
  await setSources(next, exclude, merged);
  refreshSoon(true);
  await connect(id);
}

/** @param {string} id */
async function removeSource(id) {
  trail('documents folder removed');
  gen++;
  reading = null;
  const gone = [...documents.values()].filter((m) => sourceOf(m.path) === id);
  for (const [i, m] of gone.entries()) {
    setWait('update', `Removing documents from the index: ${i + 1} of ${gone.length}`, i / gone.length, { quick: true });
    await call('remove', { document: m });
    documents.delete(m.path);
    byId.delete(m.id);
  }
  endWait('update');
  for (const list of [files, notOpened]) for (const path of list.keys()) if (sourceOf(path) === id) list.delete(path);
  folders.delete(id);
  await keepFolders();
  await saveIndex();
  const exclude = { ...settings.exclude }, merged = { ...settings.merged };
  delete exclude[id]; delete merged[id];
  listings.delete(id);
  await setSources(sourceIds().filter((k) => k !== id), exclude, merged);
  res = null;
  showStatus();
  refreshSoon(true);
}
