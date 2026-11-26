# Integrity Enterprise Supabase connectivity checkpoint

User wants a two-device live connectivity test before adding login, and persistent checkpoints for resets.

Base: signed Flutter 1.2.0+3. Current candidate: 1.3.0+4, same package mw.integrity.business and original signing key. Ledger/storage/native file implementation remains local and unchanged. The added Android INTERNET permission and More > Live connection test page are opt-in. No login feature added.

Project: https://jpyudgybisrpojbatxuz.supabase.co. Publishable client key is in lib/cloud_probe.dart; no service/secret key was supplied or needed. Supabase Dart SDK pinned 2.16.5.

Verified live 28 Oct 2026: auth settings HTTP200; products selected known columns HTTP200; businesses.id HTTP200 with no visible rows; businesses.name HTTP400 column missing. REST OpenAPI root HTTP401 requires secret key, so no full schema inspection is possible with this client key. Anonymous Auth sign-in is disabled. Do not bypass business RLS or ask to embed a secret key.

Two independent Python WebSocket clients successfully exchanged a unique synthetic signal in 34ms. Two independent official Dart SDK clients also succeeded (77ms). See validation/supabase. No business records were written. Broadcast is ephemeral and does NOT prove database persistence.

New lib/cloud_probe.dart manages separate signal and database channels, peer acknowledgements, monotonic counter revisions, reconnect/error states and no automatic write retry. lib/connection_page.dart presents both tests. BusinessStore is unchanged. Unit/widget tests in test/cloud_probe_test.dart.

supabase/01_connection_test.sql creates only an isolated single-row synthetic test counter, SELECT-only anonymous RLS, bounded atomic increment RPC, 48h expiry and Realtime publication membership. It has NOT been executed against the user's project. The publishable key cannot execute DDL. The user must run this script in SQL Editor. After that, run dart run tool/verify_supabase_live.dart --database to verify A RPC write -> B realtime event -> fresh REST read; install APK on two phones and repeat. Physical phones have not been tested here.

supabase/02_schema_inspection.sql is read-only and returns columns/types/generated fields, constraints, RLS, policies, grants, RPC definitions, triggers, indexes, views and Realtime publication membership. User should return its JSON result before production transaction mapping. Their attached table report is conversation-based and contains unverified expected fields, so do not assume column names/status enums or write generated totals.

supabase/03_remove_connection_test.sql removes only test objects after testing. No business table is modified.

Checkpoint status: application source implemented; all 25 automated tests pass and analyzer is clean. Live two-client signal probes pass. Release APK built successfully; package/versionCode4/INTERNET/ARM32/ARM64 and original signature were verified. See validation/build-results.txt and validation/apk-verification.txt. Next user action is to run supabase/01_connection_test.sql and return the output of supabase/02_schema_inspection.sql. Then run the persisted counter end-to-end test before business-table integration. Never call full business sync complete: it remains a separate server-authoritative mapping step requiring verified RPCs, membership, concurrency/idempotency and correct money-unit handling.

Toolchain: Flutter3.47.7/Dart3.13.5, Java17, Gradle9.3.1, Android36, NDK28.2.13676358, CMake3.22.1. Set BOT=true CI=true FLUTTER_SUPPRESS_ANALYTICS=true. Source packaging: python3 tool/package_source.py output.zip. Source includes signing key; keep private. Toolchain and build files can be regenerated; checkpoint/source plus notes are the durable work.

Durable identities: source libfile_6b994483c6988191bbf3908105b970a3; APK libfile_60b4e57f52188191b93a1e83b3730c8c; connectivity checkpoint libfile_e7e268375ec48191acdd60804daf2ef2. Resolve current versions before replacement. The attached report was Integrity_Enterprise_Database_Tables_Report.docx (libfile_25cecd4074f481919c1d7abc21f9881e).
