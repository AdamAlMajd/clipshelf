const $ = (id) => document.getElementById(id);
const request = clipshelf.request;
let state = {}, clips = [], picked = new Set(), recordingKeys = false;

for (const tab of document.querySelectorAll('nav button')) tab.onclick = () => {
  for (const other of document.querySelectorAll('nav button')) {
    other.ariaSelected = String(other === tab);
    $(other.dataset.tab).hidden = other !== tab;
  }
};

const shown = (shortcut) => shortcut?.replace('CommandOrControl', 'Ctrl') ?? 'Record Shortcut';

async function load() {
  state = await request('state');
  for (const id of ['remember', 'display']) if (document.activeElement !== $(id)) $(id).value = state[id];
  for (const id of ['atLogin', 'recording', 'confirmDelete']) $(id).checked = state[id];
  if (!recordingKeys) $('shortcut').textContent = shown(state.shortcut);
  $('noShortcut').hidden = !state.shortcut;
  $('clearAll').disabled = !state.count;
  $('version').textContent = `Version ${state.version}`;
  clips = await request('search', $('query').value);
  picked = new Set([...picked].filter((id) => clips.some((clip) => clip.id === id)));
  draw();
}

function draw() {
  $('list').replaceChildren(...clips.map((clip) => {
    const row = buildRow(clip, picked.has(clip.id));
    row.onclick = (event) => {
      if (!event.ctrlKey) picked.clear();
      if (!picked.delete(clip.id)) picked.add(clip.id);
      draw();
    };
    return row;
  }));
  if (!clips.length) $('list').append(emptyRow('No clippings'));
  $('remove').disabled = !picked.size;
}

for (const id of ['remember', 'display']) $(id).onchange = async () => { await request(id, $(id).value); $(id).value = (await request('state'))[id]; };
for (const id of ['atLogin', 'recording', 'confirmDelete']) $(id).onchange = () => request(id, $(id).checked).then(load);
$('query').oninput = () => { picked.clear(); load(); };  // never delete rows hidden by the search
$('remove').onclick = () => request('remove', [...picked]);
$('list').onkeydown = (event) => { if (event.key === 'Delete') request('remove', [...picked]); };
$('clearAll').onclick = () => request('clearAll');
$('showFolder').onclick = () => request('showFolder');
$('linkedin').onclick = (event) => { event.preventDefault(); request('linkedin'); };
$('noShortcut').onclick = () => request('shortcut', null).then(load);
$('shortcut').onclick = () => { recordingKeys = true; $('taken').hidden = true; $('shortcut').textContent = 'Type shortcut…'; };
$('shortcut').onblur = () => { recordingKeys = false; load(); };

window.addEventListener('keydown', async (event) => {
  if (!recordingKeys) return;
  event.preventDefault();
  if (event.key === 'Escape') { recordingKeys = false; return load(); }
  const key = event.code.match(/^(?:Key|Digit)(.)$/)?.[1] ?? event.code.match(/^(?:F\d+|Space)$/)?.[0];
  if (!key || !(event.ctrlKey || event.altKey)) return;
  recordingKeys = false;
  const parts = [event.ctrlKey && 'CommandOrControl', event.altKey && 'Alt', event.shiftKey && 'Shift', key];
  $('taken').hidden = await request('shortcut', parts.filter(Boolean).join('+'));
  load();
}, true);

clipshelf.onChanged(load);
load();
