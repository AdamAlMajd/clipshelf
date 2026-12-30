// End-to-end test for Linux: real clipboard (xclip), real key presses (xdotool), real windows.
// Run it with test/linux.sh, which uses a private display so your own clipboard is never touched.
const { app, clipboard } = require('electron');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');

const shots = process.env.SHOTS;
app.setPath('userData', fs.mkdtempSync('/tmp/clipshelf-app-'));
app.setVersion?.('1.0.0');
const clipshelf = require('../src/main.js');

let failures = 0;
const check = (ok, name) => { console.log(ok ? '  ok   ' : '  FAIL ', name); if (!ok) failures++; };
const sleep = (ms) => new Promise((done) => setTimeout(done, ms));
async function until(condition, ms = 6000) {
  for (const end = Date.now() + ms; Date.now() < end; await sleep(50)) if (await condition()) return true;
  return false;
}
const keys = async (...args) => { spawnSync('xdotool', args); await sleep(250); };
const copy = (input, type) => spawnSync('xclip', ['-selection', 'clipboard', ...(type ? ['-t', type] : [])], { input, stdio: ['pipe', 'ignore', 'ignore'] });
const read = async (type) => { for (const item of await clipboard.read()) if (item.types.includes(type)) return item.getType(type); };
const html = async () => (await (await read('text/html'))?.text()) ?? '';
const inPage = (window, code) => window.webContents.executeJavaScript(code);
const shot = async (window, name) => { if (shots) fs.writeFileSync(path.join(shots, name), (await window.webContents.capturePage()).toPNG()); };

