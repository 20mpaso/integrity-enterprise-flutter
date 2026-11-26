import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:integrity_flutter/cloud_auth.dart';
import 'package:integrity_flutter/shared_store.dart';
import 'package:integrity_flutter/ledger.dart' as l;
import 'cloud_auth_test.dart' show MemoryVault, FakeAccount;

class Server {
  final data = l.initial();
  final accepted = <String, String>{}, owners = <String, String>{};
  int calls = 0;
  Server() {
    data['revision'] = 2;
    data['products'] = [
      {
        'id': 'p1',
        'name': 'Rice',
        'sku': 'RICE',
        'price': 1500,
        'low': 2,
        'revision': 1,
        'active': true,
      },
    ];
    l.post(data, {
      'type': 'opening',
      'product': 'p1',
      'qty': 10,
      'unitCost': 500,
    });
    l.post(data, {'type': 'capital', 'account': 'cash', 'amount': 100000});
  }
  CloudRow snapshot(String user) => {
    ...l.copy(data),
    'role': 'owner',
    'member_id': 'member-a',
    'confirmed_ids': owners.keys.where((id) => owners[id] == user).toList(),
  };
  CloudRow send(String user, String id, CloudRow body) {
    calls++;
    final raw = jsonEncode(body);
    if (accepted.containsKey(id)) {
      if (accepted[id] != raw || owners[id] != user)
        throw const SyncFailure('Identifier used', rejected: true);
    } else {
      final candidate = l.copy(data);
      try {
        if (body['kind'] == 'event') {
          final e = l.post(candidate, body['payload']);
          e['id'] = id;
        } else if (body['kind'] == 'product') {
          final p = l.copy(body['payload']);
          final all = l.rows(candidate['products']),
              i = all.indexWhere((x) => x['id'] == p['id']);
          if ((i < 0 ? 0 : all[i]['revision']) != p['revision'])
            throw const FormatException('Product changed');
          p['revision']++;
          if (i < 0) {
            all.add(p);
          } else {
            all[i] = p;
          }
        }
      } on FormatException catch (e) {
        throw SyncFailure('${e.message}', rejected: true);
      }
      candidate['revision'] = (data['revision'] as int) + 1;
      data
        ..clear()
        ..addAll(candidate);
      accepted[id] = raw;
      owners[id] = user;
    }
    return {'operation_id': id, 'snapshot': snapshot(user)};
  }
}

class FakeRemote implements SharedApi {
  final Server server;
  final String user;
  bool offline = false, loseAck = false;
  Completer<void>? hold;
  final sent = Completer<void>();
  FakeRemote(this.server, [this.user = 'user-a']);
  @override
  Future<CloudRow> snapshot(String business) async {
    if (offline) throw const SyncFailure('Offline');
    return server.snapshot(user);
  }

  @override
  Future<CloudRow> send(String business, String id, CloudRow body) async {
    if (offline) throw const SyncFailure('Offline');
    final r = server.send(user, id, body);
    if (!sent.isCompleted) sent.complete();
    if (hold != null) await hold!.future;
    if (loseAck) {
      loseAck = false;
      throw const SyncFailure('Response lost');
    }
    return r;
  }

  @override
  Stream<void> watch(String business) => const Stream.empty();
  @override
  Future<void> close() async {}
}

Future<(CloudSession, SharedBusinessStore)> start(
  MemoryVault vault,
  FakeRemote remote, {
  String user = 'user-a',
}) async {
  final s = CloudSession(FakeAccount(user: user), vault);
  await s.start();
  await s.login(user, 'password');
  final store = SharedBusinessStore(s, remote, vault);
  await store.load();
  await store.sync();
  return (s, store);
}

