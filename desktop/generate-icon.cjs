const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const sharp = require('sharp');

const root = path.resolve(__dirname, '..');
const source = path.join(root, 'assets', 'globechat-logo.svg');
const outputDir = path.join(root, 'build');
const pngOutput = path.join(outputDir, 'icon.png');

async function main() {
  fs.mkdirSync(outputDir, { recursive: true });

  // Keep a PNG for Linux and Electron's BrowserWindow icon.
  await sharp(source, { density: 300 })
    .resize(1024, 1024, { fit: 'contain' })
    .png()
    .toFile(pngOutput);

  if (process.platform === 'win32') {
    const pngToIcoModule = await import('png-to-ico');
    const pngToIco = pngToIcoModule.default || pngToIcoModule;
    const sizes = [16, 24, 32, 48, 64, 128, 256];
    const buffers = await Promise.all(sizes.map(size =>
      sharp(pngOutput).resize(size, size).png().toBuffer()
    ));
    const ico = await pngToIco(buffers);
    fs.writeFileSync(path.join(outputDir, 'icon.ico'), ico);
    console.log('Generated Windows ICO icon.');
  }

  if (process.platform === 'darwin') {
    const iconset = path.join(outputDir, 'icon.iconset');
    fs.rmSync(iconset, { recursive: true, force: true });
    fs.mkdirSync(iconset, { recursive: true });
    const variants = [
      [16, 'icon_16x16.png'], [32, 'icon_16x16@2x.png'],
      [32, 'icon_32x32.png'], [64, 'icon_32x32@2x.png'],
      [128, 'icon_128x128.png'], [256, 'icon_128x128@2x.png'],
      [256, 'icon_256x256.png'], [512, 'icon_256x256@2x.png'],
      [512, 'icon_512x512.png'], [1024, 'icon_512x512@2x.png']
    ];
    for (const [size, filename] of variants) {
      await sharp(pngOutput).resize(size, size).png().toFile(path.join(iconset, filename));
    }
    execFileSync('iconutil', ['-c', 'icns', iconset, '-o', path.join(outputDir, 'icon.icns')]);
    console.log('Generated macOS ICNS icon.');
  }

  console.log('Generated GlobeChat PNG icon:', pngOutput);
}

main().catch(error => {
  console.error('Could not generate GlobeChat icon:', error);
  process.exitCode = 1;
});
