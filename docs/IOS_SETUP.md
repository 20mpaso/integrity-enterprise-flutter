# Integrity Enterprise — iPhone/iPad preparation

Updated 24 November 2026. Source version 1.7.0+12; bundle ID `mw.integrity.business`.
The iOS source implementation is added. No iOS binary has been compiled, signed or
installed in this Linux workspace. The existing Android v1.7 APK remains unchanged.

## Included Apple implementations

| Existing feature | iOS implementation |
| --- | --- |
| Login and saved session | Device-only Keychain master key, AES-GCM encrypted files |
| Offline records and queued payment proofs | Same encrypted vault, same Dart account/business scoping and reconnect sync |
| Payment evidence: sale or cash transfer | Camera permission prompt or system Photos picker; selected image only; JPEG ≤1 MiB; orientation normalized and location metadata removed |
| Receipt and daily/weekly report sharing | Exact Flutter-generated PNG pages passed to Apple's share sheet; WhatsApp selected by the user |
| Print / Save PDF | Multipage PDF from the same rendered pages; AirPrint or export to Files |
| Legacy text print/share | Apple printing/share sheet |
| Backup import/export | Files document picker, UTF-8 text, 20 MiB limit; cancel supported |
| Incoming stock/cash notifications | Apple local notification permission, foreground notices, background app refresh and tap-to-open |
| iPad | Anchored share, print and action-sheet popovers |
| App launch | Current Flutter UIScene lifecycle, app icon, branded launch image |

All roles and backend rules remain shared with Android, including one-time
password changes, assigned locations, scoped records, payment image visibility,
reports and cmulawuzi-only reset authorization. No real reset or database migration
was executed for this iOS work.

## Platform differences

- **Sharing images:** Apple's public share sheet cannot guarantee selecting a
  specific WhatsApp DM. The app displays the intended number and offers an explicit
  **Copy number & share** action. Choose WhatsApp, select the recipient, then Send.
  Sharing cancellation never claims the message was sent. PNG pages are not regenerated.
- **Notifications:** these are local alerts from foreground checks and
  `BGAppRefreshTask`, using the existing restricted Supabase notification token.
  They are **not APNs remote push**. The earliest requested refresh is 15 minutes;
  iOS decides when or whether it runs. Background App Refresh, Low Power Mode,
  notification permission, force-quitting, network and token expiry affect delivery.
  There is no guarantee of a closed-app alert or delivery interval. Reopen the app
  to sync and renew the token. Tapping an alert opens the in-app notification page.
- **Offline sync:** queued business operations sync while the app is running or
  reopened with internet, just like Android. Background refresh checks notices only;
  it does not upload the business outbox. First login requires internet.
- **Private storage:** Keychain key and encrypted records stay on this device;
  records are excluded from iCloud backup. Do not uninstall with unsynced records.
- The gallery picker needs no full-library permission. Camera permission is asked
  only when taking a photo. No microphone, contacts, GPS or tracking access is added.

## Build and test on the Mac

1. Install full Xcode, its command-line tools and an iOS Simulator. Install pinned
   Flutter **3.47.7** for macOS. This project uses Flutter's generated Swift Package
   integration. Do not copy Linux SDK files or generated xcconfig files to the Mac.
2. Unzip this source. Open Terminal in `IntegrityEnterpriseFlutter` and run:

   ```bash
   bash tool/build/check_ios_on_mac.sh
   ```

   An optional simulator UUID can be supplied as its first argument. This runs Dart
   checks, compiles the simulator app, and runs native vault/photo/PDF tests. Resolve
   all Xcode errors and failed tests before proceeding.
3. Open `ios/Runner.xcworkspace` in Xcode. For a real device, choose the actual Apple
   development team in Runner → Signing & Capabilities. No team or certificate is
   invented or embedded in this source. Keep bundle ID consistent with your Apple
   app registration. Minimum supported iOS/iPadOS is **15.0** (Flutter template).
4. Run the checklist below on a physical iPhone and iPad where available. Simulator
   camera, WhatsApp and background scheduling do not replace device checks.
5. Only after validation and signing are ready, build the `.ipa` on the Mac using
   Flutter/Xcode and the selected distribution method. This checkpoint is not an IPA.

## Physical-device acceptance checklist — pending

- Owner/accountant/agent login; minimum 8-character password; first-login password
  change completes once; sign out; relaunch; offline reopening; account switch isolation.
- Record sale/expense/stock acceptance offline; restart; reconnect; sync with Android
  and a second iPhone; no duplicate operation; roles and receipts agree.
- Deny camera, cancel camera, take portrait/landscape photo; gallery cancel,
  JPEG/PNG/HEIC/iCloud photo; retry after permission change in Settings; proof ≤1 MiB.
- Owner/accountant views sale proof; receives cash and views its one-time proof;
  existing server deletion rules hold across Android and iPhone.
- Receipt QR scans uniquely; date/time/location/customer match; shared PNG matches
  receipt; daily/weekly multipage report; WhatsApp installed/missing; cancel sharing;
  Copy number acts only after the user taps it; correct contact chosen manually.
- AirPrint, cancel print, PDF export to local Files and iCloud Drive; multipage layout;
  import JSON/cancel/oversize/invalid backup; iPad popovers stay on screen.
- Allow/deny notifications, incoming stock and manager cash, no duplicate alerts,
  alert tap while running/background/cold-start; sign-out clears alerts; expired token
  stops polling; Background App Refresh off; force-quit behavior understood.
- Owner reset UI remains password-gated. Do not run a destructive production reset
  for acceptance; use an isolated test business/database for reset testing.

## Privacy and release review

`PrivacyInfo.xcprivacy` declares the app's business/account data used for app
functionality, linked to the user, without tracking. Native code uses no UserDefaults,
file timestamp, disk capacity or device uptime APIs. Review the final Xcode privacy
report (including Flutter's own engine manifest), actual hosted-service practices,
App Store Connect data labels, privacy policy and encryption/export questions before
submission. This source does not assert App Store approval or signing readiness.

## Validation performed here

- 78 Flutter tests passed, including four device-channel/platform regressions.
- Flutter analyzer clean.
- Swift syntax parsed; project/plist/storyboard/icon references checked on Linux.
- Six native XCTest cases added for encrypted persistence/isolation, tamper/size/key
  failure handling, photo limits/metadata, PDF page count and safe export filenames.
  **Native XCTest, Xcode compilation, simulator and physical-device tests not run.**
