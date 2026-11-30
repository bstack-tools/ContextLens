import importlib.util
import json
import os
from pathlib import Path
import sys

assert os.environ.get('GITHUB_ACTIONS')=='true'
temp=Path(os.environ['RUNNER_TEMP']);out=temp/'native-evidence'
sys.path.insert(0,str(Path.cwd()/'scripts'))
spec=importlib.util.spec_from_file_location('official',Path.cwd()/'scripts/unnotarized-release.py')
official=importlib.util.module_from_spec(spec);spec.loader.exec_module(official)
app=temp/'unpacked/ContextLens.app'
expected='2f0a7b7ef538c04b2da06e293a9ed2c8e3ec98c19ed9310d41dbdafb3cb726f4'
verified=official.verify_bundle(app);unchanged=official.bundle_hash(app)==expected
(out/'bundle-after.json').write_text(json.dumps(dict(unchanged=unchanged,sourceCommit=verified['sourceCommit']),indent=2))
assert unchanged,'Native testing changed the original app bundle'
