"""Package private source and resume notes, excluding generated caches."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED
import sys

root = Path(__file__).resolve().parents[1]
out = Path(sys.argv[1]).resolve()
out.parent.mkdir(parents=True, exist_ok=True)
cache_names = {'.dart_tool', '.gradle', '.idea', '.cxx', '__pycache__',
               'test-output', 'node_modules', '.git', '.pub-cache', 'Pods', '.symlinks', 'DerivedData', 'xcuserdata'}
# Build helpers are source: never exclude a directory solely named "build".
generated_roots = ('build/', 'android/build/', 'android/app/build/', 'ios/Flutter/ephemeral/', 'ios/Flutter/Flutter.framework/', 'ios/Flutter/App.framework/')
required = ('CONTINUE_HERE.md', 'pubspec.yaml', 'pubspec.lock',
            'tool/build/run_android_build.py', 'android/integrity-release.jks',
            'android/signing.properties', 'lib/cloud_auth.dart',
            'lib/shared_store.dart')
for name in required:
    if not (root / name).is_file():
        raise SystemExit(f'Missing required checkpoint file: {name}')
with ZipFile(out, 'w', ZIP_DEFLATED) as archive:
    for path in sorted(root.rglob('*')):
        relative = path.relative_to(root)
        if (not path.is_file() or path.resolve() == out
                or any(part in cache_names for part in relative.parts)
                or relative.as_posix().startswith(generated_roots)
                or path.name in {'local.properties', '.flutter-plugins-dependencies', 'Generated.xcconfig', 'flutter_export_environment.sh'}
                or path.suffix in {'.iml', '.pyc'}):
            continue
        archive.write(path, Path('IntegrityEnterpriseFlutter') / relative)
print(out)
