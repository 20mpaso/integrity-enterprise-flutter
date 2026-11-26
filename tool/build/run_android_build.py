"""Check installed prerequisites, then build with the original signing identity.

No SDK downloads or production database changes occur here.
"""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
from urllib.parse import urlparse

ROOT = Path(__file__).resolve().parents[2]
EXPECTED_CERTIFICATE = 'adb81e1ec8edbd06c11562413fdc437015ba23ff82e6c55b07ad5a299057c83e'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='Only check prerequisites')
    parser.add_argument('--offline-pub', action='store_true', help='Use the verified local package cache')
    parser.add_argument('--flutter-root', default=os.environ.get('FLUTTER_ROOT'))
    parser.add_argument('--java-home', default=os.environ.get('JAVA_HOME'))
    parser.add_argument('--android-sdk', default=os.environ.get('ANDROID_HOME') or os.environ.get('ANDROID_SDK_ROOT'))
    args = parser.parse_args()
    missing = []
    flutter = Path(args.flutter_root).expanduser() / 'bin/flutter' if args.flutter_root else None
    if flutter is None and shutil.which('flutter'):
        flutter = Path(shutil.which('flutter')).resolve()
    javac = Path(args.java_home).expanduser() / 'bin/javac' if args.java_home else None
    if javac is None and shutil.which('javac'):
        javac = Path(shutil.which('javac')).resolve()
    android = Path(args.android_sdk).expanduser() if args.android_sdk else None
    if not flutter or not flutter.is_file():
        missing.append('Flutter SDK 3.47.7: supply --flutter-root or FLUTTER_ROOT.')
    if not javac or not javac.is_file():
        missing.append('Full JDK 17 with bin/javac: supply --java-home or JAVA_HOME. A Java runtime is insufficient.')
    else:
        result = subprocess.run([str(javac), '-version'], capture_output=True, text=True)
        version = (result.stdout + result.stderr).strip()
        if result.returncode or not version.startswith('javac 17.'):
            missing.append('This release build requires JDK 17; selected compiler: ' + version)
    if android is None:
        missing.append('Android SDK: supply --android-sdk or ANDROID_HOME.')
    else:
        for relative in ('platforms/android-36/android.jar', 'build-tools/36.0.0/apksigner',
                         'ndk/28.2.13676358/source.properties', 'cmake/3.22.1/bin/cmake'):
            if not (android / relative).is_file():
                missing.append('Missing Android SDK component: ' + relative)
    for relative in ('android/integrity-release.jks', 'android/signing.properties',
                     'android/gradlew', 'android/gradle/wrapper/gradle-wrapper.jar'):
        if not (ROOT / relative).is_file():
            missing.append('Missing release source: ' + relative)
    if missing:
        print('Build prerequisites are incomplete:', file=sys.stderr)
        for reason in missing:
            print(' - ' + reason, file=sys.stderr)
        return 2
    print('Build prerequisites found.', flush=True)
    if args.check:
        return 0
    environment = os.environ.copy()
    java_home = javac.resolve().parents[1]
    environment.update(JAVA_HOME=str(java_home), ANDROID_HOME=str(android.resolve()),
                       ANDROID_SDK_ROOT=str(android.resolve()), CI='true', BOT='true',
                       FLUTTER_SUPPRESS_ANALYTICS='true', DASH__SUPPRESS_ANALYTICS='true')
    environment['PATH'] = str(java_home / 'bin') + os.pathsep + environment.get('PATH', '')
    flutter_root = flutter.resolve().parents[1]
    environment.update(FLUTTER_ROOT=str(flutter_root), FLUTTER_ALREADY_LOCKED='true')
    dart = flutter_root / 'bin/cache/dart-sdk/bin/dart'
    snapshot = flutter_root / 'bin/cache/flutter_tools.snapshot'
    command = [str(dart), str(snapshot), '--no-version-check'] if dart.is_file() and snapshot.is_file() else [str(flutter)]
    proxy = urlparse(environment.get('HTTPS_PROXY', ''))
    if proxy.hostname:
        if proxy.username or proxy.password:
            raise SystemExit('Configure authenticated Java proxy access outside this helper.')
        gradle_home = Path(environment.get('GRADLE_USER_HOME', str(Path.home() / '.gradle')))
        gradle_home.mkdir(parents=True, exist_ok=True)
        properties = gradle_home / 'gradle.properties'
        lines = properties.read_text().splitlines() if properties.exists() else []
        lines = [line for line in lines if not line.startswith(('systemProp.http.proxy', 'systemProp.https.proxy'))]
        for protocol in ('http', 'https'):
            lines.extend([f'systemProp.{protocol}.proxyHost={proxy.hostname}',
                          f'systemProp.{protocol}.proxyPort={proxy.port or 80}'])
        truststore = Path('/etc/ssl/certs/java/cacerts')
        if truststore.is_file():
            lines = [line for line in lines if not line.startswith('systemProp.javax.net.ssl.trustStore=')]
            lines.append('systemProp.javax.net.ssl.trustStore=' + str(truststore))
        properties.write_text('\n'.join(lines) + '\n')
    # ZIP extraction may not retain Unix executable bits.
    wrapper = ROOT / 'android/gradlew'
    wrapper.chmod(wrapper.stat().st_mode | 0o100)
    subprocess.run(command + ['pub', 'get', '--enforce-lockfile'] + (['--offline'] if args.offline_pub else []),
                   cwd=ROOT, env=environment, check=True)
    subprocess.run(command + ['build', 'apk', '--release', '--no-pub',
                    '--target-platform', 'android-arm,android-arm64'],
                   cwd=ROOT, env=environment, check=True)
    apk = ROOT / 'build/app/outputs/flutter-apk/app-release.apk'
    check = subprocess.run([str(android / 'build-tools/36.0.0/apksigner'),
                            'verify', '--print-certs', str(apk)],
                           env=environment, capture_output=True, text=True, check=True)
    if EXPECTED_CERTIFICATE not in check.stdout.lower():
        raise SystemExit('APK signature differs from the original app; do not distribute.')
    print('APK signature matches the original app: ' + str(apk))
    print('Candidate only: database activation is complete; multiple-device acceptance remains required.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
