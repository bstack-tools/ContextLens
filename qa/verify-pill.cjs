// Only generated QA screenshots enter this checker. The OCR model and code
// load from the lockfile-installed packages, with no remote inference or CDN.
const fs = require('node:fs');
const path = require('node:path');
const { PNG } = require('pngjs');
const { createWorker, OEM, PSM } = require('tesseract.js');
const { langPath, gzip } = require('@tesseract.js-data/eng');

function stopControl(original) {
  const scale = 3;
  const padding = 12;
  const left = Math.floor(original.width * 0.76);
  const width = original.width - left;
  const scaled = new PNG({
    width: width * scale + 2 * padding,
    height: original.height * scale + 2 * padding,
  });
  scaled.data.fill(255);
  for (let y = 0; y < original.height * scale; y++) {
    for (let x = 0; x < width * scale; x++) {
      const row = Math.floor(y / scale);
      const column = left + Math.floor(x / scale);
      const from = (row * original.width + column) * 4;
      const to = ((y + padding) * scaled.width + x + padding) * 4;
      // Give OCR dark, high contrast lettering on a white background.
      const [r, g, b, alpha] = original.data.subarray(from, from + 4);
      if (alpha >= 128 && Math.min(r, g, b) >= 180) scaled.data.fill(0, to, to + 3);
    }
  }
  return PNG.sync.write(scaled);
}

async function check(work, filename) {
  const result = { file: path.basename(filename), fullStopLabelDetected: false };
  let image;
  try {
    image = PNG.sync.read(fs.readFileSync(filename));
  } catch {
    return { ...result, imageUnavailable: true };
  }
  try {
    const { data } = await work.recognize(stopControl(image));
    return { ...result, fullStopLabelDetected: /\bStop\b/.test(data.text) };
  } catch {
    return { ...result, ocrUnavailable: true };
  }
}

async function main(filenames) {
  if (!filenames.length) return [];
  let worker;
  try {
    worker = await createWorker('eng', OEM.LSTM_ONLY, { langPath, gzip, cacheMethod: 'none' }, {
      load_system_dawg: '0',
      load_freq_dawg: '0',
    });
    await worker.setParameters({ tessedit_pageseg_mode: PSM.SPARSE_TEXT, user_defined_dpi: '300' });
    const results = [];
    for (const filename of filenames) results.push(await check(worker, filename));
    return results;
  } catch {
    return filenames.map(filename => ({
      file: path.basename(filename), fullStopLabelDetected: false, ocrUnavailable: true,
    }));
  } finally {
    if (worker) await worker.terminate();
  }
}

main(process.argv.slice(2)).then(results => {
  process.stdout.write(JSON.stringify(results, null, 2) + '\n');
  process.exitCode = results.length > 0 && results.every(r => r.fullStopLabelDetected) ? 0 : 1;
});
