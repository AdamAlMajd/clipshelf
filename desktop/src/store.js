// Clipboard history and settings, kept as JSON (plus one PNG per image) in one folder.
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');

const MAX_CLIPS = 9999;
const DEFAULTS = { remember: MAX_CLIPS, display: MAX_CLIPS, recording: true, confirmDelete: true, shortcut: 'CommandOrControl+Shift+V', welcomed: false };

/** Case, accent and Arabic harakat insensitive. */
const fold = (text) => text.normalize('NFKD').replace(/\p{M}/gu, '').toLowerCase();

function writeFile(file, data) {
  fs.writeFileSync(`${file}.tmp`, data, { mode: 0o600 });
  fs.renameSync(`${file}.tmp`, file);
}

function readJSON(file, fallback) {
  let raw;
  try { raw = fs.readFileSync(file, 'utf8'); } catch (error) {
    if (error.code === 'ENOENT') return fallback;
    throw error;
  }
  try { return JSON.parse(raw); } catch {
    fs.renameSync(file, file.replace(/\.json$/, `.unreadable-${Date.now()}.json`));  // never overwrite what can't be read
    return fallback;
  }
}

class Store {
  constructor(dir) {
    this.dir = dir;
    fs.mkdirSync(path.join(dir, 'images'), { recursive: true, mode: 0o700 });
    this.clips = readJSON(this.file('history.json'), []);
    this.settings = { ...DEFAULTS, ...readJSON(this.file('settings.json'), {}) };
  }

  file(name) { return path.join(this.dir, name); }
  imageFile(clip) { return path.join(this.dir, 'images', `${clip.id}.png`); }
  save() { writeFile(this.file('history.json'), JSON.stringify(this.clips)); }

  set(key, value) {
    this.settings[key] = value;
    writeFile(this.file('settings.json'), JSON.stringify(this.settings));
  }

  /** content: { text, html, rtf } or { png }. Returns the clip, or null when there is nothing to keep. */
  add({ text = '', html = '', rtf = '', png = null }) {
    if (!png && !text.trim()) return null;
    const digest = crypto.createHash('sha256').update(png ?? text).digest('hex');
    const known = this.clips.find((clip) => clip.digest === digest);
    const clip = { id: known?.id ?? crypto.randomUUID(), kind: png ? 'image' : 'text', text, html, rtf, digest, date: Date.now() };
    if (png && !known) fs.writeFileSync(this.imageFile(clip), png, { mode: 0o600 });
    this.clips = [clip, ...this.clips.filter((other) => other !== known)];
    this.trim();
    this.save();
    return clip;
  }

  get(id) { return this.clips.find((clip) => clip.id === id); }

  touch(id) {
    const clip = this.get(id);
    this.clips = [clip, ...this.clips.filter((other) => other !== clip)];
    this.save();
  }

  remove(ids) {
    for (const clip of this.clips) if (ids.includes(clip.id)) fs.rmSync(this.imageFile(clip), { force: true });
    this.clips = this.clips.filter((clip) => !ids.includes(clip.id));
    this.save();
  }

  clear() { this.remove(this.clips.map((clip) => clip.id)); }

  trim() {
    for (const clip of this.clips.splice(this.settings.remember)) fs.rmSync(this.imageFile(clip), { force: true });
  }

  setRemember(count) {
    this.set('remember', limit(count));
    this.trim();
    this.save();
  }

  search(query) {
    if (!query) return this.clips.slice(0, this.settings.display);
    const wanted = fold(query);
    return this.clips.filter((clip) => fold(clip.kind === 'image' ? 'image' : clip.text).includes(wanted));
  }
}

const limit = (count) => Math.min(Math.max(Math.trunc(Number(count)) || 1, 1), MAX_CLIPS);

/** One line for menus and rows. Cuts between whole characters, so emoji and Arabic stay intact. */
function title(clip, length = 60) {
  if (clip.kind === 'image') return 'Image';
  const line = clip.text.slice(0, length * 20).trim().replace(/\s+/g, ' ');
  const letters = Array.from(new Intl.Segmenter().segment(line), (part) => part.segment);
  return letters.length > length ? `${letters.slice(0, length).join('')}…` : line;
}

module.exports = { Store, title, limit, MAX_CLIPS };
