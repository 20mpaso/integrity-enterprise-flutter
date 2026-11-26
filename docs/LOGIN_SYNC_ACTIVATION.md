# Login and shared-data activation review

Candidate: Flutter 1.4.1+6. Preserves the original Android package and signing identity.

Implemented in the candidate source:
- Username/password login through the deployed integrity-account service.
- Owner-only create/edit/activate/deactivate/reset users; Accountant and Sales Agent roles. New users receive a temporary password and must change it before opening records.
- Encrypted Android Keystore session and per-user, per-business, per-role records. Passwords are not stored.
- Atomic local confirmed-cache + pending queue, stable operation IDs, automatic retry while app is open and on resume, visible server rejections and explicit cancellation.
- Sales agent screen receives only safe product prices, assigned quantities and their own sales; costs and business-wide reports are excluded.
- Old phone data is not uploaded or overwritten on login. Existing backups need a separate reviewed import.

Live already deployed: auth foundation and password reset/session checks, integrity-account Edge Function. No real users were created or passwords reset during this implementation.

Activation completed on 1 November 2026 after the user explicitly approved it (“Yes i approve”). Supabase recorded migration `20261101043745_integrity_shared_operations`; the local filename matches the remote version. Do not reapply it. The SQL is unchanged from the reviewed and locally tested candidate: SHA256 `3c3dec804c7b7225302a6bb00595185fe56d20c05b107fc23a6235e23e3384d7`.

This migration adds stock custody, exact weighted costs, operation references, revision tracking, guarded snapshots and atomic/idempotent domain commands. It updates two SELECT policies: business accounting roles can read the shared operation journal, while agents cannot; agents can read only their own membership and replaces client access to five legacy write RPCs with the new command gateway. It also enables business-row Realtime refresh hints. The report views also preserve original sale dates, post refunds in their acceptance month, and subtract damage from profit. No table or business record is deleted. Activation explicitly refuses existing stock/financial/sale/purchase/expense rows or nonzero opening account balances, requiring a reviewed import if records were added meanwhile. All steps must execute in one transaction.

Local SQL tests cover opening balances, purchases, agent custody, weighted-cost sales, lost-response deduplication, product revision conflicts, refunds, duplicate refund prevention, expenses, transfers, insufficient funds/stock, correction restrictions, cross-business isolation, agent cost exclusion, deactivated membership and revoked sessions. PGlite has one connection: it does not prove multi-connection concurrency, signed Auth requests, Android device behavior or real two-phone delivery.

Flutter validation covers the existing workflows and new account/queue behavior. A real owner sign-in and a two-phone online/offline test remain necessary after activation. Do not request, record or reset the owner's password just to run tests.

Operational behavior:
- First sign-in and first business download require internet. Previously verified accounts can work offline for up to seven days before revalidation.
- Reconnection retry runs while the app is open and when resumed. Android force-stop/closed-app background delivery is not implemented.
- Pending sales are marked PENDING until accepted. The server uses its acceptance date in Malawi for authoritative reports; original device submission time is retained for audit.
- Conflicting financial changes remain in the queue for review; stock is not oversold automatically. Authentication/user administration always requires internet.
- Source and release signing material are private; do not distribute the source archive publicly.

Live verification completed:
- Eight new columns are present; public tables retain RLS.
- Both sync wrappers are authenticated-only SECURITY INVOKER functions; private posting helpers and five legacy write RPCs deny client execution.
- Updated policies limit agents to their own membership and exclude agents from the operation journal.
- Report views retain security_invoker; businesses is registered for Realtime.
- Anonymous HTTP snapshot, command and account-session requests return401. Authenticated SQL calls without a valid user/session are denied by both sync functions.
- Stock/finance/sales/purchases/expenses/operation counts stayed zero. No actual user login or business transaction was used in these live checks.

Remaining security advisor notices:
- Three existing SECURITY DEFINER membership/role helpers remain callable by authenticated users. Their definitions were inspected: they return only current-user membership/role results, check active membership/profile/business and live session, and use an empty search_path. They support existing RLS policies; no arbitrary-user lookup is accepted. [Advisor guidance](https://supabase.com/docs/guides/database/database-linter?lint=0029_authenticated_security_definer_function_executable).
- Login rate-limit and financial audit tables have RLS with no client policies. These remain closed to ordinary client access; no broad policies were added. [Advisor guidance](https://supabase.com/docs/guides/database/database-linter?lint=0008_rls_enabled_no_policy).
- Leaked-password protection remains disabled in existing Auth settings. It was not part of this migration. [Password protection guidance](https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection).

The signed Android candidate APK is built and verified. Real multiple-device login, role and offline reconnect acceptance remains pending.

## 5 November 2026 password correction

Edge function integrity-account version 3 removes the stale-token global sign-out
which caused the repeated password prompt. Auth already invalidates previous
sessions when updating a password. The endpoint now signs in with the chosen
password, conditionally clears the forced-change flag against the previously
read reset timestamp, and returns a fresh session and verified context. Flutter
installs and securely saves this session before entering the business. A later
owner reset cannot be cleared by an earlier in-flight change. No migration is
required and no existing passwords are reset by deployment.

Email is optional on create: a server-generated UUID address under the reserved
username.integrity.invalid domain supplies the internal Auth identifier. It is
hidden from user management; usernames remain the login identifier. Owner create
and reset accept a chosen temporary password (minimum eight Unicode code points)
without composition rules. Passwords are not returned or saved by the app.

Existing v1.4 clients must update to enter a chosen temporary password when
creating or resetting users. Their existing sign-ins and sync remain compatible.
