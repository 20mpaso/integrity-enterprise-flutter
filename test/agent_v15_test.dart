import 'receipt_test_helpers.dart';
import 'dart:async';
import 'package:integrity_flutter/receipt_design.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integrity_flutter/cloud_auth.dart';
import 'package:integrity_flutter/shared_store.dart';
import 'package:integrity_flutter/main.dart';
import 'package:integrity_flutter/ledger.dart' as l;
import 'cloud_auth_test.dart' show MemoryVault, FakeAccount;

class AgentRemote implements SharedApi {
  bool offline = false;
  final accepted = <String>{};
  CloudRow data = {
    ...l.initial(),
    'revision': 1,
    'role': 'sales_agent',
    'member_id': 'member-a',
    'agents': [
      {'id': 'member-a', 'name': 'Cephas Maxwell', 'phone': '', 'active': true},
    ],
    'recipients': [
      {'id': 'member-a', 'name': 'Cephas Maxwell'},
      {'id': 'member-b', 'name': 'Other Agent'},
    ],
    'products': [
      {
        'id': 'p1',
        'name': 'Rice',
        'price': 1500,
        'low': 1,
        'active': true,
        'revision': 1,
      },
    ],
    'available': {'p1': 4},
    'held_balance': 2000,
    'deliveries': [],
    'assigned_location_id': 'district-l',
    'transaction_locations': [
      {'id': 'district-l', 'district_name': 'Lilongwe', 'abbreviation': 'LL'},
    ],
  };
  @override
  Future<CloudRow> snapshot(String business) async {
    if (offline) throw const SyncFailure('Offline');
    return {...l.copy(data), 'confirmed_ids': accepted.toList()};
  }

  @override
  Future<CloudRow> send(String business, String id, CloudRow body) async {
    if (offline) throw const SyncFailure('Offline');
    if (accepted.add(id)) {
      final p = l.copy(body['payload']);
      if (body['kind'] == 'event' && p['type'] == 'expense') {
        data['held_balance'] -= p['amount'];
        l.rows(data['events']).add({...p, 'id': id, 'date': l.day()});
      } else if (body['kind'] == 'event') {
        final total = l.sum(
          p['lines'],
          (x) =>
              (x['qty'] as int) * (x['price'] as int) - (x['discount'] as int),
        );
        for (final x in l.rows(p['lines'])) {
          data['available'][x['product']] -= x['qty'];
          x['name'] = 'Rice';
          x['total'] = x['qty'] * x['price'] - x['discount'];
        }
        if (p['account'] == 'agent:member-a') data['held_balance'] += total;
        l.rows(data['events']).add({
          ...p,
          'id': id,
          'receipt': 'IE-CM00001',
          'total': total,
          'date': l.day(),
          'business': l.copy(data['settings']),
        });
      }
      data['revision']++;
    }
    return {'operation_id': id, 'snapshot': await snapshot(business)};
  }

  @override
  Stream<void> watch(String business) => const Stream.empty();
  @override
  Future<void> close() async {}
}

Future<(CloudSession, SharedBusinessStore, AgentRemote)> fixture([
  MemoryVault? vault,
  AgentRemote? remote,
]) async {
  final session = CloudSession(FakeAccount(role: 'sales_agent'), MemoryVault());
  await session.start();
  await session.login('agent', 'password');
  final api = remote ?? AgentRemote();
  final store = SharedBusinessStore(session, api, vault ?? MemoryVault());
  await store.load();
  await store.sync();
  return (session, store, api);
}

