# Android release candidate build

On Linux x64 with Python3 and PyYAML, run:

```sh
python3 tool/build/restore_toolchain.py
```

Set FLUTTER_ROOT, JAVA_HOME and ANDROID_HOME to the restored tools/flutter,
tools/jdk-17 and tools/android-sdk absolute paths. Then run:

```sh
python3 tool/build/run_android_build.py --offline-pub
python3 tool/build/verify_apk.py
```

The restore helper verifies official archives, preserves NDK symbolic links,
restores exact locked pub packages, and prepares the Flutter/Gradle caches.
The build helper checks prerequisites, refreshes proxy host/port from the current
environment without storing credentials, builds ARM32+ARM64 and verifies the
original signing certificate. The verification script also checks package,
version, SDK levels, permissions, backup/debug flags and native architectures.

Output: build/app/outputs/flutter-apk/app-release.apk. Preserve the original
package and signing key. Keep the source archive private. Never disable TLS.
The current build and test evidence is in validation/auth-sync/. Actual
multiple-phone acceptance remains required. Do not reapply the live migration.
