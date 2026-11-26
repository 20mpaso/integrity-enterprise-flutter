# Integrity Enterprise — Flutter 1.3 connectivity test

Offline Android stock, sales and agent accounting rebuilt in Flutter/Dart. The app has no WebView or JavaScript runtime. Native Android code supplies private atomic storage, file pickers, text sharing and PDF printing.

## Supabase connectivity test in v1.3

Open **More → Live connection test** on two phones. This opt-in screen tests Realtime signals with a peer acknowledgement, and an isolated persisted database counter after SQL setup. No login is required for these synthetic tests. Business records still use the existing local ledger; sales, stock and accounts are not yet synchronized.

Run `supabase/01_connection_test.sql` in the Supabase project's SQL Editor to enable the saved-counter test for 48 hours. Then tap Reconnect in the app. Run `supabase/02_schema_inspection.sql` and export the JSON result before implementing business-data mapping. Remove the test objects with `supabase/03_remove_connection_test.sql` after testing.

See `SUPABASE_TEST_GUIDE.md` for the two-phone procedure and exact verified results. `CONTINUE_HERE.md` is the saved resume point. The publishable key is intentionally client-side; no secret/service-role key belongs in the app. The public test channel carries only generated test identifiers. Never use it to broadcast business information.

## Upgrade from v1.0, v1.1 or v1.2

1. Export a JSON backup from the old app and keep it somewhere safe.
2. Install the Flutter APK over the existing app. Do not uninstall the old app or clear its data.
3. Open the app and compare products, stock, agents and account balances.
4. To move to another phone, choose More → Restore backup and import the v1.0 JSON file.

Package `mw.integrity.business`, the original signing key and private `integrity-v1.json` file are retained. Android version code is 4; the data schema stays at version 1. Existing records can be read without conversion. A read/validation failure displays recovery controls without overwriting records.

Physical-device installation, Android file-picker behaviour and printing still need confirmation on a phone. The automated UI tests mock native service calls.

## Visual refresh in v1.2

Forest green and lime styling inspired by the original v1.0 app, bundled Manrope typography, a branded header, prominent central Sell control, compact summary cards and four quick-action tiles. The home screen now includes a seven-day net-sales chart and account balances. Stock and agent cards, activity entries, business tools and the on-screen receipt share the same visual style. Forms retain a visible save footer while fields scroll.

Accounting, stored records, JSON backup schema and native PDF printing are unchanged. The screenshot fixtures contain sample records only; they are not added to the installed app. The Manrope font licence is included in `assets/fonts/OFL.txt`.

## Features

- Product catalogue, SKU/model, selling prices and low-stock alerts.
- Existing stock and paid purchases with suppliers and unit costs.
- Store and agent stock custody, issues, returns, transfers and losses.
- Multiple products per sale, editable prices, line discounts and branded receipts.
- Cash, Bank, AirtelMoney, Mpamba and separate agent-held money.
- Capital, owner withdrawals, transfers, agent hand-ins and operating expenses.
- Full refunds restoring the original stock cost, with duplicate-refund protection.
- Daily agent activity and product summaries, daily/monthly reports and closing balances.
- Searchable activity, receipt history, CSV report/ledger export and latest-entry correction retaining an audit record.
- Print / Save as PDF, receipt text sharing, validated JSON backup and restore.

## Accounting

Amounts use integer tambala: 100 tambala = MK 1. Stock quantities are whole units. Perpetual weighted-average cost is calculated across all stock locations. Each sale retains its cost snapshot; a refund restores that cost. Product renaming and business-detail changes do not rewrite historical receipts.

Net sales = sales after discounts minus refunds.
Gross profit = net sales minus cost of items sold.
Net profit = gross profit minus operating expenses minus stock loss costs.

Purchases increase inventory and reduce account funds. Unsold purchases are not deducted again from profit. Capital, transfers and withdrawals do not change profit. Agent hand-ins are transfers, not additional sales. An agent's held balance includes earlier unsettled collections.

## Scope

Offline on one device, Android 8.0+, current Malawi-date transaction entry (UTC+2), fully paid sales/purchases, whole-unit merchandise and full refunds only. One aggregate Bank account. No business cloud sync, staff logins, credit/supplier balances, split tender, automatic bank connections, VAT calculation, fiscal certification or direct Bluetooth printer protocol. Android print services / Save as PDF are supported. Records/import/export are capped at 20 MiB; backups are unencrypted.

## Build

Tested toolchain: Flutter 3.47.7 / Dart 3.13.5, JDK 17, Android SDK 36, Build Tools 36.0.0, NDK 28.2.13676358, CMake 3.22.1, Gradle 9.3.1 and Android Gradle Plugin 9.1.0. Install Android components through Android Studio, accept the SDK licences and run:

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm,android-arm64
```

The Gradle wrapper downloads its pinned version. Output: `build/app/outputs/flutter-apk/app-release.apk`. The APK targets ARM32 and ARM64 phones. For an x86_64 emulator, build separately using `--target-platform android-x64`.

The source includes `android/integrity-release.jks` and `android/signing.properties` for compatible updates. Keep these files and the source archive private. Do not regenerate the key. Increment the build number in `pubspec.yaml` for later releases.

For CI, `BOT=true`, `CI=true` and `FLUTTER_SUPPRESS_ANALYTICS=true` skip Flutter host detection and analytics; these do not change app behaviour.

## Code and tests

- `lib/cloud_probe.dart`, `lib/connection_page.dart`: isolated Supabase test transport, controller and UI.
- `test/cloud_probe_test.dart`: peer acknowledgement, duplicate filtering, revision races, failure and disposal behaviour, narrow-screen layout.
- `tool/verify_supabase_live.dart`: live two-client SDK test; add `--database` after SQL setup.
- `lib/ledger.dart`: accounting, stock, validation and reports; pure Dart.
- `lib/storage.dart`: save-before-publish state updates and platform channel.
- `lib/main.dart`, `lib/entry.dart`: Flutter screens, forms, receipts and exports.
- `lib/design.dart`: theme, navigation, cards and visual components.
- `test/design_test.dart`: representative screens at 320/390-pixel widths and 130% text scale, with captures for visual review.
- `android/app/src/main/java/mw/integrity/business/MainActivity.java`: atomic storage, document pickers, sharing and paginated branded PDF printing.
- `assets/logo.png`: original supplied business logo.
- `test/ledger_test.dart`: accounting regression tests and legacy parity.
- `test/workflow_test.dart`: sales, refunds, agent hand-ins, failed saving, restoration and phone-width layouts; native services mocked.
- `test/legacy_fixtures.json`: 15 snapshots generated by v1.0.
- `test/legacy_engine.cjs`: original JavaScript engine used only for fixture generation; not shipped in the APK.

Regenerate fixture data from this project directory with `node tool/make_legacy_fixtures.cjs`.

See `VALIDATION.txt` for actual final checks and device-testing limitations.

Official references: https://docs.flutter.dev/deployment/android and https://developer.android.com/training/printing/custom-docs
