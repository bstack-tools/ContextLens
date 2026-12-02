"""Check OCR against generated fictional controls; no app launch or capture."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest


class RecordingLabelTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temporary = tempfile.TemporaryDirectory(prefix='recording-label-tests-')
        cls.addClassCleanup(cls.temporary.cleanup)
        cls.root = Path(cls.temporary.name)
        qa = Path(__file__).resolve().parent
        cls.checker = cls.root / 'verify-pill'
        cls.maker = cls.root / 'make-pill-fixture'
        for source, target in [('verify-pill.swift', cls.checker), ('make-pill-fixture.swift', cls.maker)]:
            subprocess.run(['swiftc', '-module-cache-path', str(cls.root / 'modules'), str(qa / source), '-o', str(target)], check=True, timeout=120)

    def check(self, button, elsewhere='Snapshot'):
        path = self.root / 'fictional-pill.png'
        subprocess.run([str(self.maker), str(path), button, elsewhere], check=True, timeout=30)
        result = subprocess.run([str(self.checker), str(path)], capture_output=True, text=True, timeout=30)
        return result.returncode, json.loads(result.stdout)[0]

    def test_complete_label_passes(self):
        status, record = self.check('Stop')
        self.assertEqual(status, 0, record)
        self.assertTrue(record['fullStopLabelDetected'])

    def test_truncated_label_fails(self):
        status, record = self.check('St…')
        self.assertEqual(status, 1)
        self.assertFalse(record['fullStopLabelDetected'])

    def test_unrelated_stop_cannot_hide_truncation(self):
        status, record = self.check('St…', elsewhere='Stop')
        self.assertEqual(status, 1)
        self.assertFalse(record['fullStopLabelDetected'])

    def test_unrelated_stop_cannot_replace_missing_label(self):
        status, record = self.check('', elsewhere='Stop')
        self.assertEqual(status, 1)
        self.assertFalse(record['fullStopLabelDetected'])

    def test_longer_word_is_not_stop(self):
        status, record = self.check('Stopper')
        self.assertEqual(status, 1)
        self.assertFalse(record['fullStopLabelDetected'])

    def test_missing_image_fails_closed(self):
        result = subprocess.run([str(self.checker), str(self.root / 'missing.png')], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 1)
        self.assertFalse(json.loads(result.stdout)[0]['fullStopLabelDetected'])

    def test_every_image_must_pass(self):
        paths = []
        for name, button in [('complete.png', 'Stop'), ('clipped.png', 'St…')]:
            path = self.root / name
            subprocess.run([str(self.maker), str(path), button, 'Snapshot'], check=True, timeout=30)
            paths.append(str(path))
        result = subprocess.run([str(self.checker), *paths], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 1)
        self.assertEqual([record['fullStopLabelDetected'] for record in json.loads(result.stdout)], [True, False], result.stdout)

    def test_no_images_fails_closed(self):
        result = subprocess.run([str(self.checker)], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 1)
        self.assertEqual(json.loads(result.stdout), [])


if __name__ == '__main__':
    unittest.main()
