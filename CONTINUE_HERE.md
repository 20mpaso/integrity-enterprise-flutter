# Current task — iOS feature preparation, 24 November 2026

Apple native implementations and Xcode project added; see docs/IOS_SETUP.md.
Source remains v1.7.0+12; previously delivered Android APK unchanged.
78 Flutter tests pass and analyzer clean. Swift syntax/project structure checked.
NO iOS compilation, native XCTest execution, signing or IPA completed on Linux.
Next: run tool/build/check_ios_on_mac.sh with Flutter 3.47.7 and Xcode, resolve
compiler/device issues, run physical iPhone/iPad acceptance, then build/sign IPA.
Do not claim iOS device features have been tested until those checks run.

DeviceVault is the shared Dart name (old AndroidVault renamed); method channel
unchanged. iOS secure vault uses AES-GCM + device-only Keychain. Native Swift files
under ios/Runner implement camera/gallery, Files, sharing, PDF/AirPrint and local
notifications with BGAppRefreshTask. Share-sheet recipient selection is manual on
iPhone; background notification timing is controlled by iOS, NOT instant/APNs push.
User declined Firebase; do not suggest it. No backend changes or real reset made.
SDK downloads/generated files excluded from source ZIP. Android signer remains
private in this checkpoint. Preserve existing source Library identity when saving.

--- Previous release status (Android) ---

# Current status — v1.7.0, 24 November 2026

Implementation, deployment, signed APK build and package verification complete.
74 Flutter tests pass. Local PGlite migration/reset/notification tests pass. Nine
reset Edge mock cases pass. Analyzer clean; final renderer changes covered by passing full test suite. Updated source and previous signing key present.

Live Supabase migration: 20261124070346_integrity_reports_reset_v17.
Edge integrity-reset v1 deployed ACTIVE. No real business reset performed.
Read-only live verification: zero reset jobs, max reset_epoch zero, 26 sales, 9 members.
Invalid notification credential returns no data; GET reset endpoint refuses with 405.

Android notifications use JobScheduler periodic checks (15-minute minimum, Android may
postpone), encrypted scoped tokens, 7-day expiry renewed while app is in use; this is
NOT immediate push. User declined Firebase; do not suggest again. Real-device permission,
background delivery, gallery/camera and WhatsApp acceptance remain to be verified.
Reset Data is owner-only UI; only fixed cmulawuzi owner identity and password accepted.
Destructive business reset only on explicit in-app confirmation, NEVER during testing.

Build tool session may be gone after reset; rebuild via tool/build/run_android_build.py.
Restore SDKs with tool/build/restore_toolchain.py if missing. Use both
DASH__SUPPRESS_ANALYTICS=true and FLUTTER_SUPPRESS_ANALYTICS=true.
Deliver compatible signed APK plus updated source checkpoint. Keep ZIP private (signer).

--- Prior implementation history ---

# Integrity Enterprise v1.6.1 — completed 18 November 2026

Version 1.6.1+11. Built and verified with the ORIGINAL signing identity.
APK: Integrity-Enterprise-v1.6.1.apk; 37909457 bytes.
SHA256: c6288dd7872be913d09bae708de2a7e78a62ea857e236fe30ce57006d9edbc18
Package mw.integrity.business, Android 8+, ARM32/ARM64, backup disabled, non-debuggable.

## Delivered changes

- Agent More → Send Cash in Hand; amount, Bank/Airtel Money/Mpamba and required camera evidence; current held balance displayed. Offline queue persists cash/photo; reconnect retry deduplicates confirmed IDs before upload.
- Sending immediately reduces agent cash and credits internal in-transit balance. Owner/accountant notification → Receive posts destination credit exactly once. Permanent cash records.
- Received cash photo opens once globally across managers. Service-only atomic claim, Storage API download/remove, fenced finalization, no bytes returned before deletion succeeds. Managers cannot read the bucket directly. Cash record survives deletion. Network loss after deletion can prevent viewing; UI warns before opening. Sale-payment photos unchanged.
- Owner/accountant reports Daily/Weekly/Monthly/Yearly, movement-based opening/closing stock, damage breakdown and selected-agent report with full sections and activity notes. Cash sent counted once. More explanatory paragraph removed for agents. Manage Locations owner-only, enforced in UI/Edge/SQL.

## Deployed — DO NOT APPLY AGAIN

Migration 20261118122711_integrity_cash_receipts_reports_v161.
Edge integrity-cash-proof version1, integrity-account version5; both active.
Existing project jpyudgybisrpojbatxuz. Private bucket integrity-cash-proofs (JPEG, 1MiB).
Core private RPC functions wrapped with role/session checks; old core grants revoked.
Backend acceptance passed using rollback-only fixtures. No test users or records remain.

## Verification and limits

73 Flutter tests pass. Analyzer clean. Local PostgreSQL fixture tests pass.
Seven actual Edge handler mock cases pass. Deployed unauthenticated route returns401.
Live SQL cash acceptance passed and rolled back; production bucket/grants verified.
Original signer, version11, ABIs and manifest checked by tool/build/verify_apk.py.
Phone-sized cash/report screens visually reviewed; screenshots use fictional test data.
Physical camera/network and one-time cash-photo deletion/display need a real-phone check.
No real payment photo was consumed during testing. A successful one-time response is
at-most-once; it cannot guarantee delivery after an interrupted connection.

