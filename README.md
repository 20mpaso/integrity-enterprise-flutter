# Current release: v1.6.1

See V1.6.1-QUICK-START.md for cash receipt, one-time proof and expanded reports. CONTINUE_HERE.md records deployment and verification status.

# Integrity Enterprise — Flutter 1.5.2

Username login, administrator user management and shared business records with
local offline queues. Multiple users and devices can connect to the same
business; there is no two-phone cap. Administrator permissions use the existing
owner account; accountants and sales agents receive their permitted workflows.

Start with [CONTINUE_HERE.md](CONTINUE_HERE.md) for the exact current release state,
[Android build instructions](docs/ANDROID_BUILD.md), and
[multiple-device acceptance](docs/PHONE_TEST_STEPS.md).

## Installation and first use

Install the signed candidate APK as an update to the existing app. Do not
uninstall or clear app data. Package mw.integrity.business and the original
signing identity are preserved. Version1.5.2 uses Android version code9 and
requires Android8.0/API26 or newer, on ARM32 or ARM64.

Owners sign in with their existing usernames and passwords privately. First login
and first download require internet. The owner can create accountant/sales-agent
accounts through Account > Manage users. Email is optional. The owner enters a temporary password below Phone.
On first login the user enters New Password and Confirm Password, then taps Login
to save and enter the business automatically. Owner resets accept a chosen
temporary password and confirmation, and require the same first-login change.
Every new password needs at least eight characters, with no character-class rules.

## Sync behavior

Each device saves pending changes locally in encrypted account-scoped storage.
Changes retry while the app is open and on resume. Realtime signals refresh
shared records. The server checks active sessions, membership and roles,
serializes business commands and deduplicates operation IDs. Conflicting changes
remain visible for review. Pending receipts are labelled until server acceptance.

Offline access after prior verification lasts up to seven days. Closed or
force-stopped background delivery is not implemented. Full history snapshots may
need incremental sync as businesses grow; no production capacity has been measured.
The shared database was activated on 1 November 2026; the v1.5 delivery migration
was applied on 9 November 2026. The v1.5.1 meeting-place and agent-expense migration
was applied on 11 November and verified on 12 November 2026. Do not reapply them.

## Sales-agent workflows in v1.5

Agents use the same styled workspace, with only their sales, activities, available
stock and cash held. They cannot purchase stock or access business funds/costs.
Send stock creates a reserved delivery. The receiving agent sees an in-app bell
notification and must accept before stock becomes sellable. Agents can send stock
to the main store or another agent. Damage/loss goes only to the main store and
requires owner or accountant approval; approval writes the units off, rather than
adding damaged units to sellable store stock. Rejecting releases the reservation.
Offline acceptance remains pending until the server confirms it.

Agent sales require customer phone and Meeting Place; customer name and Note are optional.
The current selling price is visible but disabled; agents can enter a total line
discount within the line value. Server checks enforce the catalogue price. Receipts
use initials and a server-assigned sequence, e.g. IE-CM00001. Agents with the same
initials share a sequence to prevent duplicate receipt numbers. Bank, Airtel Money,
Mpamba and the selling agent's held money are available. Only the latter increases
the agent's held balance. Unnamed customers remain blank on receipts.

More > Record expense offers Transport, Lunch, Airtime and Other. Other requires
a description. Expenses use the logged-in agent's held cash, with no account or
attribution selector. They cannot exceed available held cash. The existing offline
queue retains expenses and retries them on reconnect.

Receipts use the supplied green Integrity Enterprise artwork, a unique receipt QR,
and the saved date/time in Malawi time (CAT). The same PNG pages are shown in-app,
printed and shared. Long receipts split into pages. The QR identifies the operation
and receipt number; it is not a public verification service. Business header contact
details are taken from the supplied artwork. Payment method labels use CASH for
agent-held money, and BANK/AIRTEL MONEY/MPAMBA for those payment accounts.

Share generates a PNG receipt and opens WhatsApp/WhatsApp Business with the
customer number as a best-effort recipient hint. WhatsApp may show its recipient
chooser; the sender must check the recipient and tap Send. This is not automatic
messaging. Local Malawi phone numbers beginning with 0 become country code265;
other countries should use the full international number. Sharing waits for the
confirmed receipt number. Notifications refresh while open/on resume, not as
closed-app push notifications.

Update all participating devices to v1.5.2 for stock acceptance. Sync queued work
before updating where possible. Old direct transfers or agent sales lacking the
new required fields (including Meeting Place) may be rejected and need review/re-entry; queues are retained.

## Existing records

Earlier device records are preserved but are not automatically uploaded to the
shared database. The owner can export earlier records from the account menu.
An import needs separately reviewed mapping. Cloud snapshots are exports, not
restorable database backups. Never delete old records to make a test pass.

## Validation

The v1.5.2 analyzer is clean; all 59 Flutter tests and 23 rollback-only live database
assertions passed on 13 November 2026. Additional persistent HTTP tests were blocked
by automatic approval review; their setup fixture was removed. Real-phone/API
end-to-end acceptance remains. v1.5.1 receipt image QR validation is retained.
Build and validation evidence is in validation/auth-sync/.
Automated simulations cover eight users reconnecting with lost acknowledgements
and twelve users competing for ten units. These are not a replacement for
physical-device acceptance or a multi-connection database load test.

Keep the source archive private: it contains the original release signing key.
Never embed a Supabase service-role key in the app. Historical v1.3 documentation
is retained in docs/V1_3_README_ARCHIVE.md.

## Locations and safe deletion in v1.5.2

More → Manage locations is available to owners and accountants. Add District Name
and Abbreviation, then use Manage users to assign a Location after Phone. User
administration is still owner-only. New assigned-agent receipts read IE-LLCM0001;
existing receipt numbers never change. Agents with matching prefixes share a server
sequence so their numbers cannot collide. Unassigned existing users keep the old
format until assigned. Abbreviations are unique within the business, uppercase,
and 1–6 letters. District edits affect future receipts only.

Delete user refuses any recorded business history, including incoming deliveries,
held accounts and reversed entries. Sync the user's phones before deletion because
server checks cannot inspect unsynced local records. Deactivate users with history.
Location/user administration needs internet. The backend migration and account Edge
Function version4 are deployed; no manual SQL setup is needed.
