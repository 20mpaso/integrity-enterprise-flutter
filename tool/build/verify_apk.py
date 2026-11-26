"""Verify the release candidate's package, permissions, ABIs and original signer."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import zipfile

root = Path(__file__).resolve().parents[2]
apk = root / 'build/app/outputs/flutter-apk/app-release.apk'
sdk = Path(os.environ['ANDROID_HOME']) / 'build-tools/36.0.0'
validation = root / 'validation/auth-sync'


def output(command, name):
    result = subprocess.check_output(command, text=True)
    (validation / name).write_text(result)
    return result


badging = output([str(sdk / 'aapt'), 'dump', 'badging', str(apk)], 'apk-badging.txt')
manifest = output([str(sdk / 'aapt'), 'dump', 'xmltree', str(apk), 'AndroidManifest.xml'], 'apk-manifest.txt')
signature = output([str(sdk / 'apksigner'), 'verify', '--verbose', '--print-certs', str(apk)], 'apk-signature.txt')
assert "package: name='mw.integrity.business'" in badging
assert "versionCode='12'" in badging and "versionName='1.7.0'" in badging
assert "sdkVersion:'26'" in badging and "targetSdkVersion:'36'" in badging
assert "uses-permission: name='android.permission.INTERNET'" in badging
assert any('android:allowBackup' in line and line.rstrip().endswith('0x0') for line in manifest.splitlines())
assert not any('android:debuggable' in line and not line.rstrip().endswith('0x0') for line in manifest.splitlines())
assert 'android.permission.POST_NOTIFICATIONS' in badging
assert 'NotificationPollService' in manifest
assert 'PaymentCameraProvider' in manifest and 'android.media.action.IMAGE_CAPTURE' in manifest
assert 'android.permission.READ_EXTERNAL_STORAGE' not in badging
assert 'adb81e1ec8edbd06c11562413fdc437015ba23ff82e6c55b07ad5a299057c83e' in signature.lower()
with zipfile.ZipFile(apk) as archive:
    abis = sorted({name.split('/')[1] for name in archive.namelist() if name.startswith('lib/') and name.endswith('.so')})
assert abis == ['arm64-v8a', 'armeabi-v7a'], abis
assert apk.stat().st_size < 150_000_000, 'Unexpected APK size; inspect native stripping'
report = {'package': 'mw.integrity.business', 'version': '1.7.0', 'version_code': 12,
          'bytes': apk.stat().st_size, 'sha256': hashlib.sha256(apk.read_bytes()).hexdigest(),
          'min_sdk': 26, 'target_sdk': 36, 'abis': abis, 'original_signer_verified': True,
          'backup_disabled': True, 'debuggable': False}
(validation / 'apk-release.json').write_text(json.dumps(report, indent=2) + '\n')
print(json.dumps(report, indent=2))
