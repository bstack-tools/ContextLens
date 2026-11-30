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
source='8a0d1db947b8038e634b89d5dc2f4b4501489409'
expected={
 'ContextLens-1.0.0-arm64.zip':'2d78f22a2c809c111ae16dd21257b6b8eed7aad1f416ed782e6ab3c373c3f972',
 'ContextLens-1.0.0-arm64.dmg':'ebe2789c09b0600d3b2dad728ac17f2033ac365e460f5aca5abbd778bee19e90'}
for name,digest in expected.items():assert hashlib.sha256((folder/name).read_bytes()).hexdigest()==digest
spec=importlib.util.spec_from_file_location('official',Path.cwd()/'scripts/unnotarized-release.py')
sys.path.insert(0,str(Path.cwd()/'scripts'));official=importlib.util.module_from_spec(spec);spec.loader.exec_module(official)
receipt=official.verify_assets(folder)
assert receipt['sourceCommit']==source and receipt['version']=='1.0.0' and receipt['build']==9 and receipt['minimumMacOS']=='15.0'
assert receipt['releaseInputs']['sha256']=='ce09427f49ce667c5fada72ba3fcc1c37a8e09125359a9601db80f9de9f1c2e7'
assert receipt['bundleInventorySHA256']=='0427c6cf960b4353e5f93e40a26547b869f7af0e708d7640cf24112c783d876e'
assert not subprocess.check_output(['git','diff','--name-only',source,'HEAD','--','Sources','Package.swift','Brand','distribution','scripts','config','docs/screenshot-kit/demo-site'],text=True).strip()
subprocess.run(['ditto','-x','-k',str(folder/'ContextLens-1.0.0-arm64.zip'),str(temp/'unpacked')],check=True)
app=temp/'unpacked/ContextLens.app'
assert official.verify_bundle(app)['sourceCommit']==source
assert official.bundle_hash(app)==receipt['bundleInventorySHA256']
(out/'candidate-verified.json').write_text(json.dumps(dict(source=source,assetHashes=expected,bundleInventory=official.bundle_hash(app),officialPrepareRun=46422642004),indent=2))
print('Exact official candidate hashes, protected inputs, signatures and both containers verified. Original app extracted without modifications.')
