# Integrity Enterprise — v1.5.1

Completed 12 November 2026. Flutter release 1.5.1+8, package mw.integrity.business.
Signed APK: Integrity-Enterprise-v1.5.1.apk (37,548,369 bytes).
APK SHA256: 2de28be14d648734a7efa5f6287c57b3b67bd6613dc952fba04abf6e253fd205
Read docs/V1_5_1_PROGRESS.md and docs/PHONE_TEST_STEPS.md before continuing.

## Latest implementation
- Agent catalogue selling price is visible but disabled; discount is editable.
- Customer phone and Meeting Place are mandatory; customer name and Note optional.
- Branded receipt uses the supplied artwork, saved sale time in Malawi CAT, and a
  unique operation/receipt QR. The exact PNG pages are displayed, shared to WhatsApp
  and printed. Long receipts paginate without dropping items.
- Agent Record expense supports Transport, Lunch, Airtime and Other; Other requires
  a description. Account and attribution are fixed to the logged-in agent's held
  cash, with balance checks, offline queueing and idempotent synchronization.
- Previous stock acceptance, scoped dashboards, username login, optional email and
  owner-set temporary password workflows remain in place.

## Validation
55 Flutter tests pass; analyzer reports no issues. Twelve live authenticated SQL
acceptance assertions pass in a rollback-only transaction. Separate checks confirm
zero disposable users and businesses remain. Ten sample/long receipt PNG QR codes
were independently decoded. Evidence is in validation/auth-sync/ and
validation/screenshots/v1.5.1/. Native WhatsApp handoff and Android print still need
physical-phone testing; no customer messages were sent. WhatsApp may require the
user to select the recipient, and always requires them to tap Send.

## Backend already deployed — do not reapply
Project jpyudgybisrpojbatxuz. Latest migration is
20261111112838_integrity_agent_receipts_expenses_v151, applied 11 November 2026 and
confirmed 12 November. It adds sales.meeting_place and updates the checked command
for discounts, meeting place and agent expenses. The v1.5 delivery migration and
three earlier auth/shared-operation migrations remain applied. integrity-account
Edge Function v3 is unchanged. Real business rows and user passwords were untouched.
Existing advisor notices are documented in validation/auth-sync/security-v151.txt.

## Upgrade and recovery
Install the new APK over the existing app, without uninstalling or clearing data,
on all participating phones. Sync queued work first where possible. Older pending
agent sales without Meeting Place may require review/re-entry; queues are retained.
Synchronization runs while open and on resume; closed-app push is not implemented.
Receipt QR identifies a receipt; it is not a public verification website.

The source contains the original Android signing key: keep this checkpoint private.
Original signer SHA256:
adb81e1ec8edbd06c11562413fdc437015ba23ff82e6c55b07ad5a299057c83e
See validation/auth-sync/apk-release.json for final APK hash and package verification.
Source checkpoint identity: libfile_202ec4a8bea081919ef61eeb57e48ff3.
Final source save replaces version14 using its version guard. The new v1.5.1 APK is
a separate file; previous APKs remain available. Use native download links.
SDK/cache directories are excluded. docs/ANDROID_BUILD.md and tool/build/ describe
restoring the pinned build prerequisites. Flutter qr dependency is pinned to 3.0.2.
Historical v1.5 release notes: docs/V1_5_CONTINUATION_ARCHIVE.md.
