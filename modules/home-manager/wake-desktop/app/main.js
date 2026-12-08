const { app, BrowserWindow, ipcMain, shell } = require("electron");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");

function argValue(flag) {
  for (let i = 0; i < process.argv.length; i++) {
    const a = process.argv[i];
    if (a === flag && i + 1 < process.argv.length) return process.argv[i + 1];
    if (a.startsWith(flag + "=")) return a.slice(flag.length + 1);
  }
  return null;
}

const customUrl = argValue("--url");
const baseUrl = (customUrl || process.env.WAKE_URL || "https://wake.erikfrankling.duckdns.org").replace(/\/$/, "");
const tokenFile = argValue("--token-file") || process.env.WAKE_TOKEN_FILE || "/run/secrets/wake-desktop-token";
const isAgent = process.env.HYPRLAND_AGENT_SEAT === "1" || process.argv.includes("--hyprland-agent-seat");

app.setName("wake-alarm");

let tempUserData = null;
if (isAgent || customUrl) {
  tempUserData = fs.mkdtempSync(path.join(os.tmpdir(), "wake-alarm-"));
  app.setPath("userData", tempUserData);
} else {
  const gotLock = app.requestSingleInstanceLock();
  if (!gotLock) {
    app.quit();
    process.exit(0);
  }
}

function readToken() {
  if (process.env.WAKE_TOKEN) return process.env.WAKE_TOKEN.trim();
  try {
    return fs.readFileSync(tokenFile, "utf8").trim();
  } catch {
    return "";
  }
}

async function apiRequest(method, apiPath, bodyObj, { withToken = true } = {}) {
  const token = readToken();
  const headers = {};
  if (bodyObj !== undefined) headers["Content-Type"] = "application/json";
  if (withToken && token) headers["X-Wake-Desktop-Token"] = token;
  try {
    const res = await fetch(baseUrl + apiPath, {
      method,
      headers,
      body: bodyObj === undefined ? undefined : JSON.stringify(bodyObj),
      signal: AbortSignal.timeout(8000),
    });
    const text = await res.text();
    let data = null;
    try {
      data = text ? JSON.parse(text) : null;
    } catch {
      data = { raw: text };
    }
    return {
      ok: res.ok,
      status: res.status,
      data,
      error: res.ok ? null : (data && data.error) || res.statusText || `HTTP ${res.status}`,
      hasToken: Boolean(token),
      baseUrl,
    };
  } catch (err) {
    return {
      ok: false,
      status: 0,
      data: null,
      error: err && err.message ? err.message : String(err),
      hasToken: Boolean(token),
      baseUrl,
    };
  }
}

let win = null;

function createWindow() {
  win = new BrowserWindow({
    width: 640,
    height: 760,
    minWidth: 420,
    minHeight: 520,
    title: "Wake-up Alarm",
    backgroundColor: "#111318",
    autoHideMenuBar: true,
    webPreferences: {
      preload: path.join(__dirname, "preload.js"),
      contextIsolation: true,
      nodeIntegration: false,
      sandbox: true,
    },
  });
  win.setMenuBarVisibility(false);
  win.loadFile(path.join(__dirname, "index.html"));
  win.on("closed", () => {
    win = null;
  });
}

if (!isAgent && !customUrl) {
  app.on("second-instance", () => {
    if (!win) return;
    if (win.isMinimized()) win.restore();
    win.show();
    win.focus();
  });
}

ipcMain.handle("wake:get-state", () => apiRequest("GET", "/api/state"));
ipcMain.handle("wake:answer", (_e, answer) => apiRequest("POST", "/api/answer", { answer: String(answer ?? "") }));
ipcMain.handle("wake:emergency-off", (_e, phrase) => apiRequest("POST", "/api/emergency-off", { phrase: String(phrase ?? "") }, { withToken: true }));
ipcMain.handle("wake:stop-test", () => apiRequest("POST", "/api/test/stop", {}));
ipcMain.handle("wake:lights-off", () => apiRequest("POST", "/api/lights", { on: false }));
ipcMain.handle("wake:open-web", () => {
  shell.openExternal(baseUrl);
  return { ok: true };
});
ipcMain.on("wake:attention", (_e, title) => {
  if (!win) return;
  if (typeof title === "string" && title) win.setTitle(title);
  if (win.isMinimized()) win.restore();
  win.show();
  win.focus();
});

app.whenReady().then(() => {
  createWindow();
  app.on("activate", () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow();
  });
});

app.on("window-all-closed", () => {
  app.quit();
});

app.on("will-quit", () => {
  if (tempUserData) {
    try {
      fs.rmSync(tempUserData, { recursive: true, force: true });
    } catch {}
  }
});
