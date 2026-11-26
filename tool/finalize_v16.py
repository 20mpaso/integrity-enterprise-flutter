"""Package verified v1.6 outputs after verify_apk.py succeeds."""
from pathlib import Path
import hashlib,json,shutil,subprocess,sys
root=Path(__file__).resolve().parents[1]
out=root.parents[1]/'deliverables'
report=json.loads((root/'validation/auth-sync/apk-release.json').read_text())
apk=root/'build/app/outputs/flutter-apk/app-release.apk'
assert report['version']=='1.6.0' and report['version_code']==10 and report['original_signer_verified']
assert report['sha256']==hashlib.sha256(apk.read_bytes()).hexdigest()
out.mkdir(exist_ok=True)
shutil.copy2(apk,out/'Integrity-Enterprise-v1.6.0.apk')
shutil.copy2(root/'validation/auth-sync/report-v16-sample-1.png',out/'Integrity-Daily-Report-v1.6-Preview.png')
p=root/'CONTINUE_HERE.md';s=p.read_text()
s=s.replace('v1.6 — recovery checkpoint 18 November 2026','v1.6 — completed 18 November 2026')
s=s.replace('Current: all 67 Flutter tests pass; analyzer clean; report preview visually reviewed.\nPending: finish Android compilation, verify original certificate, save final APK/source.', 'Release complete: all 67 Flutter tests pass; analyzer clean; report preview visually reviewed.\nAPK built with original signing identity, version 1.6.0 (10), Android 8+, ARM32/ARM64.\nPackage mw.integrity.business; SHA256: '+report['sha256']+'.\nBuild evidence: validation/auth-sync/build-v16.txt and apk-release.json.\nSee V1.6-QUICK-START.md for upgrade, report and payment-photo workflows.')
p.write_text(s)
subprocess.run([sys.executable,str(root/'tool/package_source.py'),str(out/'Integrity-Login-Sync-Checkpoint.zip')],check=True)
print(json.dumps({'apk_bytes':report['bytes'],'source':str(out/'Integrity-Login-Sync-Checkpoint.zip')},indent=2))
