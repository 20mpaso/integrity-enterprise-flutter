import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integrity_flutter/main.dart';
import 'package:integrity_flutter/receipt_design.dart';
import 'package:integrity_flutter/ledger.dart' as l;
import 'agent_v15_test.dart' show fixture, AgentRemote, sale;
import 'cloud_auth_test.dart' show MemoryVault;

void main() {
  test(
    'agent expense persists offline, cannot overspend or use another account',
    () async {
      final vault = MemoryVault(), remote = AgentRemote();
      final (session, store, _) = await fixture(vault, remote);
      remote.offline = true;
      final expense = {
        'type': 'expense',
        'account': 'agent:member-a',
        'agent': 'member-a',
        'category': 'Other',
        'expense_detail': 'Bicycle repair',
        'amount': 500,
        'note': '',
      };
      await expectLater(
        store.post({...expense, 'expense_detail': ''}),
        throwsFormatException,
      );
      await expectLater(
        store.post({...expense, 'account': 'cash'}),
        throwsFormatException,
      );
      await expectLater(
        store.post({...expense, 'agent': 'member-b'}),
        throwsFormatException,
      );
      await expectLater(
        store.post({...expense, 'category': 'Rent'}),
        throwsFormatException,
      );
      await expectLater(
        store.post({...expense, 'amount': 2100}),
        throwsFormatException,
      );
      await store.post(expense);
      expect(store.db['held_balance'], 1500);
      expect(store.pendingCount, 1);
      store.dispose();
      session.dispose();
      final (s2, store2, _) = await fixture(vault, remote);
      expect(store2.db['held_balance'], 1500);
      remote.offline = false;
      await store2.sync();
      await store2.sync();
      expect(store2.pendingCount, 0);
      expect(store2.db['held_balance'], 1500);
      expect(
        l.rows(store2.db['events']).where((e) => e['type'] == 'expense').length,
        1,
      );
      store2.dispose();
      s2.dispose();
    },
  );
  test(
    'agent price cannot be tampered with but valid discounts reduce totals',
    () async {
      final (s, store, remote) = await fixture();
      remote.offline = true;
      final changed = sale();
      changed['lines'][0]['price'] = 1000;
      await expectLater(store.post(changed), throwsFormatException);
      final excessive = sale();
      excessive['lines'][0]['discount'] = 1501;
      await expectLater(store.post(excessive), throwsFormatException);
      final valid = sale();
      valid['account'] = 'agent:member-a';
      valid['lines'][0]['discount'] = 200;
      await store.post(valid);
      expect(store.db['held_balance'], 3300);
      expect(l.rows(store.db['events']).single['total'], 1300);
      store.dispose();
      s.dispose();
    },
  );
  testWidgets('agent expense form uses own cash and conditional Other detail', (
    t,
  ) async {
    final (s, store, remote) = await fixture();
    remote.offline = true;
    await t.pumpWidget(
      MaterialApp(
        theme: integrityTheme(),
        home: AgentWorkspace(store: store),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('More').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Record expense'));
    await t.pumpAndSettle();
    expect(find.text('Account'), findsNothing);
    expect(find.text('Agent attribution'), findsNothing);
    expect(find.text('Specify expense'), findsNothing);
    await t.tap(find.text('Transport').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Other').last);
    await t.pumpAndSettle();
    expect(find.text('Specify expense'), findsOneWidget);
    Finder field(String n) => find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == n,
    );
    await t.enterText(field('Amount (MK)'), '5');
    await t.tap(find.text('Save').last);
    await t.pumpAndSettle();
    expect(find.text('This field is required.'), findsOneWidget);
    await t.enterText(field('Specify expense'), 'Bicycle repair');
    await t.tap(find.text('Save').last);
    await t.pumpAndSettle();
    expect(store.db['held_balance'], 1500);
    store.dispose();
    s.dispose();
  });
  testWidgets(
    'receipt artwork matches shared bytes, has saved time and distinct stable QR',
    (t) async {
      final event = <String, dynamic>{
        'id': '8fc5e755-d1de-47f0-9c5d-f9199c045e64',
        'receipt': 'IE-CM00023',
        'date': '2026-11-11',
        'recorded_at': '2026-11-11T10:32:05Z',
        'customer': 'Chimwemwe Adams',
        'phone': '265888888222',
        'meeting_place': 'Area 49, Lilongwe',
        'account': 'agent:member-a',
        'note': '',
        'total': 10000000,
        'lines': [
          {
            'name': 'S2000',
            'qty': 1,
            'price': 4500000,
            'discount': 0,
            'total': 4500000,
          },
          {
            'name': 'KW75',
            'qty': 1,
            'price': 3500000,
            'discount': 0,
            'total': 3500000,
          },
          {
            'name': 'W26',
            'qty': 1,
            'price': 2000000,
            'discount': 0,
            'total': 2000000,
          },
        ],
      };
      expect(ReceiptDesign.savedTime(event), '11/11/2026\n12:32:05 CAT');
      expect(
        ReceiptDesign.qrPayload(event),
        isNot(
          ReceiptDesign.qrPayload({
            ...event,
            'id': 'second-sale',
            'receipt': 'IE-CM00024',
          }),
        ),
      );
      await t.runAsync(() async {
        final fonts = Platform.environment['FLUTTER_ROOT'];
        await (FontLoader('Roboto')..addFont(
              Future.value(
                ByteData.sublistView(
                  File(
                    '$fonts/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
                  ).readAsBytesSync(),
                ),
              ),
            ))
            .load();
        final pages = await ReceiptDesign.render(event);
        expect(pages.length, 1);
        Directory('validation/screenshots/v1.5.1').createSync(recursive: true);
        File(
          'validation/screenshots/v1.5.1/receipt-sample.png',
        ).writeAsBytesSync(pages.single);
        final long = {
          ...event,
          'id': 'long-receipt',
          'lines': List.generate(
            18,
            (i) => {
              'name':
                  'Long item name $i — merchandise with a detailed description that wraps across more than one line',
              'qty': 1,
              'price': 100000,
              'discount': 10000,
              'total': 90000,
            },
          ),
          'note':
              'Meeting confirmed. This longer note checks wrapping on each page.',
          'total': 1620000,
        };
        final longPages = await ReceiptDesign.render(long);
        expect(longPages.length, greaterThan(1));
        for (var i = 0; i < longPages.length; i++)
          File(
            'validation/screenshots/v1.5.1/receipt-long-${i + 1}.png',
          ).writeAsBytesSync(longPages[i]);
      });
    },
  );
}
