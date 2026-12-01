const { app, BrowserWindow, shell, session, dialog } = require('electron');
const { autoUpdater } = require('electron-updater');
const path = require('node:path');

const APP_URL = 'https://jayfrostx.github.io/GlobeChat/';
const APP_ORIGIN = new URL(APP_URL).origin;
const APP_ID = 'com.globechat.desktop';

let mainWindow;
let updatePromptOpen = false;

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
    icon: path.join(__dirname, '../build/icon.png'),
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


function configureAutoUpdates() {
  if (!app.isPackaged) return;

  // Ask before downloading so users are explicitly told when an update exists.
  autoUpdater.autoDownload = false;
  autoUpdater.autoInstallOnAppQuit = true;
  autoUpdater.allowDowngrade = false;

  autoUpdater.on('checking-for-update', () => {
    console.log('[GlobeChat updater] Checking for updates.');
  });

  autoUpdater.on('update-available', async info => {
    console.log('[GlobeChat updater] Update available:', info.version);
    if (updatePromptOpen) return;
    updatePromptOpen = true;
    try {
      const options = {
        type: 'info',
        title: 'GlobeChat update available',
        message: 'GlobeChat ' + info.version + ' is available.',
        detail: 'Would you like GlobeChat to download this update in the background? You can keep using the app while it downloads.',
        buttons: ['Download update', 'Later'],
        defaultId: 0,
        cancelId: 1,
        noLink: true
      };
      const result = mainWindow && !mainWindow.isDestroyed()
        ? await dialog.showMessageBox(mainWindow, options)
        : await dialog.showMessageBox(options);
      if (result.response === 0) {
        autoUpdater.downloadUpdate().catch(error => {
          console.error('[GlobeChat updater] Download failed:', error);
          dialog.showErrorBox('GlobeChat update failed', 'The update could not be downloaded. Please try again later.');
        });
      }
    } catch (error) {
      console.error('[GlobeChat updater] Could not show update notification:', error);
    } finally {
      updatePromptOpen = false;
    }
  });

  autoUpdater.on('update-not-available', info => {
    console.log('[GlobeChat updater] App is up to date:', info.version);
  });

  autoUpdater.on('download-progress', progress => {
    console.log('[GlobeChat updater] Download progress:', Math.round(progress.percent) + '%');
  });

  autoUpdater.on('update-downloaded', async info => {
    if (updatePromptOpen) return;
    updatePromptOpen = true;

    const notes = Array.isArray(info.releaseNotes)
      ? info.releaseNotes.map(note => typeof note === 'string' ? note : note.note).filter(Boolean).join('\n\n')
      : (info.releaseNotes || 'This update includes the latest GlobeChat improvements and fixes.');

    const options = {
      type: 'info',
      title: 'GlobeChat update ready',
      message: 'GlobeChat ' + info.version + ' has finished downloading.',
      detail: notes + '\n\nRestart GlobeChat now to finish installing the update. You can also do this the next time you close the app.',
      buttons: ['Restart now', 'Later'],
      defaultId: 0,
      cancelId: 1,
      noLink: true
    };

    try {
      const result = mainWindow && !mainWindow.isDestroyed()
        ? await dialog.showMessageBox(mainWindow, options)
        : await dialog.showMessageBox(options);
      if (result.response === 0) {
        autoUpdater.quitAndInstall(true, true);
      }
    } catch (error) {
      console.error('[GlobeChat updater] Could not show update prompt:', error);
    } finally {
      updatePromptOpen = false;
    }
  });

  autoUpdater.on('error', error => {
    console.error('[GlobeChat updater] Update check failed:', error);
  });

  // Give the app time to finish opening before checking GitHub Releases.
  setTimeout(() => {
    autoUpdater.checkForUpdates().catch(error => {
      console.error('[GlobeChat updater] Initial check failed:', error);
    });
  }, 10000);

  // Check periodically while GlobeChat remains open.
  setInterval(() => {
    autoUpdater.checkForUpdates().catch(error => {
      console.error('[GlobeChat updater] Scheduled check failed:', error);
    });
  }, 4 * 60 * 60 * 1000);
}

app.whenReady().then(() => {
  configurePermissions();
  createWindow();
  configureAutoUpdates();
  app.on('activate', () => {
    if (BrowserWindow.getAllWindows().length === 0) createWindow();
  });
});

app.on('window-all-closed', () => {
  if (process.platform !== 'darwin') app.quit();
});
