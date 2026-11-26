# Multiple-user and multiple-device acceptance test

Database activation is complete. Use the signed 1.5.2 APK once delivered. There is no two-phone cap; the two-device sequence is a minimum baseline, followed by the several-user test below.

1. Install the signed 1.5.2 as an update, without uninstalling the existing app. Sign in with your existing owner username and password. Do not send the password to anyone.
2. Use Account > Manage users to create a Sales Agent with a unique username, leave email blank and enter an eight-character temporary password below Phone. Share it privately. On phone B, sign in with the username and temporary password, enter matching New Password and Confirm Password, then tap Login. The business must open automatically. Sign out and back in using the new password; the old temporary password must fail.
3. On phone A, create a product priced MK15 and add 10 existing units at MK5 cost. Send 4 units to the agent. Phone B must show an in-app bell notification but zero available units until the agent opens Accept stock and confirms receipt online. After acceptance, phone B should show 4 assigned units and selling price; it must not show purchase costs, business profit, other agents or user administration.
4. Sell 1 unit on phone B with a customer phone and Meeting Place, selecting Sales agent-held money. Leave the customer name blank. Once confirmed, phone A should show 9 units total, 3 with the agent and MK15 in that agent's held money. A sale appears once even after pressing Sync again.
5. Disable phone B's network. Sell 1 more unit: the receipt and sync banner should say pending. Close and reopen the app while offline: the pending change should remain. Restore the network and open/resume the app. Within the retry cycle it should sync, leaving 8 total units, 2 with the agent and MK30 held money. The final receipt replaces the pending reference in activity.
6. Test a conflict using a fresh allocation: while phone B is offline, phone A sells from that same agent's stock. Phone B can queue only what its cached stock permits, but the server must reject any quantity now unavailable. The pending item must stay visible for review; cancelling a server-rejected item must not change confirmed server totals.
7. With a pending change, sign out and use another username. The original user's pending change must not appear in the other account. Return to the original username to resume sync.
8. As owner, deactivate the agent. When phone B reconnects, business access and new uploads must be denied. An already offline device can only use its previously verified cache until its seven-day offline lease expires; it cannot publish after revocation.
9. Test an Accountant: financial workflows are available; opening balances, owner withdrawals, business settings, corrections and user administration require the owner.
10. As owner, choose Reset password for the agent, enter and confirm a new temporary password. Previous online sessions must be denied. The agent signs in with the reset password, chooses a personal password again and enters the business immediately. Try mismatched confirmation and fewer than eight characters; neither may save. Eight letters or eight digits must be accepted.
11. Test owner full refund and correction of the latest entry, checking stock and money on both devices. Earlier entries cannot be silently removed.

Sync runs while the app is open and when resumed. Android force-stop/closed-app background delivery is not implemented. Server acceptance date in Malawi determines authoritative reporting; original device submission time is retained. Keep old device records using the owner account menu's export option. They are not automatically imported into Supabase.

## v1.5 delivery and receipt checks

1. Repeat incoming stock with owner and accountant as senders. Only the destination
   agent can accept their delivery. Accepting twice/retrying must never double stock.
   Before acceptance, the sender cannot sell or resend the reserved units.
2. Agent A sends stock to Agent B. B sees the notification and accepts, then the
   quantity becomes sellable. Reject another delivery with a reason and confirm the
   sender's available quantity returns. Try acceptance offline: no new sellable
   stock should appear until online confirmation.
3. Agent A reports damage/loss. The only destination is Main store. Owner and
   accountant receive its notification and can approve; agents cannot approve.
   Approved damage is removed from usable stock and does not add store inventory.
4. Review an agent's Overview, Stock, Activity and More. No other agent's sales,
   purchase controls, business funds or profit/cost figures should appear. Cash
   held must match that agent alone. The dashboard keeps the existing visual style.
5. On Sell there is no selling-location chooser. Empty phone or Meeting Place must prevent
   saving. Name and Note may be blank. Choose Bank/Airtel/Mpamba and verify the owner's
   corresponding balance increases while the agent's held cash does not. A held
   money payment increases only the selling agent's balance.
