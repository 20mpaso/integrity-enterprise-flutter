# Integrity Enterprise — username login and offline sync checkpoint

Saved 31 October 2026 (Africa/Johannesburg). This is an implementation checkpoint, NOT a completed login/sync release.

## Current goal and controlling requirements

The latest direct user request is: username/password login (not email on the login screen); automatic shared-data refresh after login; durable offline changes and automatic sync when connectivity returns; administrator creates/manages users and assigns roles; save progress so resets can resume.

The attached instructions are preserved in docs/USER_AUTH_SYNC_REQUIREMENTS.txt. The latest direct request overrides their older online-first/no-offline-sync restriction. Preserve existing Flutter design, functions, original signing key, and local business data. No broad feature expansion.

## Recovered base and actual progress

Recovered the supplied Integrity-Enterprise-Flutter-v1.3-Source(1).zip from Library identity libfile_640170ecd9cc819181b507419b406a24. It is the v1.3.0+4 project, mw.integrity.business, with the existing forest/lime interface and isolated Supabase connectivity test. Source includes the original signing key; keep private.

Added lib/sync/outbox.dart: SDK-only durable queue core with business/user scope, random UUID operation IDs, save-before-publication, serialized submissions, FIFO delivery, bounded exponential retry, lost-acknowledgement replay with the same UUID, conflict blocking, and access-denied retention. Requires a durable storage adapter and a server transport; neither is implemented yet. No automatic scheduling yet. It is intentionally NOT wired to the existing BusinessStore.

Added tool/verify_outbox.dart: ten executable failure/recovery tests using simulated disk and server. Covers write failure, concurrent submissions and reconstruction, lost acknowledgement/backoff, local acknowledgement-write failure after server commit, cross-user/business delivery denial, logout during a batch, stock conflict blocking, revoked membership, corrupt-file preservation and defensive payload copies. This does NOT test real Supabase idempotency or phone disk behavior.

Added supabase/04_auth_sync_preflight.sql: read-only single JSON inventory with columns/precision/generated expressions, object kinds, enums, constraints, policies/RLS/grants, functions, triggers/indexes/views/publication membership, auth-user triggers and boolean/count-only readiness for pmpaso. No password hashes or email values are returned. Must run through a privileged project connection or SQL Editor, never expose as a public client RPC.

No app startup/navigation changes, login screen, Edge Functions, auth session implementation, admin screen, production data repository, SQL migration, background worker, APK build or deployment have been completed in this checkpoint. Existing runtime remains the v1.3 local app. Do not present the queue as working business sync.

## External prerequisite — live backend access

Supabase installation was confirmed installed=true after the user completed installation during this turn. New Supabase skills loaded, but no Supabase database tools (execute_sql/list_projects/deploy_edge_function/search_docs) appeared in ALL_TOOLS despite repeated targeted discovery. This is a running-session tool availability issue; do not ask the user to reinstall. Refresh/reopen the conversation and rediscover tools on the next turn. Project reference jpyudgybisrpojbatxuz; URL https://jpyudgybisrpojbatxuz.supabase.co. Existing publishable key remains in lib/cloud_probe.dart. It cannot inspect auth.users or deploy privileged functions/migrations. No service-role key requested or embedded.

Next action: use the installed Supabase integration as soon as its database tools are exposed in the session. Discover current tools; verify project identity; execute 04_auth_sync_preflight.sql read-only and inspect actual results. Alternatively user can run that file in Supabase SQL Editor and return the single JSON output. A column-only CSV is insufficient. Do not claim pmpaso login works: account/profile/owner membership are user-reported, not verified.

The prior CSV has 335 column rows over 30 named objects. It predates the reported profiles.username addition. The saved schema review is libfile_b511dc40d34c81919f34ddd121d5f659. Do not assume any proposed SQL has been executed. User notes expressly require verification before mapping server writes.

## Implementation sequence after access

