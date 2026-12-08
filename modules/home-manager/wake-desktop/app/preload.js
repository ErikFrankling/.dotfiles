const { contextBridge, ipcRenderer } = require("electron");

contextBridge.exposeInMainWorld("wakeApi", {
  getState: () => ipcRenderer.invoke("wake:get-state"),
  answer: (value) => ipcRenderer.invoke("wake:answer", value),
  emergencyOff: (phrase) => ipcRenderer.invoke("wake:emergency-off", phrase),
  stopTest: () => ipcRenderer.invoke("wake:stop-test"),
  lightsOff: () => ipcRenderer.invoke("wake:lights-off"),
  openWeb: () => ipcRenderer.invoke("wake:open-web"),
  attention: (title) => ipcRenderer.send("wake:attention", title),
});
