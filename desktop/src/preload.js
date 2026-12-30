const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('clipshelf', {
  request: (name, ...values) => ipcRenderer.invoke('request', name, ...values),
  onChanged: (work) => ipcRenderer.on('changed', () => work()),
  onOpened: (work) => ipcRenderer.on('opened', () => work()),
});
