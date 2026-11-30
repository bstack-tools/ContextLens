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
source='69f465bf0acfd0cb8fa326fb9ea8d7acee3bd08c'
expected={
 'ContextLens-1.0.0-arm64.zip':'1d3edeaa7fef38ea8df196fa83dc338fb907645c16e3e2f4b7f83a2eef93c3e5',
 'ContextLens-1.0.0-arm64.dmg':'41b11678f04f14229e3beefca1bf5f2cd0f54d9030afe531ee33b57d8348f4b1'}
for name,digest in expected.items():assert hashlib.sha256((folder/name).read_bytes()).hexdigest()==digest
spec=importlib.util.spec_from_file_location('official',Path.cwd()/'scripts/unnotarized-release.py')
sys.path.insert(0,str(Path.cwd()/'scripts'));official=importlib.util.module_from_spec(spec);spec.loader.exec_module(official)
receipt=official.verify_assets(folder)
assert receipt['sourceCommit']==source and receipt['version']=='1.0.0' and receipt['build']==8
assert receipt['releaseInputs']['sha256']=='0b2337dd3053eedaefc552dfa3287cac0087cabb80aeb22db19851e86602caba'
assert receipt['bundleInventorySHA256']=='91f51129320a7bd86dc385414bd63f92a9236153df4a6c511802d6cc6be3310f'
assert not subprocess.check_output(['git','diff','--name-only',source,'HEAD','--','Sources','Package.swift','Brand','distribution','scripts','config','docs/screenshot-kit/demo-site'],text=True).strip()
subprocess.run(['ditto','-x','-k',str(folder/'ContextLens-1.0.0-arm64.zip'),str(temp/'unpacked')],check=True)
app=temp/'unpacked/ContextLens.app'
assert official.verify_bundle(app)['sourceCommit']==source
assert official.bundle_hash(app)==receipt['bundleInventorySHA256']
(out/'candidate-verified.json').write_text(json.dumps(dict(source=source,assetHashes=expected,bundleInventory=official.bundle_hash(app),officialPrepareRun=46411615705),indent=2))
print('Exact official candidate hashes, protected inputs, signatures and both containers verified. Original app extracted without modifications.')