CloudRow sale() => {
  'type': 'sale',
  'location': 'member-a',
  'account': 'bank',
  'customer': '',
  'phone': '0888123456',
  'meeting_place': 'Bata shop',
  'note': '',
  'lines': [
    {'product': 'p1', 'qty': 1, 'price': 1500, 'discount': 0},
  ],
};
void main() {
  test('phone normalization accepts Malawi and international numbers', () {
    expect(normalizeCustomerPhone('0888 123 456'), '265888123456');
    expect(normalizeCustomerPhone('+44 7700 900123'), '447700900123');
    expect(() => normalizeCustomerPhone('not a phone'), throwsFormatException);
  });
  test(
    'agent requires phone and meeting place, can pay bank without increasing held cash',
    () async {
      final (s, store, remote) = await fixture();
      remote.offline = true;
      await expectLater(
        store.post({...sale(), 'phone': ''}),
        throwsFormatException,
      );
      await expectLater(
        store.post({...sale(), 'meeting_place': ''}),
        throwsFormatException,
      );
      await expectLater(
        store.post({...sale(), 'account': 'cash'}),
        throwsFormatException,
      );
      await store.post(sale());
      expect(store.db['available']['p1'], 3);
      expect(store.db['held_balance'], 2000);
      remote.offline = false;
      await store.sync();
      expect(store.pendingCount, 0);
      expect(l.rows(store.db['events']).single['receipt'], 'IE-CM00001');
      store.dispose();
      s.dispose();
    },
  );
  test('offline outgoing stock is reserved and survives reopening', () async {
    final vault = MemoryVault();
    final (s, store, remote) = await fixture(vault);
    remote.offline = true;
    await store.post({
      'type': 'stockmove',
      'product': 'p1',
      'qty': 3,
      'from': 'member-a',
      'to': 'member-b',
    });
    expect(store.db['available']['p1'], 1);
    expect(store.pendingCount, 1);
    await expectLater(
      store.post({
        'type': 'stockmove',
        'product': 'p1',
        'qty': 2,
        'from': 'member-a',
        'to': 'member-b',
      }),
      throwsFormatException,
    );
    await expectLater(
      store.post({
        'type': 'damage',
        'product': 'p1',
        'qty': 1,
        'location': 'member-a',
        'to': 'member-b',
        'note': 'Broken',
      }),
      throwsFormatException,
    );
    store.dispose();
    s.dispose();
    final (s2, store2, _) = await fixture(vault, remote);
    expect(store2.db['available']['p1'], 1);
    expect(store2.pendingCount, 1);
    store2.dispose();
    s2.dispose();
  });
  test(
    'offline acceptance does not credit stock ahead of server confirmation',
    () async {
      final remote = AgentRemote();
      remote.data['deliveries'] = [
        {
          'id': 'delivery-a',
          'product': 'p1',
          'qty': 2,
          'from': 'store',
          'to': 'member-a',
          'kind': 'stock',
          'status': 'pending',
        },
      ];
      final (s, store, _) = await fixture(null, remote);
      remote.offline = true;
      await store.resolveDelivery('delivery-a', true, '');
      expect(store.db['available']['p1'], 4);
      expect(store.db['deliveries'][0]['resolution_pending'], true);
      await expectLater(
        store.resolveDelivery('delivery-a', true, ''),
        throwsFormatException,
      );
      store.dispose();
      s.dispose();
    },
  );
  testWidgets(
    'agent sale uses required fields and shares confirmed image to customer phone',
    (t) async {
      t.view.physicalSize = const Size(430, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final (s, store, _) = await fixture();
      MethodCall? share;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('mw.integrity.business/device'),
            (call) async {
              if (call.method == 'shareReceipt') share = call;
              return null;
            },
          );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('mw.integrity.business/device'),
              null,
            ),
      );
      await t.pumpWidget(
        MaterialApp(
          theme: integrityTheme(),
          home: AgentWorkspace(store: store),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(String text) async {
        final f = find.text(text);
        if (f.evaluate().isEmpty)
          await t.scrollUntilVisible(
            f,
            250,
            scrollable: find.byType(Scrollable).last,
          );
        await t.ensureVisible(f.last);
        await t.tap(f.last);
        await t.pumpAndSettle();
        await t.pump(const Duration(milliseconds: 400));
        if (find.byType(ReceiptArtwork).evaluate().isNotEmpty)
          await waitForReceipt(t);
        await t.pumpAndSettle();
      }

      Finder field(String name) => find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == name,
      );
      await tap('Sell');
      expect(find.text('Selling location'), findsNothing);
      await tap('Add product');
      expect(t.widget<TextField>(field('Selling price (MK)')).enabled, false);
      expect(find.text('Total line discount (MK)'), findsOneWidget);
      await t.enterText(field('Total line discount (MK)'), '2');
      await tap('Save');
      await tap('Complete sale & receipt');
      await tap('Record paid sale');
      expect(find.text('This field is required.'), findsNWidgets(2));
      await t.enterText(field('Customer phone'), '0888123456');
      await t.enterText(field('Meeting Place'), 'Bata shop');
      expect(find.text('Select location'), findsNothing);
      expect(find.text('Transaction location'), findsNothing);
      await tap('Record paid sale');
      await store.sync();
      await t.pump();
      await waitForReceipt(t);
      await t.pumpAndSettle();
      expect(find.byType(ReceiptArtwork), findsOneWidget);
      expect(find.textContaining('Walk-in'), findsNothing);
      expect(find.text('Payment'), findsNothing);
      await tap('Share');
      expect(share?.arguments['phone'], '265888123456');
      expect(share?.arguments['title'], 'IE-CM00001');
      expect(l.rows(store.db['events']).single['total'], 1300);
      final displayed = await ReceiptDesign.render(
        t.widget<ReceiptArtwork>(find.byType(ReceiptArtwork)).event,
      );
      expect(share?.arguments['pages'], displayed);
      expect(share?.arguments['text'], isNot(contains('Walk-in')));
      expect(share?.arguments['text'], isNot(contains('Payment:')));
      expect(t.takeException(), isNull);
      store.dispose();
      s.dispose();
    },
  );
}
