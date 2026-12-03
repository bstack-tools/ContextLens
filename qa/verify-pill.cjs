// The lockfile-installed engine and English model process generated QA captures locally.
const fs = require('node:fs');
const path = require('node:path');
const { PNG } = require('pngjs');
const { createWorker, OEM, PSM } = require('tesseract.js');
const { langPath, gzip } = require('@tesseract.js-data/eng');

const CAPTURES = ['A2-recording.png', 'A2-recording-three-states.png', 'A2-recording-1600.png'];

function stopBounds(image, { windowSize, stopBounds: bounds, labelInk }) {
  if (![windowSize?.width, windowSize?.height, bounds?.width, bounds?.height,
    labelInk?.width, labelInk?.height].every(value => Number.isFinite(value) && value > 0)) return null;
  if (![bounds.x, bounds.y].every(value => Number.isFinite(value) && value >= 0)) return null;
  const scaleX = image.width / windowSize.width;
  const scaleY = image.height / windowSize.height;
  if (Math.abs(scaleX - scaleY) > 0.03) return null;
  const x = Math.ceil(bounds.x * scaleX);
  const y = Math.ceil(bounds.y * scaleY);
  const right = Math.floor((bounds.x + bounds.width) * scaleX);
  const bottom = Math.floor((bounds.y + bounds.height) * scaleY);
  if (right > image.width || bottom > image.height || right <= x || bottom <= y) return null;
  return { x, y, width: right - x, height: bottom - y, scaleX, scaleY };
}

function labelPixels(original, bounds, expectedInk) {
  const scale = 3;
  const padding = 12;
  // The signed candidate places its stop icon after 14 points of button padding.
  const inset = Math.ceil(25 * bounds.scaleX);
  const width = bounds.width - inset;
  const height = bounds.height;
  if (width <= 0) return null;
  const scaled = new PNG({ width: width * scale + 2 * padding, height: height * scale + 2 * padding });
  scaled.data.fill(255);
  let minX = width;
  let minY = height;
  let maxX = -1;
  let maxY = -1;
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      const from = ((bounds.y + y) * original.width + bounds.x + inset + x) * 4;
      const [r, g, b, alpha] = original.data.subarray(from, from + 4);
      if (alpha < 128 || Math.min(r, g, b) < 180) continue;
      minX = Math.min(minX, x);
      minY = Math.min(minY, y);
      maxX = Math.max(maxX, x);
      maxY = Math.max(maxY, y);
      for (let dy = 0; dy < scale; dy++) {
        for (let dx = 0; dx < scale; dx++) {
          const to = ((y * scale + dy + padding) * scaled.width + x * scale + dx + padding) * 4;
          scaled.data.fill(0, to, to + 3);
        }
      }
    }
  }

  // Reject clipped ink even if OCR can infer the missing stroke. Compare with
  // the full label's font metrics on this runner, allowing rasterization rounding.
  const inkWidth = maxX - minX + 1;
  const inkHeight = maxY - minY + 1;
  const interior = minX > 0 && minY > 0 && maxX < width - 1 && maxY < height - 1;
  if (!interior || inkWidth < Math.floor(expectedInk.width * bounds.scaleX)
      || inkHeight < Math.floor(expectedInk.height * bounds.scaleY) - 1) return null;
  return PNG.sync.write(scaled);
}

async function check(worker, directory, file) {
  const result = { file, fullStopLabelDetected: false };
  let image;
  try {
    image = PNG.sync.read(fs.readFileSync(path.join(directory, file)));
  } catch {
    return { ...result, imageUnavailable: true };
  }
  let geometry;
  let bounds;
  try {
    geometry = JSON.parse(fs.readFileSync(path.join(directory, file.replace('.png', '.json'))));
    bounds = stopBounds(image, geometry);
  } catch {
    return { ...result, geometryUnavailable: true };
  }
  if (!bounds || !Number.isInteger(geometry.displayWidth) || geometry.displayWidth <= 0) {
    return { ...result, geometryUnavailable: true };
  }
  const { x, y, width, height } = bounds;
  result.stopBounds = { x, y, width, height };
  result.displayWidth = geometry.displayWidth;
  if (file === 'A2-recording-1600.png' && geometry.displayWidth !== 1600) {
    return { ...result, displayMismatch: true };
  }
  const pixels = labelPixels(image, bounds, geometry.labelInk);
  if (!pixels) return { ...result, labelInkIncomplete: true };
  try {
    const { data } = await worker.recognize(pixels);
    return { ...result, fullStopLabelDetected: data.text.trim() === 'Stop' };
  } catch {
    return { ...result, ocrUnavailable: true };
  }
}

async function main(directory) {
  if (!directory) return [];
  let worker;
  try {
    fs.accessSync(path.join(langPath, gzip ? 'eng.traineddata.gz' : 'eng.traineddata'), fs.constants.R_OK);
    worker = await createWorker('eng', OEM.LSTM_ONLY, { langPath, gzip, cacheMethod: 'none' }, {
      load_system_dawg: '0',
      load_freq_dawg: '0',
    });
    await worker.setParameters({ tessedit_pageseg_mode: PSM.SINGLE_LINE, user_defined_dpi: '300' });
    const results = [];
    for (const file of CAPTURES) results.push(await check(worker, directory, file));
    return results;
  } catch {
    return CAPTURES.map(file => ({ file, fullStopLabelDetected: false, ocrUnavailable: true }));
  } finally {
    if (worker) await worker.terminate();
  }
}

main(process.argv.length === 3 ? process.argv[2] : undefined).then(results => {
  process.stdout.write(JSON.stringify(results, null, 2) + '\n');
  process.exitCode = results.length === CAPTURES.length && results.every(result => result.fullStopLabelDetected) ? 0 : 1;
});
