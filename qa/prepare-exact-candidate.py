"""Verify and extract immutable official assets; never build or re-sign an app."""
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys

assert os.environ.get('GITHUB_ACTIONS')=='true'
temp=Path(os.environ['RUNNER_TEMP']);folder=temp/'official-candidate';out=temp/'native-evidence';out.mkdir(exist_ok=True)
source='2d97b24dbdbda13af209e2356eaf0b3f5275b4fd'
expected={
 'ContextLens-1.0.0-arm64.zip':'4545589fae2f30af4e75e0f163ed28c3c0a9938636c7aa946447cb7374ed734e',
 'ContextLens-1.0.0-arm64.dmg':'2a859991f30e9d51c09f8a7ecf8e48905b0a54967410b6c6e90d1ac970a9567d'}
for name,digest in expected.items():assert hashlib.sha256((folder/name).read_bytes()).hexdigest()==digest
spec=importlib.util.spec_from_file_location('official',Path.cwd()/'scripts/unnotarized-release.py')
sys.path.insert(0,str(Path.cwd()/'scripts'));official=importlib.util.module_from_spec(spec);spec.loader.exec_module(official)
receipt=official.verify_assets(folder)
assert receipt['sourceCommit']==source and receipt['version']=='1.0.0' and receipt['build']==7
assert receipt['releaseInputs']['sha256']=='58d8579bb313052abc6a1251330a6c00560b59c1652b5346a43459c9f1c2dc18'
assert receipt['bundleInventorySHA256']=='e88fe3ce1207334508e9e69f3f66ae9911160d467bbacae03eb40cf8415f65a7'
assert not subprocess.check_output(['git','diff','--name-only',source,'HEAD','--','Sources','Package.swift','Brand','distribution','scripts','config','docs/screenshot-kit/demo-site'],text=True).strip()
subprocess.run(['ditto','-x','-k',str(folder/'ContextLens-1.0.0-arm64.zip'),str(temp/'unpacked')],check=True)
app=temp/'unpacked/ContextLens.app'
assert official.verify_bundle(app)['sourceCommit']==source
assert official.bundle_hash(app)==receipt['bundleInventorySHA256']
(out/'candidate-verified.json').write_text(json.dumps(dict(source=source,assetHashes=expected,bundleInventory=official.bundle_hash(app),officialPrepareRun=46398474543),indent=2))
print('Exact official candidate hashes, protected inputs, signatures and both containers verified. Original app extracted without modifications.')
