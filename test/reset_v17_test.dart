import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:integrity_flutter/ledger.dart' as l;

import 'cloud_auth_test.dart' show MemoryVault;
import 'shared_store_test.dart' show Server, FakeRemote, start;

void main() {
  test(
    'reset epoch discards offline outbox before send and persists clean state',
    () async {
      final vault = MemoryVault(), remote = FakeRemote(Server());
      final (session, store) = await start(vault, remote);
      remote.offline = true;
      await store.post({
        'type': 'expense',
        'account': 'cash',
        'category': 'Transport',
        'amount': 100,
      });
      await store.sync();
      expect(store.pendingCount, 1);
      final calls = remote.server.calls;
      remote.server.data
        ..clear()
        ..addAll(l.initial())
        ..addAll({'revision': 50, 'reset_epoch': 1});
      remote.offline = false;
      await store.sync();
      expect(store.pendingCount, 0);
      expect(remote.server.calls, calls);
      expect(store.db['events'], isEmpty);
      expect(store.db['products'], isEmpty);
      final saved = jsonDecode((await vault.read(store.key))!);
      expect(saved['pending'], isEmpty);
      expect(saved['confirmed']['reset_epoch'], 1);
      await store.post({'type': 'capital', 'account': 'cash', 'amount': 100});
      await store.sync();
      expect(jsonDecode(remote.server.accepted.values.last)['reset_epoch'], 1);
      store.dispose();
      session.dispose();
    },
  );
}
