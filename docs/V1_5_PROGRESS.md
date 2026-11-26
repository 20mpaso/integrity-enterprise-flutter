# v1.5 continuation checkpoint — 9 November 2026

User requested an agent-scoped version of the existing UI; stock acceptance and
notifications for agent/store deliveries; damage/loss approval only by owner or
accountant; required phone/note, optional name, four allowed sale accounts; agent
initial receipt numbering; blank unnamed customer; receipt image sharing to WhatsApp.

Implemented in local source, version1.5.0+7. All50Flutter tests passed, including new
agent form/share channel, offline reservation persistence, no early acceptance stock,
phone/note requirements, and narrow-screen role isolation. Local PostgreSQL fixture
passes old tests plus v15 stock reservation/acceptance/rejection/idempotency and
permission assertions, same-initial receipt collision avoidance and cash isolation.

Completed before final save:
1. Migration20261109125702_integrity_agent_deliveries_v15.sql applied and confirmed.
2. 22 live isolated assertions passed; four temporary Auth users and the QA business
   removed and zero remaining verified. No real business records modified.
3. Signed APK1.5.0+7 built and verified against the original signer. SHA256 in
   validation/auth-sync/apk-release.json; package, ABI, permissions verified.
4. Analyzer clean; 50 regression tests and one visual capture test passed.
5. Final APK and source are ready for persistent save; source identity
   libfile_202ec4a8bea081919ef61eeb57e48ff3 is version12 before final save.

Native Library links solved old expired APK download issue. Preserve v1.4.1 APK
libfile_ec71cb14ce8881918ca298952200d67c and original signer/package.

Key files: lib/delivery_page.dart, main.dart, shared_store.dart, ledger.dart,
Android ReceiptImages.java/ReceiptProvider.java; agent_v15_test.dart;
tool/validate_agent_database.mjs; validation/auth-sync/agent-delivery-tests.sql.
Server source baseline v15-live-baseline.json captured before changes.

Stock semantics: sender reserves pending deliveries, recipient has zero additional
stock until confirmed acceptance. Rejection releases reservation. Damage approval
writes off sender stock; damaged/lost units do not become sellable main-store stock.
Business row lock serializes all commands. Repeated operation IDs cannot duplicate
receipts or movements. Only destination agent may accept their deliveries; only
owner/accountant accept main-store stock/damage. Inbox is in-app, refreshed by existing
Realtime and open/resume sync; no closed-app push notifications.

WhatsApp: image/png ACTION_SEND with content URI/read grant and a best-effort jid
recipient hint. This is not a documented WhatsApp direct-recipient contract. WhatsApp
may require recipient selection and always controls final Send. Must describe this
limitation honestly; no automatic unattended messaging claim. Actual WhatsApp-on-phone
handoff still requires testing. No real customer messages sent in validation.

Older clients need updating for stock acceptance. Previously queued old stockmove
commands are retained but may be rejected; do not delete outboxes. Sync before upgrade
where possible and review any rejected legacy transfers, then recreate via Send stock.
Agent pending old sales without phone/note may similarly need review. No legacy history
was rewritten. Password/login v1.4.1 and Edge Functionv3 remain untouched.
