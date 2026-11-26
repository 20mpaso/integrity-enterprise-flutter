# Integrity Enterprise — v1.5 complete

Release: Flutter 1.5.0+7, built and signed 9 November 2026.
APK: Integrity-Enterprise-v1.5.0.apk (35,182,713 bytes).
Package: mw.integrity.business. Original signing certificate verified.
Android8/API26+, target36, ARM32+ARM64; backup and debug disabled.
APK SHA256: 8dea229968085395c207cf2bd746002d10d79a01182ac499b5b9f9fddb8ccb9d

## Implemented
- Sales agents now use the full styled workspace with own dashboard, cash held,
  stock, sales and activity; business funds/cost/profit and purchase controls hidden.
- Stock deliveries reserve sender stock and require destination acceptance before
  the recipient can sell. Main-store acceptance is owner/accountant only. Agents
  can send to another agent or main store. Reject releases reservations.
- Damage/loss from agents goes only to main store; owner/accountant approval writes
  off the units without adding damaged stock to usable store inventory.
- Bell notifications and Accept stock inbox use existing open/resume/Realtime sync.
- Agent sales: own location, required phone/note, optional customer, Bank/Airtel/
  Mpamba/own-held payments. Only held payments increase own held balance.
- Server-confirmed receipts IE-CM00001 etc use full-name initials and a serialized
  sequence shared by agents with the same initials. Offline references stay pending.
- Blank unnamed Customer and no receipt Payment line. Share creates PNG and opens
  WhatsApp with a best-effort customer number hint. Recipient selection may still be
  required; the user must tap Send. No unattended sending or closed-app push.
- v1.4.1 optional email, owner-set temporary passwords, eight-character password
  minimum and corrected first-login password flow are preserved unchanged.

## Verification
- 50 Flutter regression tests passed; additional visual capture test passed.
- Analyzer clean. Local PostgreSQL fixture tests pass old and v1.5 cases.
- 22 live isolated acceptance checks passed, including simultaneous sales by two
  same-initial agents, stock reservations/acceptance/rejection, damage permissions,
  cash isolation and required customer fields.
- All four disposable Auth users and the isolated test business removed; zero
  remain. Credentials deleted. No real customer messages or business records changed.
- Native WhatsApp handoff still needs physical-phone verification. Follow
  docs/PHONE_TEST_STEPS.md for several-user acceptance. No production load capacity
  measured; existing eight-user reconnect/twelve-user contention simulations pass.

## Live backend — do not reapply
Supabase project jpyudgybisrpojbatxuz. Migration
20261109125702_integrity_agent_deliveries_v15 is applied, after three prior migrations.
integrity-account Edge Function v3 remains unchanged.
New private delivery/counter tables have RLS and no anon/authenticated direct access.
Existing membership-helper security warnings and password-protection warning are
unchanged; intentional closed-table no-policy notices reviewed.

## Upgrade
Install v1.5 over the existing app without uninstalling/clearing data, on all phones.
Sync pending work before updating where possible. Old direct stock transfers and
agent sales without phone/note may need review/re-entry under v1.5 rules; queues are
not deleted. Historical business data is not rewritten. Login uses existing credentials.

## Recovery and source
Source identity: libfile_202ec4a8bea081919ef61eeb57e48ff3 (version12 before final save).
The next save replaces this same checkpoint. Deliver new APK as a separate item;
keep previous v1.4.1 APK libfile_ec71cb14ce8881918ca298952200d67c available.
Native ChatGPT Library download links solved the earlier missing-file issue.
Read README.md, docs/ANDROID_BUILD.md and docs/V1_5_PROGRESS.md.
The source contains the original signing key: keep it private and preserve it.
Build caches/SDKs are excluded; tool/build/ restores and verifies prerequisites.
No new Flutter packages were added. Dependencies remain locked.

Key changed source: lib/main.dart, delivery_page.dart, shared_page.dart,
shared_store.dart, ledger.dart, storage.dart, design.dart; native ReceiptImages.java,
ReceiptProvider.java, MainActivity.java and AndroidManifest.xml.
Backend migration, tool/verify_agent_live.py and tool/validate_agent_database.mjs
retain reproducible checks. validation/auth-sync/ contains logs and release evidence;
validation/screenshots/v1.5/ contains fixture-only agent UI captures.
Previous password release rationale is in docs/V1_4_1_CONTINUATION_ARCHIVE.md.
