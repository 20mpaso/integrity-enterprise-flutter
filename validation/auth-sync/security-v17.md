# v1.7 security verification

Reset implementation deployed without invoking a reset. cmulawuzi's immutable UUID
and current owner membership, active profile, password-change state and Auth session
are verified server-side. Edge reauthenticates the supplied password, limits attempts,
then calls service-only RPCs. Raw passwords and notification credentials are not logged.
Other owners are denied even with a valid session. User/Storage cleanup uses supported
APIs and a resumable job. Same request ID cannot repeat a completed reset.
Business writes are serialized against reset, old epochs rejected, and stale local
outboxes discarded before upload. Owner accounts and branding container are preserved.
Private reset/credential tables have RLS with no direct client grants.

Supabase advisor results reviewed on 24 November 2026:
- Private tables intentionally have no client RLS policies (deny direct access).
- Notification polling is intentionally a capability-authenticated public definer RPC:
  random 256-bit credential, SHA-256 stored only, 7-day expiry, active-session and current
  role/membership checks on every call. It returns only generic pending-alert IDs/titles,
  never records, money, photos or write capabilities. Invalid credentials return nothing.
- Registration requires a verified current membership/session. Other exposed membership
  helper warnings and disabled leaked-password protection predate this change.

Automated: local PostgreSQL reset/data/owner/epoch/notification assertions, nine mocked
Edge handler success/failure cases, client persisted-outbox reset test, native manifest
and original APK certificate verification. Physical Android checks still required.