CloudRow sale([int qty = 1]) => {
  'type': 'sale',
  'location': 'store',
  'account': 'cash',
  'lines': [
    {'product': 'p1', 'qty': qty, 'price': 1500, 'discount': 0},
  ],
};
void main() {
  test(
    'offline save survives restart and lost response retry posts once',
    () async {
      final vault = MemoryVault(), server = Server();
      final remote = FakeRemote(server);
      final (s, store) = await start(vault, remote);
      remote.offline = true;
      final event = await store.post(sale());
      await store.sync();
      expect(event['receipt'], startsWith('PENDING-'));
      expect(store.pendingCount, 1);
      final id = store.pending.single['id'];
      expect(vault.values[store.key], contains(id));
      store.dispose();
      s.dispose();
      final again = FakeRemote(server)..loseAck = true;
      final (s2, store2) = await start(vault, again);
      await store2.sync();
      expect(server.accepted.length, 1);
      expect(
        l.rows(server.data['events']).where((e) => e['type'] == 'sale').length,
        1,
      );
      expect(store2.pendingCount, 0);
      expect(l.calculate(store2.db).stock['p1']!['store'], 9);
      store2.dispose();
      s2.dispose();
    },
  );
  test('failed local save does not expose or send transaction', () async {
    final vault = MemoryVault(), server = Server();
    final (s, store) = await start(vault, FakeRemote(server));
    vault.fail = true;
    await expectLater(store.post(sale()), throwsStateError);
    expect(store.pendingCount, 0);
    expect(server.accepted, isEmpty);
    expect(l.calculate(store.db).stock['p1']!['store'], 10);
    store.dispose();
    s.dispose();
  });
  test('server rejection stays visible until explicit cancellation', () async {
    final vault = MemoryVault(),
        server = Server(),
        remote = FakeRemote(Server());
    remote.offline = false;
    final (s, store) = await start(vault, FakeRemote(server));
    // Simulate another phone selling stock after this phone loaded its cache.
    server.send('user-b', 'other-sale', {'kind': 'event', 'payload': sale(10)});
    await store.post(sale(2));
    await store.sync();
    expect(store.pendingCount, 1);
    expect(store.hasConflict, true);
    await store.retry();
    expect(store.pending.single['rejected'], true);
    await store.cancelRejected(store.pending.single['id']);
    expect(store.pendingCount, 0);
    expect(l.calculate(store.db).stock['p1']!['store'], 0);
    store.dispose();
    s.dispose();
  });
  test(
    'logout during a server commit retains pending change for its original user',
    () async {
      final vault = MemoryVault(), server = Server();
      final remote = FakeRemote(server)..hold = Completer<void>();
      final (s, store) = await start(vault, remote);
      await store.post(sale());
      await remote.sent.future;
      await s.logout();
      remote.hold!.complete();
      await store.sync();
      expect(store.pendingCount, 1);
      expect(server.accepted.length, 1);
      store.dispose();
      s.dispose();
      final (s2, other) = await start(
        vault,
        FakeRemote(server, 'user-b'),
        user: 'user-b',
      );
      expect(other.pendingCount, 0);
      expect(other.key, isNot(contains('user-a')));
      other.dispose();
      s2.dispose();
    },
  );
  test(
    'two accounts receive the same confirmed sale without replaying local pending effects',
    () async {
      final server = Server();
      final (sa, a) = await start(MemoryVault(), FakeRemote(server));
      final (sb, b) = await start(
        MemoryVault(),
        FakeRemote(server, 'user-b'),
        user: 'user-b',
      );
      await a.post(sale(3));
      await a.sync();
      await b.sync();
      expect(l.calculate(a.db).stock['p1']!['store'], 7);
      expect(l.calculate(b.db).stock['p1']!['store'], 7);
      expect(l.calculate(a.db).balances, l.calculate(b.db).balances);
      a.dispose();
      b.dispose();
      sa.dispose();
      sb.dispose();
    },
  );
  test(
    'eight users reconnect with lost acknowledgements and converge',
    () async {
      final server = Server();
      final devices = <(CloudSession, SharedBusinessStore, FakeRemote)>[];
      addTearDown(() {
        for (final d in devices) {
          d.$2.dispose();
          d.$1.dispose();
        }
      });
      for (var i = 0; i < 8; i++) {
        final user = 'multi-$i', remote = FakeRemote(server, 'multi-$i');
        final (session, store) = await start(MemoryVault(), remote, user: user);
        devices.add((session, store, remote));
        remote.offline = true;
      }
      await Future.wait(devices.map((d) => d.$2.post(sale())));
      await Future.wait(devices.map((d) => d.$2.sync()));
      expect(server.accepted, isEmpty);
      expect(devices.every((d) => d.$2.pendingCount == 1), true);
      for (var i = 0; i < devices.length; i++) {
        devices[i].$3.offline = false;
        devices[i].$3.loseAck = i % 3 == 0;
      }
      for (var round = 0; round < 3; round++) {
        await Future.wait(devices.map((d) => d.$2.sync(force: true)));
      }
      expect(server.accepted.length, 8);
      final totals = l.calculate(server.data);
      expect(totals.stock['p1']!['store'], 2);
      for (final d in devices) {
        expect(d.$2.pendingCount, 0);
        expect(l.calculate(d.$2.db).stock['p1']!['store'], 2);
        expect(l.calculate(d.$2.db).balances, totals.balances);
        expect(
          l.rows(d.$2.db['events']).where((e) => e['type'] == 'sale').length,
          8,
        );
        expect(server.snapshot(d.$3.user)['confirmed_ids'], hasLength(1));
      }
    },
  );
  test(
    'twelve users competing for ten units retain two rejected sales',
    () async {
      final server = Server();
      final devices = <(CloudSession, SharedBusinessStore, FakeRemote)>[];
      addTearDown(() {
        for (final d in devices) {
          d.$2.dispose();
          d.$1.dispose();
        }
      });
      for (var i = 0; i < 12; i++) {
        final user = 'stock-$i', remote = FakeRemote(server, 'stock-$i');
        final (session, store) = await start(MemoryVault(), remote, user: user);
        devices.add((session, store, remote));
        remote.offline = true;
      }
      await Future.wait(devices.map((d) => d.$2.post(sale())));
      await Future.wait(devices.map((d) => d.$2.sync()));
      for (final d in devices) {
        d.$3.offline = false;
      }
      await Future.wait(devices.map((d) => d.$2.sync(force: true)));
      expect(server.accepted.length, 10);
      expect(l.calculate(server.data).stock['p1']!['store'], 0);
      final rejected = devices.where((d) => d.$2.hasConflict).toList();
      expect(rejected, hasLength(2));
      for (final d in rejected) {
        expect(d.$2.pendingCount, 1);
        expect(d.$2.pending.single['rejected'], true);
        await d.$2.retry();
        expect(d.$2.pendingCount, 1);
      }
      expect(server.accepted.length, 10);
      expect(l.calculate(server.data).stock['p1']!['store'], 0);
    },
  );
}
