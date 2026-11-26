import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integrity_flutter/cloud_auth.dart';
import 'package:integrity_flutter/shared_store.dart';
import 'package:integrity_flutter/agent_report.dart';
import 'package:integrity_flutter/main.dart';
import 'package:integrity_flutter/ledger.dart' as l;
import 'cloud_auth_test.dart' show FakeAccount, MemoryVault;
import 'agent_v15_test.dart' show AgentRemote;
import 'agent_v16_test.dart' show reportFixture;

const business = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb5',
    user = '44444444-4444-4444-8444-444444444444';

class CashAccount extends FakeAccount {
  CashAccount({super.role = 'sales_agent'}) : super(user: user);
  @override
  CloudRow get info {
    final value = super.info;
    value['memberships'][0]['business_id'] = business;
    return value;
  }
}

class CashRemote extends AgentRemote {
  bool loseAck = false;
  int sends = 0;
  CashRemote() {
    data['cash_version'] = 1;
    data['cash_submissions'] = <CloudRow>[];
  }
  @override
  Future<CloudRow> send(String business, String id, CloudRow body) async {
    if (offline) throw const SyncFailure('Offline');
    sends++;
    if (accepted.add(id)) {
      data['held_balance'] -= body['payload']['amount'];
      data['revision']++;
    }
    if (loseAck) {
      loseAck = false;
      throw const SyncFailure('Ack lost');
    }
    return {'operation_id': id, 'snapshot': await snapshot(business)};
  }
}

Future<(CloudSession, SharedBusinessStore)> openCash(
  MemoryVault v,
  CashRemote api,
) async {
  final s = CloudSession(CashAccount(), MemoryVault());
  await s.start();
  await s.login('test', 'password');
  final store = SharedBusinessStore(s, api, v);
  await store.load();
  await store.sync();
  return (s, store);
}

