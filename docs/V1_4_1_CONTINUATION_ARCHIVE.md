

Current release: Flutter 1.4.1+6, built and signed 5 November 2026.
APK: Integrity-Enterprise-v1.4.1.apk. Source checkpoint identity:
libfile_202ec4a8bea081919ef61eeb57e48ff3 (previous saved version 10).

## Current task completed in code
User requested optional email, owner-entered temporary passwords on create/reset,
eight-character minimum without composition rules, and automatic entry after
first-login personal password confirmation. Fixed the reported repeating prompt.

Root cause confirmed in live Auth logs: updateUserById invalidates the old session;
the following global signOut returned session_not_found (403), so the old endpoint
never cleared must_change_password. The endpoint now obtains a fresh session,
conditionally clears the flag against the reset timestamp, and returns the session.
It rechecks live session after reading the reset timestamp; a concurrent owner reset
cannot be cleared by the earlier request. Flutter installs/saves the new session
before opening the business and returns expired requests to login instead of looping.

Email omission creates a private UUID Auth address under username.integrity.invalid,
hidden from the users list. No email is needed for login. Owner create/reset accepts
an entered password without returning it or persisting it locally. Password inputs
preserve whitespace and require eight Unicode code points; no composition rule.
Create form field is below Phone. Reset form includes confirmation. First-login
screen has New Password, Confirm Password and Login. Other devices sign in again.

## Verification / release
- 45 Flutter tests passed; analyzer clean. Six new regressions cover automatic
  first-login entry, expiry, secure-save failure, optional email/password whitespace,
  confirmation and owner reset. Previous eight-user/twelve-user sync tests still pass.
- Edge TypeScript check passes. Live isolated QA: 22 assertions pass on edge v2;
  final v3 recheck (including the second live-session check) also passed all 22.
  All three disposable QA accounts and the separate QA business were removed.
- APK: version1.4.1/code6, mw.integrity.business, Android8+/API26, target36,
  ARM32+ARM64, 35,149,657 bytes, SHA256
  4c0d9999ee84994a65a2f8fe9878d15b84c555b5240d60796a196fdec0d442b6.
  Original signer verified; INTERNET present, backup/debug disabled.
- Evidence: validation/auth-sync/*v1.4.1* and apk-release.json.
- Live server changes: integrity-account Edge Function v3 ACTIVE; verify_jwt=false
  is intentional for username login. Other actions verify Auth and live sessions.
  No new migration or Auth configuration change was needed. Plain eight-character
  passwords were verified against the real Auth service. Existing staff untouched.

## Live activation — do not reapply
Project jpyudgybisrpojbatxuz. Migrations20261031023646,20261031092810 and
20261101043745 are live. User previously approved activation. Shared migration SHA256
3c3dec804c7b7225302a6bb00595185fe56d20c05b107fc23a6235e23e3384d7.
User explicitly requested this password correction; no additional approval needed.
Do not reset existing owner/staff passwords for testing. QA was isolated in its own
business and disposable accounts; clean only exact fixture IDs if interrupted.
QA fixture credentials were removed after cleanup; no test credentials are archived.

## Install / next real-phone check
Install as an update without uninstalling or clearing app data. Use existing owner
credentials privately. Older v1.4 clients should update before creating/resetting
users because those requests now require the entered temporary password.
Follow docs/PHONE_TEST_STEPS.md. A previously stuck user may sign in with the last
password they saved and finish a new change, or the owner can reset with a chosen
temporary password if necessary. Real-phone verification of these new screens is
still needed; live API and Flutter widget tests passed.

## Saved foundations / limits
Username login and role-based workflows; encrypted account-scoped session/cache/outbox.
Multiple users/devices supported with no two-phone limit. Server business commands
serialize and deduplicate UUIDs; Realtime refresh, retry while open and on resume.
First login/download requires internet. Verified offline lease seven days; uploads
recheck permissions. Closed/force-stopped background delivery is not implemented.
Full snapshots may need incremental sync as history grows. No capacity claim.
Original phone records preserved but not automatically uploaded; owner export exists.
Never reset real business data for tests. Keep source private: original signing key.

## Rebuild / storage
Restore with python3 tool/build/restore_toolchain.py (Python3+PyYAML, Linuxx64).
Set FLUTTER_ROOT/JAVA_HOME/ANDROID_HOME to tools/flutter,tools/jdk-17,tools/android-sdk.
Run tool/build/run_android_build.py --offline-pub and tool/build/verify_apk.py.
Use the full JDK17 and preserve NDK ZIP symlinks. Never disable TLS.
The source archive excludes SDKs/build caches but includes reproducible build helpers.
Keep original v1.3 files and v1.4.0-rc.1 APK unchanged.
Use native ChatGPT Library download links: the previous sandbox APK link expired.