## Resume / build

See V1.6.1-QUICK-START.md. Source includes original signing material: preserve it.
Restore toolchain with tool/build/restore_toolchain.py; source outside transient tools.
Then pub get offline/enforce-lockfile, analyze, flutter test, run_android_build.py,
verify_apk.py. Package using tool/package_source.py; exclude SDKs/build caches.
Source Library identity libfile_202ec4a8bea081919ef61eeb57e48ff3: replace same item.
Current source upload version20 before this final replacement. APK is a NEW item.
Save returned final Library IDs/version externally; do not overwrite prior v1.6.0 APK.

## Previous completed release

# Integrity Enterprise v1.6 — completed 18 November 2026

Version 1.6.0+10. Source restored from v1.5.2 saved version16 after ephemeral reset.
App changes restored: agent reports daily/weekly/monthly, report PNG WhatsApp sharing,
checkout transaction location, private camera payment proof and owner/accountant viewer.
Production migration 20261117135750_integrity_agent_reports_payment_proof_v16 is ALREADY DEPLOYED.
It was recovered verbatim from migration history; DO NOT apply it twice.
Original signing key preserved; do not print signing.properties or replace the key.

Release complete: all 67 Flutter tests pass; analyzer clean; report preview visually reviewed.
APK built with original signing identity, version 1.6.0 (10), Android 8+, ARM32/ARM64.
Package mw.integrity.business; SHA256: dcc4a612b8122889e5c3b61b321bcd79d5866b27e573610e6d82efb9f88949ea.
Build evidence: validation/auth-sync/build-v16.txt and apk-release.json.
See V1.6-QUICK-START.md for upgrade, report and payment-photo workflows. Prior turn's live SQL acceptance
passed with all fixtures rolled back, but local logs and unfinished APK were lost.
Toolchain restoration runs via tool/build/restore_toolchain.py outside source.

Reports use server-confirmed dates in Malawi CAT; pending operations excluded.
Opening stock uses movements strictly before period start; closing uses all through end.
Transfer reversals/refunds retain original-day history and affect correction date.
Photo bytes are separate encrypted vault files; upload before sale RPC; retries preserve
operation body/hash and compare duplicate-upload bytes. No overwrites/deletes by clients.
Private Storage bucket integrity-payment-proofs: JPEG max1MiB; own uploader or same-business
owner/accountant read; only own uploader can insert. No public paths/signed links embedded.
New sale location required and bank/airtel/mpamba proof required for agents at server.
Old queued sales missing fields remain retained and rejected: review via Sync status;
do not uninstall or clear data. Upgrade every phone, including owner/accountant viewer.
WhatsApp recipient jid is best-effort; some versions show picker. Physical camera and
WhatsApp checks still needed. Daily sharing requires current sync, pendingCount zero.

See validation/auth-sync/CONTINUE-v152.md for prior setup details and signing identity.

## 2026-11-23 v1.7 IN PROGRESS (not released)
Source edits: plain receipt QR; assigned transaction location; camera/gallery proof;
shared green report renderer and weekly sharing; owner-only Reset Data UI and
service-only reset Edge + new migration. New migration NOT deployed or fully tested.
Reset must never be executed against real business during development.
Privilege: cmulawuzi UUID dd33f35f-ec93-4bed-8181-a099e5ba65ad only, password required.
Reset epoch blocks pre-reset offline operations. Cleanup uses Auth/Storage APIs.
Remaining: reset tests/idempotent retry review; Android tray notifications;
full Flutter/native tests, backend deployment, signed APK. Firebase connection was
DECLINED by user: do not suggest it again. Reliable closed-app push is unavailable;
state limitation explicitly; optional Android tray updates on existing sync possible.
Toolchain restore running; platform-tools refreshed to official 37.0.3.
Workspace /workspace/scratch/61db85cbdb30/work/IntegrityEnterpriseFlutter.
Original release signing key remains in android/; never print passwords.

## 2026-11-24 recovered final v1.7 implementation (validation pending)
Recovered post-checkpoint improvements after environment reset: resumable reset
request IDs, hashed rate-limit key, local PostgreSQL reset tests, Edge mock tests,
offline epoch test. Added Android JobScheduler notification polling every 15 minutes
(subject to Android delay, permissions, force-stop/battery restrictions). Credentials
are session-scoped hashes on server, expire after 7 days, renewed when app is opened.
No Firebase plugin: user declined. This is NOT immediate real-time push.
Migrations/Edge have NOT been deployed yet. Prior attempt blocked by usage-limit
review failure; retry now after local tests. Do not execute a real reset.
All current source is in this ZIP; SDKs restored separately via restore_toolchain.py.
Use DASH__SUPPRESS_ANALYTICS=true and FLUTTER_SUPPRESS_ANALYTICS=true for all Flutter commands.
