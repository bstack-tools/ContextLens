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
source='90bdf0ea62b4268a8b311a847c64300a86a91c48'
expected={
 'ContextLens-1.0.0-arm64.zip':'a4e34522599aa109675d06a63abd00d660a1388e2ae430b7c0e0e12cf7542f83',
 'ContextLens-1.0.0-arm64.dmg':'9a36b37fe7ad5ebd5f780d90559ac12ddf4c3a7d3d014fb7fcd79985749dd632'}
for name,digest in expected.items():assert hashlib.sha256((folder/name).read_bytes()).hexdigest()==digest
spec=importlib.util.spec_from_file_location('official',Path.cwd()/'scripts/unnotarized-release.py')
sys.path.insert(0,str(Path.cwd()/'scripts'));official=importlib.util.module_from_spec(spec);spec.loader.exec_module(official)
receipt=official.verify_assets(folder)
assert receipt['sourceCommit']==source and receipt['version']=='1.0.0' and receipt['build']==8
assert receipt['releaseInputs']['sha256']=='0b2337dd3053eedaefc552dfa3287cac0087cabb80aeb22db19851e86602caba'
assert receipt['bundleInventorySHA256']=='2f0a7b7ef538c04b2da06e293a9ed2c8e3ec98c19ed9310d41dbdafb3cb726f4'
assert not subprocess.check_output(['git','diff','--name-only',source,'HEAD','--','Sources','Package.swift','Brand','distribution','scripts','config','docs/screenshot-kit/demo-site'],text=True).strip()
subprocess.run(['ditto','-x','-k',str(folder/'ContextLens-1.0.0-arm64.zip'),str(temp/'unpacked')],check=True)
app=temp/'unpacked/ContextLens.app'
assert official.verify_bundle(app)['sourceCommit']==source
assert official.bundle_hash(app)==receipt['bundleInventorySHA256']
(out/'candidate-verified.json').write_text(json.dumps(dict(source=source,assetHashes=expected,bundleInventory=official.bundle_hash(app),officialPrepareRun=46408860320),indent=2))
print('Exact official candidate hashes, protected inputs, signatures and both containers verified. Original app extracted without modifications.')
