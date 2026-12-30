// Builds one list row. Clip text is only ever set as text, never as HTML.
function buildRow(clip, selected, hint) {
  const row = document.createElement('li');
  row.className = 'row';
  row.role = 'option';
  row.ariaSelected = String(selected);
  const body = document.createElement('div');
  body.className = 'body';
  if (clip.image) {
    const image = document.createElement('img');
    image.src = clip.image;
    image.alt = 'Image';
    body.append(image);
  } else {
    const title = document.createElement('div');
    title.className = 'title';
    title.dir = 'auto';
    title.textContent = clip.title;
    body.append(title);
  }
  const date = document.createElement('div');
  date.className = 'date';
  date.textContent = new Date(clip.date).toLocaleString([], { dateStyle: 'medium', timeStyle: 'short' });
  body.append(date);
  row.append(body);
  if (hint) {
    const key = document.createElement('kbd');
    key.textContent = hint;
    row.append(key);
  }
  return row;
}

function emptyRow(text) {
  const row = document.createElement('li');
  row.className = 'empty';
  row.textContent = text;
  return row;
}
