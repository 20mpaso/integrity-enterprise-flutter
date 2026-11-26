# Integrity Enterprise Supabase test

The project accepts the supplied publishable key, and two independent clients successfully exchanged a live Realtime signal. This confirms connectivity and live message delivery. It does not yet confirm shared business records or a persisted database update.

## Install the test build

Back up your business records first. Install Integrity Enterprise Flutter v1.3 over the existing app on both Android phones. Do not uninstall the existing app or clear its data. The package and signing key are retained. Each phone keeps its current local business records.

Open More → Live connection test on both phones while both have internet access. The generated session codes should be different. Keep both screens open.

## Test live delivery now

1. Wait for Connected under Live signal on both phones.
2. On phone A, tap Send test signal.
3. Phone B should increase Received. Phone A should increase signals confirmed by another device.
4. Repeat from B to A.

Sent means the server accepted a signal. It is deliberately separate from confirmation by another device. Signal counts are temporary and restart when the screen reconnects. This is a public synthetic test channel; do not put business or personal information in it.

## Enable and test saved database updates

1. In the Supabase dashboard for jpyudgybisrpojbatxuz, open SQL Editor and run the complete 01_connection_test.sql file. The publishable app key cannot apply this schema migration.
2. The script creates only public.integrity_connection_probe and integrity_bump_probe. It leaves existing business tables and their policies alone. Anonymous clients can read the active test row and call its increment function; direct table writes are not granted. It expires after 48 hours and stops after 10,000 increments.
3. Tap Reconnect on both phones. The saved counter should load, and the database listener should become connected.
4. On phone A, tap Increase shared test counter. Phone B should change without tapping Refresh. Its Remote updates received here value should increase.
5. Repeat in the opposite direction. If both phones tap together, both increments should be retained by the database's atomic update.
6. Leave and reopen the test screen. The shared number should remain. This fresh read verifies persistence separately from live delivery.
7. If saving times out, refresh before retrying. A timed-out request may already have committed; the app never automatically repeats a write.

If signals work but the counter does not, confirm the SQL completed in the correct project, its 48-hour window is still active, and the test table belongs to supabase_realtime. Then reconnect. Manual Refresh alone proves reads, not live database updates. Running setup again renews access without resetting the number. At the 10,000 limit, remove and recreate only the test objects if another test window is needed.

Run 03_remove_connection_test.sql after testing. It removes only the synthetic test function/table and its publication membership.

## Exact business schema needed next

The supplied report is a conversation-based inventory, not a database export. Live inspection already found that businesses.name is missing. The listed products id/business_id/purchase_price/selling_price/is_active columns are accepted by the REST API, but a zero-row response does not prove whether data is absent or hidden by RLS.

Run 02_schema_inspection.sql in SQL Editor and send its single JSON result. It exports schema/permissions/function definitions, not customer or financial rows. Keep this technical export private, since function definitions can contain internal implementation details.

Before shared business posting, map the Flutter integer-tambala amounts to actual database numeric units, use server-generated totals, verify business membership and agent identity, and inspect the existing transactional functions and triggers. Atomic server-side posting, idempotency, stock concurrency and receipt sequencing must be verified before replacing the local ledger. Do not disable RLS or add anonymous write policies to financial tables just to make the test pass.

## What was verified here

- HTTP reachability and acceptance of the publishable key.
- Two independent Python WebSocket clients exchanged a unique signal: 34 ms observed.
- Two independent official Supabase Dart SDK 2.16.5 clients exchanged a unique signal: 77 ms observed.
- No business records were modified by these probes.
- All 25 automated accounting, workflow and new connectivity-controller/layout tests passed. The analyzer reported no issues.
- The SQL setup has not been executed on the live project. Persisted-counter realtime remains pending that setup and test.
- No physical phone installation or network lifecycle test was performed here.

The source contains tool/verify_supabase_live.dart. Run dart run tool/verify_supabase_live.dart for signals; add --database only after applying setup to test RPC write → second-client Realtime event → fresh REST read.

Official references: https://supabase.com/docs/guides/getting-started/api-keys and https://supabase.com/docs/guides/realtime/postgres-changes
