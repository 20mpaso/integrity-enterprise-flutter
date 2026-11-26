import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase/supabase.dart' as sb;
import 'package:integrity_flutter/agent_report.dart';
import 'package:integrity_flutter/report_design.dart';
import 'package:integrity_flutter/payment_proof.dart';
import 'package:integrity_flutter/main.dart';
import 'package:integrity_flutter/receipt_design.dart';
import 'cloud_auth_test.dart' show MemoryVault;
import 'agent_v15_test.dart' show fixture;

Map<String, dynamic> reportFixture() => {
  'member_id': 'a',
  'agents': [
    {'id': 'a', 'name': 'Cephas Maxwell'},
  ],
  'products': [
    {'id': 'p', 'name': 'S2000 Smartwatch'},
  ],
  'report_stock': [
    {'at': '2026-11-17T07:00:00Z', 'product': 'p', 'delta': 10},
    {'at': '2026-11-17T09:00:00Z', 'product': 'p', 'delta': -7},
  ],
  'report_cash_opening_date': '2026-11-16',
  'report_cash_opening': 500000,
  'report_cash': [
    {'at': '2026-11-17T09:00:00Z', 'delta': 31500000, 'type': 'sale_payment'},
    {'at': '2026-11-17T12:00:00Z', 'delta': -1200000, 'type': 'expense'},
    {'at': '2026-11-17T12:00:00Z', 'delta': -500000, 'type': 'expense'},
    {'at': '2026-11-17T14:00:00Z', 'delta': -20000000, 'type': 'transfer'},
  ],
  'events': [
    {
      'date': '2026-11-17',
      'type': 'sale',
      'location': 'a',
      'lines': [
        {'product': 'p', 'qty': 7, 'price': 4500000, 'discount': 0},
      ],
    },
    {
      'date': '2026-11-17',
      'type': 'sale',
      'location': 'other',
      'lines': [
        {'product': 'p', 'qty': 99, 'price': 4500000, 'discount': 0},
      ],
    },
    {
      'date': '2026-11-17',
      'type': 'sale',
      'location': 'a',
      'pending': true,
      'lines': [
        {'product': 'p', 'qty': 99, 'price': 4500000, 'discount': 0},
      ],
    },
    {
      'date': '2026-11-17',
      'type': 'expense',
      'agent': 'a',
      'category': 'Transport',
      'amount': 1200000,
    },
    {
      'date': '2026-11-17',
      'type': 'expense',
      'agent': 'a',
      'category': 'Lunch',
      'amount': 500000,
    },
    {
      'date': '2026-11-17',
      'type': 'transfer',
      'from': 'agent:a',
      'to': 'bank',
      'amount': 20000000,
    },
  ],
};
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'opening zero, ten received and seven sold; closing three carries next day',
    () {
      final db = reportFixture(),
          today = AgentReport.build(
            reportFixture(),
            DateTime(2026, 11, 17),
            'Daily',
          );
      expect(today.openingUnits, 0);
      expect(today.closingUnits, 3);
      expect(today.sales.single['qty'], 7);
      expect(today.salesTotal, 31500000);
      expect(today.expenses.length, 2);
      expect(today.expenseTotal, 1700000);
      expect(today.sentTotal, 20000000);
      expect(today.cash, 10300000);
      final next = AgentReport.build(db, DateTime(2026, 11, 18), 'Daily');
      expect(next.openingUnits, 3);
      expect(next.closingUnits, 3);
      expect(next.openingCash, today.cash);
      expect(next.salesTotal, 0);
      expect(
        AgentReport.build({}, DateTime(2026, 11, 17), 'Daily').openingUnits,
        0,
      );
    },
  );
  test(
    'CAT boundaries, weekly/monthly ranges, refunds and transfer corrections',
    () {
      expect(reportDay(DateTime.parse('2026-11-16T22:00:00Z')), '2026-11-17');
      final db = reportFixture();
      (db['events'] as List).add({
        'date': '2026-11-18',
        'type': 'refund',
        'agent': 'a',
        'lines': [
          {'product': 'p', 'qty': 7, 'price': 4500000, 'discount': 0},
        ],
      });
      final week = AgentReport.build(db, DateTime(2026, 11, 17), 'Weekly');
      expect(week.start, '2026-11-16');
      expect(week.end, '2026-11-22');
      expect(week.salesTotal, 0);
      final month = AgentReport.build(db, DateTime(2026, 11, 17), 'Monthly');
      expect(month.start, '2026-11-01');
      expect(month.end, '2026-11-30');
      db['events'][5]['voided'] = true;
      db['events'][5]['voidedAt'] = '2026-11-18T08:00:00Z';
      expect(
        AgentReport.build(db, DateTime(2026, 11, 17), 'Daily').sentTotal,
        20000000,
      );
      expect(
        AgentReport.build(db, DateTime(2026, 11, 18), 'Daily').sentTotal,
        -20000000,
      );
      expect(
        AgentReport.build(db, DateTime(2026, 11, 17), 'Weekly').sentTotal,
        0,
      );
    },
  );
  const path =
      'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb/aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa/cccccccc-cccc-4ccc-8ccc-cccccccccccc.jpg';
  test(
    'photo persists separately and invalid bytes/path are refused',
    () async {
      final vault = MemoryVault(),
          bytes = Uint8List.fromList([255, 216, 255, 217]);
      await PaymentProofs.save(vault, path, bytes);
      expect(await PaymentProofs.local(vault, path), bytes);
      await expectLater(
        PaymentProofs.save(vault, path, Uint8List(4)),
        throwsFormatException,
      );
      expect(() => PaymentProofs.key('../bad'), throwsFormatException);
    },
  );
  test(
    'offline upload keeps photo; retry duplicate checks exact bytes',
    () async {
      final vault = MemoryVault(),
          bytes = Uint8List.fromList([255, 216, 255, 217]);
      await PaymentProofs.save(vault, path, bytes);
      var mode = 'offline', gets = 0;
      final client = sb.SupabaseClient(
        'https://fixture.invalid',
        'test',
        httpClient: MockClient((r) async {
          if (mode == 'offline') throw http.ClientException('offline');
          if (r.method == 'POST')
            return http.Response(
              '{"statusCode":"409","error":"Duplicate","message":"exists"}',
              409,
            );
          gets++;
          return http.Response.bytes(
            mode == 'changed' ? [255, 216, 0, 217] : bytes,
            200,
          );
        }),
      );
      await expectLater(
        PaymentProofs.upload(client, vault, path),
        throwsA(anything),
      );
      expect(await PaymentProofs.local(vault, path), bytes);
      mode = 'same';
      await PaymentProofs.upload(client, vault, path);
      expect(gets, 1);
      mode = 'changed';
      await expectLater(
        PaymentProofs.upload(client, vault, path),
        throwsFormatException,
      );
      await client.dispose();
    },
  );
  testWidgets(
    'camera proof required for bank and optional for held cash; cancellation and retake',
    (t) async {
      final channel =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      Uint8List? photo;
      channel.setMockMethodCallHandler(
        const MethodChannel('mw.integrity.business/device'),
        (call) async => photo,
      );
      addTearDown(
        () => channel.setMockMethodCallHandler(
          const MethodChannel('mw.integrity.business/device'),
          null,
        ),
      );
      var saved = false;
      await t.pumpWidget(
        MaterialApp(
          theme: integrityTheme(),
          home: EntryPage(
            title: 'Proof checkout',
            fields: [
              Field.select('account', 'Payment received into', {
                'bank': 'Bank',
                'airtel': 'Airtel Money',
                'mpamba': 'Mpamba',
                'agent:a': 'Held cash',
              }, 'bank'),
            ],
            savePaymentProof: (bytes) async => 'saved-photo.jpg',
            save: (values) async {
              saved = true;
              expect(values['payment_proof_path'], 'saved-photo.jpg');
              return {};
            },
          ),
        ),
      );
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(saved, false);
      expect(find.text('Take a payment proof photo.'), findsOneWidget);
      await t.tap(find.text('Bank'));
      await t.pumpAndSettle();
      await t.tap(find.text('Held cash').last);
      await t.pumpAndSettle();
      expect(find.text('Take photo'), findsNothing);
      for (final label in ['Airtel Money', 'Mpamba', 'Bank']) {
        await t.tap(find.byType(DropdownButtonFormField<String>));
        await t.pumpAndSettle();
        await t.tap(find.text(label).last);
        await t.pumpAndSettle();
        expect(find.text('Take photo'), findsOneWidget);
      }
      await t.tap(find.text('Take photo'));
      await t.pumpAndSettle();
      expect(saved, false);
      photo = (await rootBundle.load('assets/logo.png')).buffer.asUint8List();
      await t.tap(find.text('Choose from gallery'));
      await t.pumpAndSettle();
      expect(find.text('Retake photo'), findsOneWidget);
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(saved, true);
    },
  );
  test('customer phone formatting', () {
    expect(formatReceiptPhone('265997456784'), '+265 997 456 784');
  });
  testWidgets(
    'daily and weekly sharing; monthly preview; recipient required',
    (t) async {
      final (s, store, remote) = await fixture();
      remote.data['report_version'] = 1;
      await store.sync();
      await t.pumpWidget(
        MaterialApp(
          theme: integrityTheme(),
          home: AgentReportsPage(store: store),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byTooltip('Share daily report'), findsOneWidget);
      await t.tap(find.text('Daily'));
      await t.pumpAndSettle();
      await t.tap(find.text('Weekly').last);
      await t.pumpAndSettle();
      expect(find.byTooltip('Share daily report'), findsNothing);
      expect(find.byTooltip('Share weekly report'), findsOneWidget);
      await t.tap(find.text('Weekly'));
      await t.pumpAndSettle();
      await t.tap(find.text('Monthly').last);
      await t.pumpAndSettle();
      expect(find.byTooltip('Share daily report'), findsNothing);
      await t.pumpWidget(
        MaterialApp(
          theme: integrityTheme(),
          home: const Scaffold(body: ReportShareDialog()),
        ),
      );
      await t.tap(find.text('Send'));
      await t.pumpAndSettle();
      expect(find.textContaining('phone number'), findsOneWidget);
      expect(find.text('Note (optional)'), findsOneWidget);
      store.dispose();
      s.dispose();
    },
  );
  test(
    'daily report renders sample and paginates long product lists',
    () async {
      await (FontLoader(
        'Manrope',
      )..addFont(rootBundle.load('assets/fonts/Manrope.ttf'))).load();
      final pages = await ReportDesign.render(
        AgentReport.build(reportFixture(), DateTime(2026, 11, 17), 'Daily'),
        note: 'All deliveries completed. Balance carried forward.',
      );
      expect(pages.length, 1);
      File(
        'validation/auth-sync/report-v16-sample-1.png',
      ).writeAsBytesSync(pages.single);
      final long = reportFixture();
      for (var n = 0; n < 60; n++) {
        long['products'].add({'id': 'extra$n', 'name': 'Extra item $n'});
        long['report_stock'].add({
          'at': '2026-11-17T07:00:00Z',
          'product': 'extra$n',
          'delta': 1,
        });
      }
      expect(
        (await ReportDesign.render(
          AgentReport.build(long, DateTime(2026, 11, 17), 'Daily'),
        )).length,
        greaterThan(1),
      );
    },
  );
}
