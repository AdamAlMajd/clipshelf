const { app, BrowserWindow, Menu, Tray, clipboard, ClipboardItem, dialog, globalShortcut, ipcMain, nativeImage, screen, shell } = require('electron');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { Store, title, limit } = require('./store');

const LINKEDIN = 'https://www.linkedin.com/in/adamsliprofile/';
// Password managers put one of these next to a secret to keep it out of clipboard histories.
const PRIVATE = ['ExcludeClipboardContentFromMonitorProcessing', 'x-kde-passwordManagerHint', 'org.nspasteboard.ConcealedType'];
const INLINE = 30, PAGE = 50, MENU_MAX = 230, ROWS = 300;

let store, tray, popup, preferences, seen, asking = false;

// MARK: Clipboard

async function readClipboard() {
  for (const format of PRIVATE) if (await clipboard.has(`electron application/osclipboard;format="${format}"`)) return { key: 'private' };
  const text = await clipboard.readText();
  const items = await clipboard.read();
  const get = async (type) => (await items.find((item) => item.types.includes(type))?.getType(type)) ?? null;
  if (text.trim()) return { key: `text:${text}`, content: async () => ({ text, html: await (await get('text/html'))?.text() ?? '', rtf: await (await get('text/rtf'))?.text() ?? '' }) };
  const blob = await get('image/png');
  const image = blob && nativeImage.createFromBuffer(Buffer.from(await blob.arrayBuffer()));
  if (!image || image.isEmpty()) return { key: 'empty' };
  return { key: `image:${crypto.createHash('sha1').update(image.toBitmap()).digest('hex')}`, content: async () => ({ png: image.toPNG() }) };
}

let polling = false;
async function poll() {
  if (polling) return;
  polling = true;
  try {
    const now = await readClipboard();
    if (now.key === seen) return;
    const content = store.settings.recording && await now.content?.();
    seen = now.key;
    if (!content) return;
    guarded(() => store.add(content));
    refresh();
  } catch { /* another app is changing the clipboard right now: the next poll reads it */ } finally { polling = false; }
}

async function choose(id, plainText) {
  const clip = store.get(id);
  if (!clip) return;
  const data = clip.kind === 'image' ? { 'image/png': new Blob([fs.readFileSync(store.imageFile(clip))], { type: 'image/png' }) } : { 'text/plain': clip.text };
  if (!plainText && clip.html) data['text/html'] = clip.html;
  if (!plainText && clip.rtf) data['text/rtf'] = clip.rtf;
  await clipboard.write([new ClipboardItem(data)]);
  seen = (await readClipboard()).key;
  guarded(() => store.touch(id));
  refresh();
}

let reported = false;
function guarded(work) {
  try { work(); } catch (error) {
    if (reported) return;
    reported = true;
    dialog.showErrorBox("Clipshelf couldn't save your history", String(error.message));
  }
}

// MARK: Tray menu

const label = (text) => text.replace(/&/g, '&&');  // a single & marks a menu shortcut letter

function buildMenu() {
  const entry = (clip) => ({ label: label(title(clip)), click: () => choose(clip.id, false) });
  const clips = store.clips.slice(0, Math.min(store.settings.display, MENU_MAX));
  const pages = [];
  for (let start = INLINE; start < clips.length; start += PAGE) {
    const part = clips.slice(start, start + PAGE);
    pages.push({ label: `${start + 1} – ${start + part.length}`, submenu: part.map(entry) });
  }
  const shortcut = store.settings.shortcut?.replace('CommandOrControl', 'Ctrl');
  return Menu.buildFromTemplate([
    { label: `Search Clippings…${shortcut ? `   ${shortcut}` : ''}`, click: showPopup },
    { type: 'separator' },
    ...(clips.length ? clips.slice(0, INLINE).map(entry) : [{ label: 'Your clippings will appear here…', enabled: false }]),
    ...(pages.length ? [{ label: 'More Clippings', submenu: pages }] : []),
    { type: 'separator' },
    { label: 'Record Clipboard History', type: 'checkbox', checked: store.settings.recording, click: () => setSetting('recording', !store.settings.recording) },
    { label: 'Clear Clippings…', enabled: store.clips.length > 0, click: clearAll },
    { label: 'Preferences…', click: showPreferences },
    { type: 'separator' },
    { label: 'Quit Clipshelf', click: () => app.quit() },
  ]);
}

function refresh() {
  tray.setContextMenu(buildMenu());
  tray.setToolTip(store.settings.recording ? 'Clipshelf' : 'Clipshelf (paused)');
  for (const window of [popup, preferences]) if (window && !window.isDestroyed()) window.webContents.send('changed');
}

// MARK: Actions

async function ask(parent, message, button) {
  asking = true;
  const options = { type: 'warning', message, detail: 'This action cannot be undone.', buttons: [button, 'Cancel'], defaultId: 1, cancelId: 1, noLink: true };
  const { response } = await (parent ? dialog.showMessageBox(parent, options) : dialog.showMessageBox(options));
  asking = false;
  return response === 0;
}

async function clearAll() {
  if (await ask(null, 'Delete all recorded clippings?', 'Delete All')) { store.clear(); refresh(); }
}

async function remove(window, ids) {
  if (!ids.length) return;
  const message = ids.length === 1 ? 'Delete the selected clipping?' : `Delete ${ids.length} selected clippings?`;
  if (store.settings.confirmDelete && !(await ask(window, message, 'Delete'))) return;
  store.remove(ids);
  refresh();
}

async function setSetting(key, value) {
  if (key === 'recording') seen = (await readClipboard()).key;  // skip what was copied while paused
  store.set(key, value);
  refresh();
}