1. Inspect schema, functions, policies and pmpaso authentication/profile/membership readiness. Confirm allowed roles owner/accountant/sales_agent, case-insensitive username uniqueness, and active business membership. Check all existing security-definer functions, grants and report/view exposure. Reuse correct existing functions; avoid duplicate tables.
2. Implement username-login Edge Function: normalize username, rate-limit using durable server-side infrastructure (not only per-process counters), resolve auth email privately, verify password through Supabase Auth, generic invalid-credential errors, active profile/membership checks, return supported session fields. Never store a separate password or log credentials. Do not return lookup email publicly.
3. Add branded Flutter login/session/logout. Store refresh/session tokens securely via Android Keystore-backed storage. Handle rotation and refresh errors. First login needs network; returning offline access must use previously verified account/device state, not a stored password. Restore only that user's isolated cache. On logout clear session/UI/subscriptions and protect retained pending data for the original identity. A different login must never inherit or send those pending operations.
4. Administrator management via trusted backend, with live active owner check on EVERY operation. Create/link auth.users -> profiles -> business_members, using invitations/password setup rather than a shared/default password. Prevent duplicate usernames/memberships, privilege escalation, cross-business user changes, and accidental owner removal. Provide create/list/edit/activate/deactivate/reset workflow. Never ship admin credentials in Flutter. Verify triggers and compensation for partial Auth/database failures first.
5. Server permissions: accountant financial access without user management; sales_agent only permitted products/prices and own sales/performance. Hide costs from actual API responses, not just UI. Membership RLS alone is insufficient to redact purchase_price within a product row; use appropriately restricted projections/RPCs with safe grants. Verify cross-business FKs and report views as well as base tables.
6. Map existing domain operations incrementally: products -> stock/purchases -> sales -> expenses/accounts -> reports. Supabase authoritative. Server atomic sale/stock/payment postings, stock locks and durable operation UUID deduplication are required before queue transport is enabled. Inspect existing transaction_operations and financial RPCs rather than introducing parallel ledgers.
7. Implement encrypted scoped cache and queue persistence atomically; queued domain change and optimistic cache update must survive together. Current OutboxPersistence contract needs an adapter and cache transaction design; do not wire it as a separate non-atomic save beside legacy BusinessStore. Publish local success only after durable storage. Queue contains commands, never credentials or user-management operations. Review conflicts visibly; never silently discard, blindly overwrite financial records, or change operation IDs on retry.
8. Trigger drain and authoritative refresh on successful login, network restoration, foreground resume, and appropriate retry timer. Realtime updates prompt fresh scoped reads; subscribe and refresh without missing change windows. Clean up streams on logout/business change. Design Android background worker and secure token handoff for network-constrained work if syncing while app is closed; Android force-stop cannot guarantee immediate background execution. Do not call foreground polling full background sync.
9. Server revocation takes effect at the next server interaction; a fully offline device cannot learn an immediate revocation. Define bounded offline access policy and protect local cache. On denied access stop uploads, retain pending changes for controlled recovery, and block business screens. All offline sales remain provisional until server acceptance; conflicting stock requires review, not silent overselling.
10. Meaningful tests: actual owner login, invalid/unknown user failures, refresh/logout/offline reopen, owner creates both roles, direct API role/cross-business bypass attempts, deactivation, two-user device sync, sales atomicity/stock/cost/payments, duplicate UUID replay under concurrency, offline process death and reconnect, full queue/conflict UX. Preserve original accounting tests and verify Android app with original signature. Save updated source, notes and validated APK when ready.

## Critical existing model differences

Local file integrity-v1.json has settings/products/agents/events with integer tambala, local sequential IDs, fixed accounts (cash/bank/airtel/mpamba and agent:<id>), store/agent stock locations, weighted-average costs and historical receipt snapshots. Supabase uses UUIDs and numeric money columns; confirm intended money unit/scale. MK100 = 10000 local tambala. Never send minor units directly without verified conversion.

Names: businesses.business_name, products.product_name/selling_price/minimum_stock, financial_accounts.account_name, expenses.expense_number, account_transfers.transfer_number/notes. products.sku required; purchases.supplier_id and purchase_number required; sale/expense/payment reference requirements and draft/unpaid defaults must be respected. Missing explicit stock custody/agent-held account/receipt snapshot fields in prior CSV need review before minimal justified extensions. Do not lose existing agent stock and money features.

Legacy phone records are historical/unassigned until explicit ownership mapping and migration preview. Do NOT automatically upload the old JSON on login or merge it into another business. Keep a recoverable backup and idempotent mapping for any eventual approved migration.

## Verification and resume commands

Dart 3.13.5 was obtained for SDK-only queue tests. Run: dart tool/verify_outbox.dart. All ten outbox tests passed; targeted Dart analysis found no issues; pglast parsed the inspection SQL as one SELECT. See validation/auth-sync/ for actual results. Full Flutter regression tests, Android builds and phone/server end-to-end testing have not been run for this checkpoint. Prior validation files belong to v1.3 and remain historical evidence only.

Original release/toolchain recovery notes are in docs/V1_3_CONNECTIVITY_CHECKPOINT.md. Build source ZIP with python3 tool/package_source.py OUTPUT.zip. Exclude tools/caches/build output. After a reset recover this entire checkpoint, inspect CONTINUE_HERE.md, verify current connection state and continue at the live preflight. Do not repeat the Cordova migration or UI redesign.
