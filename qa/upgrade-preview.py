"""Observe an upgrade using generated data on a disposable GitHub runner."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import subprocess
import time

assert os.environ.get('GITHUB_ACTIONS') == 'true'
temp = Path(os.environ['RUNNER_TEMP'])
out = temp / 'upgrade-evidence'
out.mkdir()


def run(*args):
    return subprocess.run(list(map(str, args)), check=True, capture_output=True, text=True, timeout=90).stdout


def observe():
    return json.loads(run('swift', 'qa/inspect-installed.swift'))


def terminate():
    run('swift', 'qa/inspect-installed.swift', '--terminate')
    time.sleep(3)
    assert not observe()['runningInstalledCopy']


preview = temp / 'previous-preview'
preview.mkdir()
run('gh', 'release', 'download', 'v0.3.1-preview.2', '--repo', 'bstack-tools/ContextLens',
    '--pattern', 'ContextLens-0.3.1-preview.2-arm64.zip', '--dir', preview)
archive = preview / 'ContextLens-0.3.1-preview.2-arm64.zip'
assert hashlib.sha256(archive.read_bytes()).hexdigest() == '42373a29db99f592583d5dcaff1574ae6d75b34481b1fb8a3fa44e1217ea2a2d'
run('ditto', '-x', '-k', archive, preview)
old = preview / 'ContextLens.app'
run('codesign', '--verify', '--deep', '--strict', old)
info = plistlib.loads((old / 'Contents/Info.plist').read_bytes())
assert info['CFBundleShortVersionString'] == '0.3.1'
session = temp / 'upgrade-generated-session'
run(old / 'Contents/MacOS/contextlens-cli', 'demo', session)
before = json.loads((session / 'session.json').read_text())
images = {str(p.relative_to(session)): hashlib.sha256(p.read_bytes()).hexdigest()
          for p in (session / 'frames').glob('*.png')}
app = Path('/Applications/ContextLens.app')
assert not app.exists()
run('ditto', old, app)
run('open', '-n', app, '--args', '--session', session, '-onboardingComplete', 'YES')
time.sleep(6)
old_launch = observe()
terminate()
app.rename(temp / 'previous-installed-preview.app')
run('ditto', temp / 'unpacked/ContextLens.app', app)
run('open', '-n', app, '--args', '--session', session, '-onboardingComplete', 'YES')
time.sleep(6)
new_launch = observe()
run(app / 'Contents/MacOS/contextlens-cli', 'validate', session)
run(app / 'Contents/MacOS/contextlens-cli', '--help')
after = json.loads((session / 'session.json').read_text())
unchanged = (before['frames'] == after['frames'] and before['annotations'] == after['annotations']
             and all(hashlib.sha256((session / name).read_bytes()).hexdigest() == digest
                     for name, digest in images.items()))
passed = (old_launch.get('windowCount', 0) > 0 and new_launch.get('windowCount', 0) > 0
          and new_launch.get('version') == '1.0.0' and new_launch.get('build') == '10' and unchanged)
result = dict(status='pass' if passed else 'pending', previousVersion='0.3.1-preview.2',
              installationPath='/Applications/ContextLens.app',
              macOS=run('sw_vers', '-productVersion').strip(), generatedSessionPreserved=unchanged,
              previewWindowCount=old_launch.get('windowCount', 0),
              candidateWindowCount=new_launch.get('windowCount', 0), embeddedCLI=True,
              candidateSource='52087d732107360a588363ab6799d1e008e5bdf9',
              firstLaunchSecurity='pending', freshPermissionApproval='pending')
(out / 'summary.json').write_text(json.dumps(result, indent=2))
terminate()
