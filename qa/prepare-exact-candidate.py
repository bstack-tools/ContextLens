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
source='52087d732107360a588363ab6799d1e008e5bdf9'
expected={
 'ContextLens-1.0.0-arm64.zip':'6387462fffacfba0554d6e7f3cea3ed54516edacb9c0b546ee7d0ea95520d913',
 'ContextLens-1.0.0-arm64.dmg':'94613e2cd9403c05b965e5f22524eb7740170cec0f1f21722bd41ec84a92b97e'}
for name,digest in expected.items():assert hashlib.sha256((folder/name).read_bytes()).hexdigest()==digest
spec=importlib.util.spec_from_file_location('official',Path.cwd()/'scripts/unnotarized-release.py')
sys.path.insert(0,str(Path.cwd()/'scripts'));official=importlib.util.module_from_spec(spec);spec.loader.exec_module(official)
receipt=official.verify_assets(folder)
assert receipt['sourceCommit']==source and receipt['version']=='1.0.0' and receipt['build']==10 and receipt['minimumMacOS']=='15.0'
assert receipt['releaseInputs']['sha256']=='23699ed535e56f73c2cac156713a4c12f591822d71209b2f86e9e515785b3839'
assert receipt['bundleInventorySHA256']=='3368eb8096b88b814a79212c30ddc7cfe3d8dc08ff42c39017dd27bc901d3d75'
assert not subprocess.check_output(['git','diff','--name-only',source,'HEAD','--','Sources','Package.swift','Brand','distribution','scripts','config','docs/screenshot-kit/demo-site'],text=True).strip()
subprocess.run(['ditto','-x','-k',str(folder/'ContextLens-1.0.0-arm64.zip'),str(temp/'unpacked')],check=True)
app=temp/'unpacked/ContextLens.app'
assert official.verify_bundle(app)['sourceCommit']==source
assert official.bundle_hash(app)==receipt['bundleInventorySHA256']
(out/'candidate-verified.json').write_text(json.dumps(dict(source=source,assetHashes=expected,bundleInventory=official.bundle_hash(app),officialPrepareRun=46444763979),indent=2))
print('Exact official candidate hashes, protected inputs, signatures and both containers verified. Original app extracted without modifications.')
