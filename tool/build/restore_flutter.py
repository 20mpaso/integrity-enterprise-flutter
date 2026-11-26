"""Restore only pinned Flutter for shared-code checks and iOS project generation on Linux."""
import json, os, subprocess
from restore_toolchain import ROOT, TOOLS, DOWNLOADS, fetch, install, pub_cache
os.environ.update(DASH__SUPPRESS_ANALYTICS='true', FLUTTER_SUPPRESS_ANALYTICS='true', CI='true')
DOWNLOADS.mkdir(parents=True, exist_ok=True)
r=json.loads(fetch('https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json'))
f=next(x for x in r['releases'] if x['version']=='3.47.7' and x['channel']=='stable')
install((r['base_url']+'/'+f['archive'],'flutter.tar.xz','sha256',f['sha256'],TOOLS/'flutter'))
pub_cache([ROOT/'pubspec.lock',TOOLS/'flutter/packages/flutter_tools/pubspec.lock'])
subprocess.run([str(TOOLS/'flutter/bin/cache/dart-sdk/bin/dart'),'pub','get','--offline'],cwd=TOOLS/'flutter/packages/flutter_tools',check=True)
print('Flutter ready: '+str(TOOLS/'flutter'))