app.whenReady().then(async () => {
  await until(() => clipshelf.preferences()?.isVisible());
  const store = clipshelf.store(), popup = clipshelf.popup(), prefs = clipshelf.preferences();
  const texts = () => store.clips.map((clip) => clip.text);
  const top = (text) => until(() => store.clips[0]?.text === text);
  check(prefs.isVisible(), 'first launch opens Preferences');

  for (const text of ['one', 'two & three', 'func main() {}', '👋 こんにちは 中文', 'السَّلَامُ عَلَيْكُمْ مرحبا']) { copy(text); check(await top(text), `another app copies: ${text}`); }
  copy('secret', 'x-kde-passwordManagerHint'); await sleep(900);
  check(!texts().includes('secret') && store.clips.length === 5, 'password manager entry skipped');
  copy('<b>bold</b>', 'text/html'); await sleep(900);
  copy('one'); await top('one');
  check(store.clips.length === 5, 'repeat moves to top, no duplicate');

  await keys('key', 'ctrl+shift+v');
  check(await until(() => popup.isVisible()), 'Ctrl+Shift+V opens search');
  await until(() => popup.isFocused());
  await sleep(400); await shot(popup, 'search.png');
  await keys('type', 'main');
  check(await until(() => inPage(popup, 'list.children.length === 1 && list.innerText.includes("main")')), 'typing filters');
  await keys('key', 'Return');
  check(await until(() => !popup.isVisible()) && (await clipboard.readText()) === 'func main() {}', 'Enter copies and closes');
  check(store.clips[0].text === 'func main() {}' && store.clips.length === 5, 'chosen clip moves to top');

  const open = async () => { await keys('key', 'ctrl+shift+v'); await until(() => popup.isFocused()); await sleep(400); };
  await open(); const third = store.clips[2].text; await keys('key', 'ctrl+3'); await sleep(300);
  check((await clipboard.readText()) === third, 'Ctrl+3 copies third');
  await open(); const second = store.clips[1].text; await keys('key', 'Down'); await keys('key', 'Return'); await sleep(300);
  check((await clipboard.readText()) === second, 'Down, Enter copies second');
  await open(); await inPage(popup, 'query.value = "السلام"; query.oninput()'); await sleep(300); await keys('key', 'Return'); await sleep(300);
  check((await clipboard.readText()).startsWith('السَّلَامُ'), 'Arabic search ignores harakat');
  await open(); await keys('key', 'Escape'); check(await until(() => !popup.isVisible()), 'Esc closes');

  store.set('confirmDelete', false);
  await open(); await keys('key', 'ctrl+BackSpace'); check(await until(() => store.clips.length === 4), 'Ctrl+Backspace deletes'); await keys('key', 'Escape');

  store.add({ text: 'rich', html: '<b>rich</b>' });
  await open(); await until(() => inPage(popup, 'list.innerText.includes("rich")')); await keys('key', 'Return'); await sleep(300);
  check((await html()).includes('<b>rich</b>'), 'formatting kept');
  await open(); await keys('key', 'alt+Return'); await sleep(300);
  check((await clipboard.readText()) === 'rich' && !(await html()).includes('<b>'), 'Alt+Enter gives plain text');

  copy(fs.readFileSync(path.join(__dirname, '../assets/tray.png')), 'image/png');
  check(await until(() => store.clips[0].kind === 'image'), 'image recorded');
  const image = store.clips[0]; copy('after image'); await top('after image');
  clipshelf.menu().items.find((item) => item.label === 'Image').click(); await sleep(400);
  check((await read('image/png'))?.size > 0 && store.clips[0].id === image.id, 'image restored from tray menu');

  const item = (label) => clipshelf.menu().items.find((entry) => entry.label.startsWith(label));
  check(Boolean(item('two && three')), 'tray menu escapes &');
  item('Record').click(); await sleep(300); copy('while paused'); await sleep(900);
  check(!texts().includes('while paused'), 'pause stops recording');
  item('Record').click(); await sleep(900); check(!texts().includes('while paused'), 'resume skips what was copied while paused');
  copy('resumed'); check(await top('resumed'), 'resume records');

  const set = (id, value) => inPage(prefs, `$("${id}").value = "${value}"; $("${id}").onchange()`);
  const press = (id) => inPage(prefs, `$("${id}").click()`);
  await set('display', 2); check(store.settings.display === 2 && store.search('').length === 2, 'Display limit'); await set('display', 9999);
  await press('atLogin'); const auto = path.join(process.env.HOME, '.config/autostart/clipshelf.desktop');
  check(await until(() => fs.existsSync(auto)), 'start at login on'); await press('atLogin'); check(await until(() => !fs.existsSync(auto)), 'start at login off');
  prefs.show(); prefs.focus(); await sleep(500);
  await inPage(prefs, '$("shortcut").focus(); $("shortcut").click()'); await keys('key', 'ctrl+alt+h');
  check(await until(() => store.settings.shortcut === 'CommandOrControl+Alt+H'), 'new shortcut saved');
  await shot(prefs, 'preferences.png');
  await keys('key', 'ctrl+alt+h'); check(await until(() => popup.isVisible()), 'new shortcut works'); await keys('key', 'Escape');
  await inPage(prefs, 'document.querySelector("[data-tab=clips]").click()'); await sleep(300); await shot(prefs, 'clips.png');
  const count = store.clips.length; await inPage(prefs, 'list.children[0].click(); $("remove").click()');
  check(await until(() => store.clips.length === count - 1), 'select and Delete');
  await inPage(prefs, 'document.querySelector("[data-tab=about]").click()'); await sleep(500); await shot(prefs, 'about.png');
  check(await inPage(prefs, '$("about").innerText.includes("Made with ❤️ by Adam AlMajd\\nPart of Lil Insaan Initiative")'), 'signature');
  store.clear(); check(clipshelf.menu().items.some((entry) => entry.label.startsWith('Your clippings')), 'empty history message');

  console.log(failures ? `${failures} FAILED` : 'ALL APP TESTS PASSED');
  app.exit(failures ? 1 : 0);
}).catch((error) => { console.error(error); app.exit(1); });
setTimeout(() => { console.log('TIMED OUT'); app.exit(1); }, 120000);