6. Confirm a receipt such as IE-CM00001 for Cephas Maxwell; two agents with matching
   initials must receive distinct sequence numbers, including simultaneous sales.
   An offline receipt says Pending until sync assigns the final number.
7. Check that Customer stays blank when omitted, and the payment method reflects the chosen account using CASH for agent-held money.
   On a phone with WhatsApp, tap Share: a receipt image should open for sharing.
   Check the intended test number before sending; WhatsApp may require selection.
   Send only to a consenting test recipient. Repeat with WhatsApp Business if used.
   Verify the full image includes every item, totals and note. This phone-level
   WhatsApp handoff was not exercised by automated Flutter/API tests.

## Several-user acceptance

Use at least five devices: owner, accountant and three separate sales agents.
Each person uses their own username. Allocate stock separately, then save
permitted changes at the same time. Each account must converge to its authorized
view. Agents must not receive other agents' transactions or business costs/profit.

Take two agents offline, record sales, restart offline, then reconnect together
while others keep working. Each accepted sale must appear once; unavailable-stock
sales must remain pending for review without making confirmed stock negative.
Also test the same user on two devices: each device has its own pending queue.

The server serializes commands per business and deduplicates operation UUIDs.
Realtime signals trigger refreshes; periodic retries recover missed signals.
Automated eight-user reconnect and twelve-user stock-contention simulations use
a deterministic server double. They do not prove actual multi-connection SQL
throughput, Android devices or a production capacity limit. Full snapshots may
need incremental synchronization as business history grows.

## v1.5.1 receipt and expense acceptance

- In Basket product, the selling price is visible and disabled. Change the selected
  product and verify the displayed price follows it. Enter a valid line discount and
  check that the receipt/net paid amount and cash balance deduct it correctly.
- Meeting Place appears directly after customer phone and is required. Note can be
  blank. The receipt includes customer phone and meeting place, date and saved time.
- Compare the on-screen receipt with its WhatsApp image and printed/PDF copy. Pinch
  to zoom the on-screen image. Check long product names, a blank customer name,
  optional note, discounts and a sale spanning multiple receipt pages. Scan the QR
  of two different sales: identifiers must differ; reopening one must keep its code.
- Under More, choose Record expense. Verify Transport/Lunch/Airtime/Other only.
  Other shows Specify expense and requires text. Account and attribution are absent.
  Save a small amount: only that agent's held cash decreases; owner reports show
  the expense. Another agent must not see it. Insufficient held cash is rejected.
- Repeat offline, restart, reconnect and sync twice. Expense must be recorded once.
- Android WhatsApp recipient handoff and native PDF printing need physical-phone
  acceptance. WhatsApp controls recipient selection and final Send.

## v1.5.2 locations and deletion

1. Owner: More → Manage locations should appear after Manage users. Add Lilongwe/LL
   and Zomba/ZA. Accountant should also see Manage locations; agent must not see it.
2. Try duplicate district/abbreviation (including lowercase input): reject duplicates,
   save valid abbreviations uppercase. Edit a district without changing old receipts.
3. Create a user: Location appears directly after Phone and before temporary password.
   Select LL, keep email optional and use normal first-login password setup.
4. Edit an existing sales agent, select LL and save. Their next synced sale should
   read IE-LL[initials]0001 or the next available number for that prefix. Two agents
   with matching initials must have different sequence numbers; retries stay stable.
5. Change one agent to ZA. Earlier receipts must retain LL; the next sale uses ZA.
   Offline receipts stay pending until the server assigns a number on synchronization.
6. Create an unused test account. From its three-dot menu choose Delete user, Cancel
   first (nothing removed), then confirm. It disappears and cannot sign in.
7. Use a consenting test agent with synchronized stock/sale/expense/delivery history:
   Delete user must refuse, preserve their records and suggest deactivation. A zero
   balance or reversed sale must not make the historical user deletable.
8. Accountant cannot access user deletion; own/owner accounts have no deletion menu.
   Do not test against real accounts. Sync all relevant devices before deletion;
   server checks cannot see device-only pending work. Verify on multiple phones.