void main() {
  test(
    'offline cash reserves balance, survives restart, ack recovery does not upload again',
    () async {
      final vault = MemoryVault(), api = CashRemote();
      var (session, store) = await openCash(vault, api);
      api.offline = true;
      final path = await store.savePaymentProof(
        Uint8List.fromList([255, 216, 255, 217]),
      );
      await store.sendCash(1500, 'bank', path);
      await store.sync();
      expect(store.db['held_balance'], 500);
      expect(store.pendingCount, 1);
      await expectLater(
        store.sendCash(501, 'bank', path),
        throwsFormatException,
      );
      store.dispose();
      session.dispose();
      (session, store) = await openCash(vault, api);
      expect(store.db['held_balance'], 500);
      expect(store.pendingCount, 1);
      api.offline = false;
      api.loseAck = true;
      await store.sync();
      expect(api.sends, 1);
      expect(store.pendingCount, 1);
      await store.sync();
      expect(store.pendingCount, 0);
      expect(api.sends, 1);
      expect(store.db['held_balance'], 500);
      store.dispose();
      session.dispose();
    },
  );
  test('cash transfers conserve business funds and cannot be voided', () {
    final db = l.initial();
    l.post(db, {'type': 'capital', 'account': 'cash', 'amount': 2000});
    db['agents'] = [
      {'id': 'a', 'name': 'Agent'},
    ];
    l.post(db, {
      'type': 'transfer',
      'from': 'cash',
      'to': 'agent:a',
      'amount': 2000,
    });
    l.rows(db['events']).add({
      'id': 'send',
      'date': l.day(),
      'type': 'cash_sent',
      'agent': 'a',
      'from': 'agent:a',
      'to': 'in_transit',
      'amount': 1000,
    });
    var b = l.calculate(db).balances;
    expect(b['agent:a'], 1000);
    expect(b['in_transit'], 1000);
    expect(b.values.reduce((a, b) => a + b), 2000);
    l.rows(db['events']).add({
      'id': 'receive',
      'date': l.day(),
      'type': 'cash_received',
      'agent': 'a',
      'from': 'in_transit',
      'to': 'bank',
      'amount': 1000,
    });
    b = l.calculate(db).balances;
    expect(b['bank'], 1000);
    expect(b['in_transit'], 0);
    expect(b.values.reduce((a, b) => a + b), 2000);
    expect(() => l.voidLatest(db, 'reason'), throwsFormatException);
  });
  test(
    'weekly and yearly bounds, agent selection and sent cash not double counted',
    () {
      expect(reportRange(DateTime(2026, 1, 1), 'Weekly'), [
        '2025-12-29',
        '2026-01-04',
      ]);
      expect(reportRange(DateTime(2024, 2, 29), 'Yearly'), [
        '2024-01-01',
        '2024-12-31',
      ]);
      final db = l.copy(reportFixture());
      db['report_accounts'] = [{'code':'agent:a','opening':500000,'date':'2026-11-16'}];
      for (final s in l.rows(db['report_stock'])) s['member'] = 'a';
      for (final s in l.rows(db['report_cash'])) s['account'] = 'agent:a';
      l.rows(db['report_stock']).add({
        'at': '2026-11-16T10:00:00Z',
        'product': 'p',
        'member': 'other',
        'delta': 99,
      });
      l.rows(db['report_cash']).add({
        'at': '2026-11-16T10:00:00Z',
        'account': 'agent:other',
        'delta': 99999,
      });
      l.rows(db['events']).addAll([
        {
          'date': '2026-11-17',
          'type': 'cash_sent',
          'from': 'agent:a',
          'amount': 1000,
        },
        {
          'date': '2026-11-17',
          'type': 'cash_received',
          'from': 'in_transit',
          'agent': 'a',
          'amount': 1000,
        },
      ]);
      final report = AgentReport.build(
        reportForAgent(db, 'a'),
        DateTime(2026, 11, 17),
        'Daily',
      );
      expect(report.openingUnits, 0);
      expect(report.closingUnits, 3);
      expect(report.sentTotal, 20001000);
      expect(report.cash, 10300000);
      final next = AgentReport.build(
        reportForAgent(db, 'a'),
        DateTime(2026, 11, 18),
        'Daily',
      );
      expect(next.openingUnits, 3);
    },
  );
  test(
    'manager opening excludes same-day stock and damage reversal uses correction day',
    () {
      final db = {
        'products': [
          {'id': 'p', 'name': 'Rice'},
        ],
        'report_stock': [
          {
            'at': '2026-11-17T08:00:00Z',
            'product': 'p',
            'delta': 10,
            'cost': 10000,
          },
          {
            'at': '2026-11-17T10:00:00Z',
            'product': 'p',
            'delta': -2,
            'cost': -2000,
          },
          {
            'at': '2026-11-18T10:00:00Z',
            'product': 'p',
            'delta': 2,
            'cost': 2000,
          },
        ],
        'events': [
          {
            'type': 'damage',
            'date': '2026-11-17',
            'product': 'p',
            'qty': 2,
            'cost': 2000,
            'voided': true,
            'voidedAt': '2026-11-18T10:00:00Z',
          },
        ],
      };
      final first = ManagerStockReport.build(db, '2026-11-17', '2026-11-17');
      expect(first.opening, 0);
      expect(first.closing, 8);
      expect(first.damagedUnits, 2);
      expect(first.damageCost, 2000);
      final next = ManagerStockReport.build(db, '2026-11-18', '2026-11-18');
      expect(next.opening, 8);
      expect(next.closing, 10);
      expect(next.damageCost, -2000);
    },
  );
  testWidgets('accountant cannot open location management', (t) async {
    final api = CashAccount(role: 'accountant');
    final s = CloudSession(api, MemoryVault());
    await s.start();
    await s.login('test', 'password');
    await t.pumpWidget(MaterialApp(home: LocationsPage(session: s)));
    await t.pumpAndSettle();
    expect(find.text('Add location'), findsNothing);
    expect(api.calls, isEmpty);
    s.dispose();
  });
  testWidgets('agent more offers cash send and removes old explanatory note', (
    t,
  ) async {
    final (s, store) = await openCash(MemoryVault(), CashRemote());
    await t.pumpWidget(IntegrityApp(store: store));
    await t.pumpAndSettle();
    await t.tap(find.text('More').last);
    await t.pumpAndSettle();
    expect(find.text('Send Cash in Hand'), findsOneWidget);
    expect(
      find.textContaining(
        'Your dashboard, stock, sales and activity show only',
      ),
      findsNothing,
    );
    await t.tap(find.text('Send Cash in Hand'));
    await t.pumpAndSettle();
    expect(find.text('To Account'), findsOneWidget);
    expect(find.text('Take photo'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    store.dispose();
    s.dispose();
  });
}
