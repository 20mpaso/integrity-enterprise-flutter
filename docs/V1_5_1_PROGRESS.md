# v1.5.1 implementation and validation

Completed source changes and validation on 12 November 2026, from checkpoint14.
Version 1.5.1+8 uses the original application ID and Android signing key.

## Source
- lib/entry.dart: disabled fields and conditional Other detail form.
- lib/main.dart: visible disabled agent price, editable discount, mandatory Meeting
  Place immediately after phone, optional Note, canonical receipt UI/share/print.
- lib/delivery_page.dart: agent Record expense form, fixed account and attribution.
- lib/shared_store.dart and ledger.dart: scoped expense queueing, balances and
  discount/price/meeting validation compatible with offline and multiuser sync.
- lib/receipt_design.dart: supplied header/footer artwork, dynamic receipt fields,
  date/time (CAT), unique receipt QR, wrapped/paginated items and identical PNG pages
  for preview, WhatsApp and print. QR is an identifier, not a verification URL.
- Android ReceiptImages/ReceiptPrintAdapter/MainActivity: canonical PNG sharing and
  PDF print adapter. PdfDocument is explicitly closed in finally (not AutoCloseable).
- qr 3.0.2 is pinned in pubspec and lockfile.

## Backend already deployed
supabase/migrations/20261111112838_integrity_agent_receipts_expenses_v151.sql was
applied on 11 November; history confirmed 12 November. Do not apply it twice.
It adds sales.meeting_place, allows valid agent discounts, checks catalogue price,
requires Meeting Place, makes Note optional, and authorizes expenses only against
the agent's own held cash with one of four categories. Other requires detail.
Business locking, idempotency, existing role/session checks and RLS are preserved.
No existing business rows were rewritten. Existing auth/password settings unchanged.

## Evidence
- validation/auth-sync/flutter-v151.txt: all 55 Flutter tests passed.
- validation/auth-sync/analyze-v151.txt: no issues found.
- validation/auth-sync/sql-v151.txt: earlier local SQL fixtures passed.
- validation/auth-sync/live-agent-v151.json: 12 live rollback-only assertions passed
  through integrity_command and integrity_snapshot under authenticated roles.
  Invalid price/discount/meeting, cross-agent/account spoof, Other detail, overdraft,
  expense retry dedup, scoped balances and normalized data persistence are covered.
- tool/prepare_agent_v151_live.py preserves the disposable live fixture transaction;
  no real account password is used or changed. Follow-up counts verified zero users
  or businesses remain. Never reset a real user's password for test access.
- validation/auth-sync/qr-v151.json: all 10 PNG pages decode with zxing-cpp; every page
  of one receipt has that receipt's same unique operation/receipt identity.
- validation/screenshots/v1.5.1/: generated fixture images, not real customer sales.
- validation/auth-sync/build-v151.txt and apk-release.json: final signed build and
  original signer/package/API/ABI verification. Android8+, ARM32/ARM64, target36.

## Remaining device acceptance
Use docs/PHONE_TEST_STEPS.md with several phones. Verify WhatsApp/WhatsApp Business
recipient handoff, actual Send and native printing. These cannot be claimed from
Flutter tests. No production capacity benchmark has been performed. Existing sync
runs while the app is open and on resume. Pending pre-update sales without Meeting
Place may need review/re-entry. Update all devices without uninstalling/clearing data.

## Durable recovery
CONTINUE_HERE.md is the entry point. Source checkpoint keeps original signing key;
keep it private. Final source upload replaces saved version14 with a guarded write.
Use tool/package_source.py; generated build directories and toolchains are excluded.
