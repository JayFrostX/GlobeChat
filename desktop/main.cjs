const { app, BrowserWindow, shell, session, desktopCapturer } = require('electron');

const APP_URL = 'https://jayfrostx.github.io/GlobeChat/';
const APP_ORIGIN = new URL(APP_URL).origin;
const APP_ID = 'com.globechat.desktop';

let mainWindow;

app.setAppUserModelId(APP_ID);

function isTrustedAppUrl(value) {
  try {
    const url = new URL(value);
    return url.origin === APP_ORIGIN && url.protocol === 'https:';
  } catch {
    return false;
  }
}

function openExternal(value) {
  try {
    const url = new URL(value);
    if (url.protocol === 'https:' || url.protocol === 'mailto:') {
      shell.openExternal(url.href);
    }
  } catch {
    // Ignore malformed or unsupported URLs.
  }
}

function configurePermissions() {
  const ses = session.defaultSession;
  ses.setPermissionRequestHandler((webContents, permission, callback, details) => {
    const requestingUrl = details.requestingUrl || webContents.getURL();
    const trusted = isTrustedAppUrl(requestingUrl);
    const allowed = trusted && [
      'media',
      'notifications',
      'display-capture',
      'fullscreen'
    ].includes(permission);
    callback(allowed);
  });

  ses.setPermissionCheckHandler((webContents, permission, requestingOrigin) => {
    const trusted = requestingOrigin === APP_ORIGIN;
    return trusted && [
      'media',
      'notifications',
      'display-capture',
      'fullscreen'
    ].includes(permission);
  });

  // Electron requires an explicit source handler for getDisplayMedia().
  ses.setDisplayMediaRequestHandler(async (_request, callback) => {
    try {
      const sources = await desktopCapturer.getSources({
        types: ['screen', 'window'],
        thumbnailSize: { width: 320, height: 180 },
        fetchWindowIcons: true
      });
      callback({ video: sources[0] || null, audio: 'loopback' });
    } catch (error) {
      console.error('Screen capture source lookup failed:', error);
      callback({});
    }
  }, { useSystemPicker: true });
}

function createWindow() {
  mainWindow = new BrowserWindow({
    width: 1440,
    height: 900,
    minWidth: 900,
    minHeight: 600,
    show: false,
    backgroundColor: '#10131b',
    title: 'GlobeChat',
    autoHideMenuBar: true,
    webPreferences: {
      nodeIntegration: false,
      contextIsolation: true,
      sandbox: true,
      spellcheck: true
    }
  });

  mainWindow.once('ready-to-show', () => mainWindow.show());
  mainWindow.webContents.setWindowOpenHandler(({ url }) => {
    if (!isTrustedAppUrl(url)) openExternal(url);
    return { action: 'deny' };
  });
  mainWindow.webContents.on('will-navigate', (event, url) => {
    if (!isTrustedAppUrl(url)) {
      event.preventDefault();
      openExternal(url);
    }
  });
  mainWindow.webContents.on('will-attach-webview', event => event.preventDefault());
  mainWindow.on('closed', () => { mainWindow = null; });

  mainWindow.loadURL(APP_URL).catch(error => {
    console.error('Could not load GlobeChat:', error);
  });
}

app.whenReady().then(() => {
  configurePermissions();
  createWindow();
  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow();
  });
});

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') app.quit();
});
