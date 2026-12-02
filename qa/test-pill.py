"""Check OCR against generated fictional controls without launching an app."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest


CAPTURES = ('A2-recording.png', 'A2-recording-three-states.png', 'A2-recording-1600.png')


class RecordingLabelTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        temporary = tempfile.TemporaryDirectory(prefix='recording-label-tests-')
        cls.addClassCleanup(temporary.cleanup)
        cls.root = Path(temporary.name)
        qa = Path(__file__).resolve().parent
        cls.checker = str(qa / 'verify-pill.cjs')
        cls.maker = cls.root / 'make-pill-fixture'
        subprocess.run(['swiftc', '-module-cache-path', str(cls.root / 'modules'),
                        str(qa / 'make-pill-fixture.swift'), '-o', str(cls.maker)],
                       check=True, timeout=120)
        cls.fixture = cls.root / 'full.png'
        subprocess.run([cls.maker, cls.fixture, 'Stop', '', '0'], check=True, timeout=30)

    def setUp(self):
        directory = tempfile.TemporaryDirectory(dir=self.root)
        self.addCleanup(directory.cleanup)
        self.directory = Path(directory.name)
        for file in CAPTURES:
            (self.directory / file).write_bytes(self.fixture.read_bytes())
            self.write_geometry(file, display_width=1600 if file == CAPTURES[2] else 1920)

    def write_geometry(self, file, display_width):
        (self.directory / file).with_suffix('.json').write_text(json.dumps({
            'windowSize': {'width': 480, 'height': 60},
            'stopBounds': {'x': 385, 'y': 10, 'width': 85, 'height': 40},
            'labelInk': {'width': 29.52, 'height': 12.20},
            'displayWidth': display_width,
        }))

    def replace_label(self, button, elsewhere='', clipped=0):
        subprocess.run([self.maker, self.directory / CAPTURES[0], button, elsewhere, str(clipped)],
                       check=True, timeout=30)

    def check(self, *node_options, include_directory=True):
        args = ['node', *node_options, self.checker]
        if include_directory:
            args.append(str(self.directory))
        result = subprocess.run(args, capture_output=True, text=True, timeout=30)
        return result.returncode, json.loads(result.stdout)

    def test_complete_labels_pass(self):
        status, records = self.check()
        self.assertEqual(status, 0, records)
        self.assertEqual([record['file'] for record in records], list(CAPTURES))
        self.assertTrue(all(record['fullStopLabelDetected'] for record in records))

    def test_truncated_label_fails(self):
        self.replace_label('St…')
        status, records = self.check()
        self.assertEqual(status, 1)
        self.assertFalse(records[0]['fullStopLabelDetected'])

    def test_visibly_clipped_final_glyph_fails(self):
        self.replace_label('Stop', clipped=5)
        status, records = self.check()
        self.assertEqual(status, 1)
        self.assertTrue(records[0]['labelInkIncomplete'])

    def test_unrelated_stop_inside_old_crop_cannot_replace_button_label(self):
        self.replace_label('', elsewhere='Stop')
        status, records = self.check()
        self.assertEqual(status, 1)
        self.assertFalse(records[0]['fullStopLabelDetected'])

    def test_stop_with_ellipsis_fails(self):
        self.replace_label('Stop…')
        status, records = self.check()
        self.assertEqual(status, 1)
        self.assertFalse(records[0]['fullStopLabelDetected'])

    def test_longer_word_fails(self):
        self.replace_label('Stopper')
        status, records = self.check()
        self.assertEqual(status, 1)
        self.assertFalse(records[0]['fullStopLabelDetected'])

    def test_missing_image_fails_even_when_other_captures_pass(self):
        (self.directory / CAPTURES[1]).unlink()
        status, records = self.check()
        self.assertEqual(status, 1)
        self.assertTrue(records[1]['imageUnavailable'])
        self.assertEqual([record['fullStopLabelDetected'] for record in records], [True, False, True])

    def test_missing_button_geometry_fails(self):
        (self.directory / CAPTURES[0]).with_suffix('.json').unlink()
        status, records = self.check()
        self.assertEqual(status, 1)
        self.assertTrue(records[0]['geometryUnavailable'])

    def test_wrong_display_mode_fails_1600_capture(self):
        self.write_geometry(CAPTURES[2], display_width=1920)
        status, records = self.check()
        self.assertEqual(status, 1)
        self.assertTrue(records[2]['displayMismatch'])

    def test_missing_local_model_fails_closed(self):
        preload = self.directory / 'missing-model.cjs'
        preload.write_text('''
const Module = require('node:module');
const load = Module._load;
Module._load = function (name, ...args) {
  if (name === '@tesseract.js-data/eng') return { langPath: __dirname, gzip: true };
  return load.call(this, name, ...args);
};
''')
        status, records = self.check('--require', str(preload))
        self.assertEqual(status, 1)
        self.assertEqual(len(records), 3)
        self.assertTrue(all(record['ocrUnavailable'] and not record['fullStopLabelDetected'] for record in records))

    def test_no_capture_directory_fails_closed(self):
        status, records = self.check(include_directory=False)
        self.assertEqual(status, 1)
        self.assertEqual(records, [])


if __name__ == '__main__':
    unittest.main()
