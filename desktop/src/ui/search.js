const query = document.getElementById('query');
const list = document.getElementById('list');
let clips = [], selection = 0;

function draw() {
  list.replaceChildren(...clips.map((clip, index) => {
    const row = buildRow(clip, index === selection, index < 10 ? `Ctrl+${(index + 1) % 10}` : '');
    row.onclick = (event) => clipshelf.request('choose', clip.id, event.altKey);
    return row;
  }));
  if (!clips.length) list.append(emptyRow(query.value ? 'No matching clippings' : 'Your clippings will appear here…'));
}

function select(index) {
  selection = Math.max(0, Math.min(index, clips.length - 1));
  [...list.children].forEach((row, at) => { row.ariaSelected = String(at === selection); });
  list.children[selection]?.scrollIntoView({ block: 'nearest' });
}

async function load() {
  const asked = query.value;
  const found = await clipshelf.request('search', asked);
  if (asked !== query.value) return;  // a newer search is on its way
  clips = found;
  selection = Math.max(0, Math.min(selection, clips.length - 1));
  draw();
}

query.oninput = () => { selection = 0; load(); };
clipshelf.onChanged(load);
clipshelf.onOpened(() => { query.value = ''; selection = 0; list.scrollTop = 0; query.focus(); load(); });

window.onkeydown = (event) => {
  if (event.isComposing) return;
  const digit = event.ctrlKey && /^Digit\d$/.test(event.code) ? (Number(event.code.slice(5)) + 9) % 10 : -1;
  if (event.key === 'Escape') clipshelf.request('close');
  else if (event.key === 'ArrowDown') select(selection + 1);
  else if (event.key === 'ArrowUp') select(selection - 1);
  else if (event.key === 'Enter' && clips[selection]) clipshelf.request('choose', clips[selection].id, event.altKey);
  else if (digit >= 0) { if (clips[digit]) clipshelf.request('choose', clips[digit].id, event.altKey); }
  else if (event.ctrlKey && (event.key === 'Backspace' || event.key === 'Delete')) { if (clips[selection]) clipshelf.request('remove', [clips[selection].id]); }
  else return;
  event.preventDefault();
};
load();
