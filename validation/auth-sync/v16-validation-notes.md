# v1.6 verification

18 November 2026: recovered client code passes all 67 Flutter tests and static analysis.
Tests cover existing auth/password/offline/multiple-user regressions plus stock carry-forward,
CAT day boundaries, weekly/monthly ranges, refunds and transfer reversals, proof persistence,
failed uploads and duplicate-byte checking, required camera proof for all three electronic
payment accounts, no photo for held cash, daily-only sharing, and long-report pagination.
The report PNG sample was visually inspected after rendering with the bundled Manrope font.

17 November 2026 (prior run, retained conversation evidence): local PostgreSQL v1.6
migration and transaction/permission assertions passed. Live rollback-only acceptance
also passed after fixture adjustments for Supabase's storage delete trigger and a
business-scoped district lookup. It covered required district/proof, pending acceptance,
10 received minus 7 sold, retry idempotency, immutable evidence, uploader/owner/accountant
access and denial to another agent, normalized sale fields and immutable receipt district.
All fixture records were rolled back. Those ephemeral raw logs did not survive reset.

18 November read-only live verification: migration 20261117135750 exists once; the
integrity-payment-proofs bucket is private, JPEG-only, max 1 MiB; INSERT and SELECT
policies target authenticated users and use the scoped proof_access helper; no qa16 users
remain. No migration or real transaction was re-applied during recovery.

Limits: native camera and WhatsApp DM handoff still require physical Android verification.
Flutter platform tests mock camera results; SQL fixture checks are not an authenticated
Storage HTTP image upload. WhatsApp uses the existing image-sharing intent and a best-effort
recipient hint. Some WhatsApp versions may show a contact picker. User always taps Send.
Reports use server-confirmed posting dates (CAT), not mutable device clocks. Pending local
sales are retained but excluded until sync; final daily sharing requires successful sync.
