const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');

const root = path.resolve(__dirname, '..');
const source = path.join(root, 'assets', 'globechat-logo.svg');
const outputDir = path.join(root, 'build');
const output = path.join(outputDir, 'icon.png');

async function main() {
  fs.mkdirSync(outputDir, { recursive: true });
  await sharp(source, { density: 300 })
    .resize(1024, 1024, { fit: 'contain' })
    .png()
    .toFile(output);
  console.log('Generated GlobeChat desktop icon:', output);
}

main().catch(error => {
  console.error('Could not generate GlobeChat icon:', error);
  process.exitCode = 1;
});
