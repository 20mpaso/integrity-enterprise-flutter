# Integrity Enterprise — v1.5.2

Release source completed 13 November 2026 (Malawi CAT). Version 1.5.2+9,
package mw.integrity.business, original signing key retained.

## Latest changes
- More → Manage locations appears immediately after Manage users for the owner,
  and is also available to accountants. Sales agents have no location management.
- Locations have District Name and Abbreviation (normalized uppercase, 1–6 letters).
  District names and abbreviations are unique within a business. Add/edit online.
- User create/edit has Location immediately after Phone. New UI requires a selection.
  Existing unassigned users and old clients continue working; omission does not
  clear an assigned location. User administration remains owner-only.
- New agent receipts use IE-LLCM0001 (location abbreviation + initials + at least
  four digits). Equal prefixes share a serialized counter; retries do not allocate
  twice. Counters never reset. Existing receipts are immutable. Unassigned agents
  retain the old receipt format until assigned; offline receipts remain pending.
- Delete user appears beside Edit user and Reset password for manageable users.
  Confirmation reminds owner to sync devices first. Owner/self/multi-business
  accounts are protected. History checks include relational references, stock
  custody/deliveries of any status, held accounts and JSON audit/operation trails.
  Deleted/reversed transactions still count as history. A zero balance is insufficient.
- Service preflight plus profile/member BEFORE DELETE triggers repeat history checks
  under business locks during actual Auth deletion, protecting the intervening race.
  Users with history must be deactivated instead. Unsynced device-only records cannot
  be inspected by the server; ensure every relevant phone syncs before deletion.

## Validation and limitations
All 59 Flutter tests passed; analyzer clean. Local PostgreSQL migrations/regressions
passed. Live rollback-only SQL acceptance passed all 23 assertions, including role
checks, same-prefix receipt allocation, unchanged history, user location create/edit,
unused-user deletion and late delivery blocking deletion. Deno type check passed.
Evidence: validation/auth-sync/*v152* and validation/auth-sync/apk-release.json.

Additional persistent HTTP acceptance was blocked by automatic approval review;
it was not executed or retried. Its isolated setup owner/business were removed and
zero remaining rows confirmed. Credentials removed from scratch. No real business
rows or passwords changed. API end-to-end and real-device acceptance remain to be
performed with permission/test accounts. No unattended WhatsApp messages sent.

## Live backend already deployed — DO NOT REAPPLY
Project jpyudgybisrpojbatxuz. Migration
20261112231612_integrity_locations_safe_user_deletion_v152 was deployed (UTC migration
name; 13 November Malawi date). integrity-account Edge Function is active at version4.
Latest migration adds private business_locations, membership.location_id, service-only
location/member/deletion RPCs, history protection triggers and revised receipt prefix.
Prior migrations remain applied. Security review: existing warnings unchanged; one
additional intentionally closed RLS/no-policy location table notice. No direct client
access to location table or new administrative functions.

## Build and recovery
Install v1.5.2 over the app without uninstalling or clearing storage, on all phones.
More → Manage locations → add districts; then Manage users → Edit user → Location.
Historical receipts keep their old numbers. All earlier password, expense, offline
queue, stock acceptance and receipt image functionality is retained.
Source checkpoint: libfile_202ec4a8bea081919ef61eeb57e48ff3, version15 before this save.
Replace it using the known version guard; preserve previous APK downloads.
The ZIP includes the original signing key: keep it private. Build caches/SDKs excluded.
See docs/ANDROID_BUILD.md, docs/PHONE_TEST_STEPS.md and docs/V1_5_2_PROGRESS.md.
Original certificate SHA256:
adb81e1ec8edbd06c11562413fdc437015ba23ff82e6c55b07ad5a299057c83e

Final APK: Integrity-Enterprise-v1.5.2.apk (37,646,857 bytes).
SHA256: 58c7ed33763b344f09e821aa1576e693a2f31c203fed07c7ef1196b942bc7ebd
Package/version/original certificate/API26+ and ARM32/ARM64 verified.