async function setRemember(window, value) {
  const count = limit(value);
  if (count < store.clips.length && !(await ask(window, `Keep only the newest ${count} of ${store.clips.length} clippings?`, 'Reduce'))) return;
  store.setRemember(count);
  refresh();
}

/** Returns false when another app already owns the shortcut. */
function setShortcut(shortcut) {
  globalShortcut.unregisterAll();
  if (shortcut) {
    let ok = false;
    try { ok = globalShortcut.register(shortcut, togglePopup); } catch { /* not a valid shortcut */ }
    if (!ok) {
      if (shortcut !== store.settings.shortcut && store.settings.shortcut) globalShortcut.register(store.settings.shortcut, togglePopup);
      return false;
    }
  }
  if (shortcut !== store.settings.shortcut) store.set('shortcut', shortcut);
  return true;
}

// MARK: Start at login

const autostart = () => path.join(process.env.XDG_CONFIG_HOME || path.join(app.getPath('home'), '.config'), 'autostart', 'clipshelf.desktop');

const startsAtLogin = () => (process.platform === 'linux' ? fs.existsSync(autostart()) : app.getLoginItemSettings().openAtLogin);

function setStartAtLogin(on) {
  if (process.platform !== 'linux') return app.setLoginItemSettings({ openAtLogin: on });
  if (!on) return fs.rmSync(autostart(), { force: true });
  fs.mkdirSync(path.dirname(autostart()), { recursive: true });
  const program = (process.env.APPIMAGE || process.execPath).replace(/(["\\`$])/g, '\\$1');
  fs.writeFileSync(autostart(), `[Desktop Entry]\nType=Application\nName=Clipshelf\nExec="${program}"\n`);
}

// MARK: Windows

function createWindow(file, options) {
  const window = new BrowserWindow({
    show: false, autoHideMenuBar: true, icon: path.join(__dirname, '../assets/icon.png'), ...options,
    webPreferences: { preload: path.join(__dirname, 'preload.js'), sandbox: true, contextIsolation: true },
  });
  window.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
  window.webContents.on('will-navigate', (event) => event.preventDefault());
  window.loadFile(path.join(__dirname, 'ui', file));
  return window;
}

function showPopup() {
  const area = screen.getDisplayNearestPoint(screen.getCursorScreenPoint()).workArea;
  const [width, height] = popup.getSize();
  popup.setPosition(Math.round(area.x + (area.width - width) / 2), Math.round(area.y + (area.height - height) / 2));
  popup.webContents.send('opened');
  popup.show();
  popup.focus();
}

function togglePopup() { if (popup.isVisible()) popup.hide(); else showPopup(); }

function showPreferences() {
  if (!preferences || preferences.isDestroyed()) {
    preferences = createWindow('preferences.html', { width: 560, height: 520, resizable: false, title: 'Clipshelf Preferences' });
    preferences.once('ready-to-show', () => preferences.show());
  } else preferences.show();
  preferences.focus();
}

// MARK: Requests from the windows

const rows = (query) => store.search(query).slice(0, ROWS).map((clip) => ({
  id: clip.id, kind: clip.kind, title: title(clip, 300), date: clip.date,
  image: clip.kind === 'image' ? nativeImage.createFromPath(store.imageFile(clip)).resize({ height: 56 }).toDataURL() : null,
}));

const requests = {
  search: (_, query) => rows(String(query)),
  choose: (window, id, plainText) => { window.hide(); return choose(id, plainText); },
  remove: (window, ids) => remove(window, ids),
  close: (window) => window.hide(),
  state: () => ({ ...store.settings, count: store.clips.length, atLogin: startsAtLogin(), version: app.getVersion(), folder: store.dir }),
  recording: (_, on) => setSetting('recording', Boolean(on)),
  confirmDelete: (_, on) => setSetting('confirmDelete', Boolean(on)),
  display: (_, count) => setSetting('display', limit(count)),
  remember: (window, count) => setRemember(window, count),
  atLogin: (_, on) => setStartAtLogin(Boolean(on)),
  shortcut: (_, value) => { const ok = setShortcut(value); refresh(); return ok; },
  clearAll: () => clearAll(),
  showFolder: () => shell.openPath(store.dir),
  linkedin: () => shell.openExternal(LINKEDIN),
};

ipcMain.handle('request', (event, name, ...values) => {
  if (!Object.hasOwn(requests, name)) throw new Error(`Unknown request ${name}`);
  return requests[name](BrowserWindow.fromWebContents(event.sender), ...values);
});

// MARK: Start

if (!app.requestSingleInstanceLock()) app.quit();
else {
  app.on('second-instance', () => showPreferences());
  app.on('window-all-closed', () => {});  // keep running in the tray
  app.on('will-quit', () => globalShortcut.unregisterAll());
  app.whenReady().then(async () => {
    Menu.setApplicationMenu(null);
    store = new Store(path.join(app.getPath('userData'), 'history'));
    seen = (await readClipboard()).key;
    tray = new Tray(path.join(__dirname, '../assets/tray.png'));
    tray.on('click', () => tray.popUpContextMenu());
    popup = createWindow('search.html', { width: 560, height: 480, minWidth: 420, minHeight: 320, frame: false, alwaysOnTop: true, skipTaskbar: true });
    popup.on('blur', () => { if (!asking) popup.hide(); });
    popup.on('close', (event) => { if (!app.quitting) { event.preventDefault(); popup.hide(); } });
    app.on('before-quit', () => { app.quitting = true; });
    refresh();
    setShortcut(store.settings.shortcut);
    setInterval(poll, 400);
    if (!store.settings.welcomed) { store.set('welcomed', true); showPreferences(); }
  });
}

module.exports = { menu: () => buildMenu(), store: () => store, popup: () => popup, preferences: () => preferences };
