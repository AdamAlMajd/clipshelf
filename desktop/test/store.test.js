const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { Store, title } = require('../src/store');

const fresh = () => fs.mkdtempSync(path.join(os.tmpdir(), 'clipshelf-'));

test('every script survives a restart, newest first', () => {
  const dir = fresh();
  const texts = ['السَّلَامُ عَلَيْكُمْ', 'שלום', 'こんにちは', '中文', '한국어', 'हिन्दी', 'ไทย', '👨‍👩‍👧‍👦 🇯🇴', 'مرحبا hello 123', 'a\n\tb'];
  const store = new Store(dir);
  texts.forEach((text) => store.add({ text }));
  assert.deepEqual(new Store(dir).clips.map((clip) => clip.text), texts.toReversed());
});
test('a repeat moves to the top once', () => {
  const store = new Store(fresh());
  ['a', 'b', 'a'].forEach((text) => store.add({ text }));
  assert.deepEqual(store.clips.map((clip) => clip.text), ['a', 'b']);
});
test('blank text is ignored', () => assert.equal(new Store(fresh()).add({ text: ' \n' }), null));
test('search ignores case, accents and harakat', () => {
  const store = new Store(fresh());
  ['Café', 'السَّلَامُ عَلَيْكُمْ', 'other'].forEach((text) => store.add({ text }));
  assert.equal(store.search('CAFE')[0].text, 'Café');
  assert.equal(store.search('السلام').length, 1);
});
test('titles never split a character', () => {
  assert.equal(title({ kind: 'text', text: '👨‍👩‍👧‍👦'.repeat(5) }, 2), '👨‍👩‍👧‍👦'.repeat(2) + '…');
  assert.equal(title({ kind: 'text', text: ' a\n b ' }), 'a b');
});
test('images are stored, trimmed and deleted with their clip', () => {
  const store = new Store(fresh());
  const image = store.add({ png: Buffer.from('fake') });
  assert.ok(fs.existsSync(store.imageFile(image)));
  store.add({ text: 'x' });
  store.setRemember(1);
  assert.equal(store.clips.length, 1);
  assert.ok(!fs.existsSync(store.imageFile(image)));
});
test('an unreadable history is set aside, not overwritten', () => {
  const dir = fresh();
  fs.writeFileSync(path.join(dir, 'history.json'), '{broken');
  new Store(dir).add({ text: 'new' });
  assert.ok(fs.readdirSync(dir).some((name) => name.startsWith('history.unreadable-')));
});
test('files are private to the user', { skip: process.platform === 'win32' }, () => {
  const store = new Store(fresh());
  store.add({ text: 'x' });
  assert.equal(fs.statSync(store.file('history.json')).mode & 0o777, 0o600);
});
test('1000 clips stay fast', () => {
  const store = new Store(fresh());
  const start = Date.now();
  for (let i = 0; i < 1000; i++) store.add({ text: `clip ${i}` });
  assert.ok(Date.now() - start < 10000);
});
