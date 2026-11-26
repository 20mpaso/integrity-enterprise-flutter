// Standalone SDK-only failure/recovery tests: dart tool/verify_outbox.dart
import 'dart:async';
import 'dart:convert';

import '../lib/sync/outbox.dart';

void check(bool value, String description) {
  if (!value) throw StateError(description);
}

Future<void> fails(Future<void> Function() run) async {
  var caught = false;
  try {
    await run();
  } catch (_) {
    caught = true;
  }
  check(caught, 'Expected operation to fail.');
}

class MemoryDisk implements OutboxPersistence {
  String? raw;
  bool failWrite = false;
  @override
  Future<String?> read(SyncScope scope) async => raw;
  @override
  Future<void> write(SyncScope scope, String document) async {
    if (failWrite) throw StateError('Simulated full disk');
    raw = document;
  }
}

class Server implements OutboxTransport {
  @override
  SyncScope? activeScope;
  final Set<String> committed = {};
  final List<String> requests = [];
  Delivery response = Delivery.confirmed;
  bool loseAcknowledgement = false;
  void Function()? afterCommit;
  Server(this.activeScope);
  @override
  Future<SyncReply> deliver(Record operation) async {
    final id = operation['operation_id'] as String;
    requests.add(id);
    if (response == Delivery.confirmed) {
      committed.add(id); // Simulates required server idempotency.
      afterCommit?.call();
      if (loseAcknowledgement) throw TimeoutException('Lost acknowledgement');
    }
    return SyncReply(
      response,
      response == Delivery.conflict ? 'Insufficient stock' : null,
    );
  }
}

Future<void> main() async {
  const scope = SyncScope('business-a', 'user-a');
  var passed = 0;
  Future<void> test(String name, Future<void> Function() body) async {
    await body();
    passed++;
    print('PASS $name');
  }

  await test('write failure never reports a queued sale', () async {
    final disk = MemoryDisk()..failWrite = true;
    final box = Outbox(scope, disk);
    await box.load();
    await fails(() async {
      await box.enqueue('sale', {'quantity': 1});
    });
    check(box.pendingCount == 0 && disk.raw == null, 'Unsaved data published');
  });
  await test(
    'concurrent submissions survive process reconstruction without loss',
    () async {
      final disk = MemoryDisk();
      final box = Outbox(scope, disk);
      await box.load();
      final ids = await Future.wait(
        List.generate(20, (i) => box.enqueue('sale', {'n': i})),
      );
      final restored = Outbox(scope, disk);
      await restored.load();
      check(
        restored.pendingCount == 20 && ids.toSet().length == 20,
        'Lost records or duplicate IDs',
      );
      check(restored.items.last['payload']['n'] == 19, 'FIFO lost');
    },
  );
  await test(
    'lost acknowledgement reuses ID and respects backoff across restart',
    () async {
      var now = DateTime.utc(2026, 10, 31);
      final disk = MemoryDisk();
      final box = Outbox(scope, disk, clock: () => now);
      await box.load();
      final id = await box.enqueue('sale', {'quantity': 2});
      final server = Server(scope)..loseAcknowledgement = true;
      await box.flush(server);
      final restored = Outbox(scope, disk, clock: () => now);
      await restored.load();
      await restored.flush(server);
      check(server.requests.length == 1, 'Backoff ignored');
      now = now.add(const Duration(seconds: 6));
      server.loseAcknowledgement = false;
      await restored.flush(server);
      check(
        server.requests.length == 2 && server.requests.every((x) => x == id),
        'Retry changed identity',
      );
      check(
        server.committed.length == 1 && restored.pendingCount == 0,
        'Duplicate posting or not cleared',
      );
    },
  );
  await test(
    'disk failure after remote commit safely replays after restart',
    () async {
      final disk = MemoryDisk();
      final box = Outbox(scope, disk);
      await box.load();
      await box.enqueue('expense', {'amount_minor': 100});
      final server = Server(scope)
        ..afterCommit = () {
          disk.failWrite = true;
        };
      await fails(() => box.flush(server));
      disk.failWrite = false;
      server.afterCommit = null;
      final restored = Outbox(scope, disk);
      await restored.load();
      await restored.flush(server);
      check(
        server.committed.length == 1 && restored.pendingCount == 0,
        'Commit recovery failed',
      );
    },
  );
  await test(
    'wrong user and wrong business cannot flush another outbox',
    () async {
      final box = Outbox(scope, MemoryDisk());
      await box.load();
      await box.enqueue('sale', {'quantity': 1});
      final server = Server(const SyncScope('business-a', 'user-b'));
      await box.flush(server);
      server.activeScope = const SyncScope('business-b', 'user-a');
      await box.flush(server);
      server.activeScope = null;
      await box.flush(server);
      check(
        server.requests.isEmpty && box.pendingCount == 1,
        'Cross-account delivery',
      );
    },
  );
  await test('logout between deliveries prevents subsequent request', () async {
    final box = Outbox(scope, MemoryDisk());
    await box.load();
    await box.enqueue('sale', {'quantity': 1});
    await box.enqueue('sale', {'quantity': 2});
    final server = Server(scope);
    server.afterCommit = () {
      server.activeScope = null;
    };
    await box.flush(server);
    check(
      server.requests.length == 1 && box.pendingCount == 1,
      'Post-logout delivery',
    );
  });
  await test(
    'stock conflict persists and blocks dependent transactions',
    () async {
      final disk = MemoryDisk();
      final box = Outbox(scope, disk);
      await box.load();
      await box.enqueue('sale', {'quantity': 2});
      await box.enqueue('sale', {'quantity': 1});
      final server = Server(scope)..response = Delivery.conflict;
      await box.flush(server);
      final restored = Outbox(scope, disk);
      await restored.load();
      await restored.flush(server);
      check(
        server.requests.length == 1 && restored.pendingCount == 2,
        'Conflict discarded or retried',
      );
      check(
        restored.items.first['state'] == 'conflict',
        'Conflict not durable',
      );
    },
  );
  await test(
    'revoked membership retains pending data and blocks the batch',
    () async {
      final box = Outbox(scope, MemoryDisk());
      await box.load();
      await box.enqueue('sale', {'quantity': 2});
      await box.enqueue('sale', {'quantity': 1});
      final server = Server(scope)..response = Delivery.accessDenied;
      await box.flush(server);
      check(
        server.requests.length == 1 && box.pendingCount == 2,
        'Access denial lost data',
      );
    },
  );
  await test(
    'corrupt and wrong-scope files fail closed without overwriting',
    () async {
      final disk = MemoryDisk()..raw = '{broken';
      final box = Outbox(scope, disk);
      await fails(box.load);
      await fails(() async {
        await box.enqueue('sale', {'quantity': 1});
      });
      check(disk.raw == '{broken', 'Corrupt evidence overwritten');
      disk.raw = jsonEncode({
        'version': 1,
        'business_id': 'other',
        'user_id': 'user-a',
        'items': [],
      });
      await fails(box.load);
    },
  );
  await test(
    'caller cannot modify saved payload or exposed queue snapshot',
    () async {
      final box = Outbox(scope, MemoryDisk());
      await box.load();
      final payload = {
        'nested': {'quantity': 1},
      };
      await box.enqueue('sale', payload);
      payload['nested']!['quantity'] = 99;
      box.items.first['payload']['nested']['quantity'] = 88;
      check(
        box.items.first['payload']['nested']['quantity'] == 1,
        'Saved payload mutated',
      );
    },
  );
  print(
    '$passed outbox recovery tests passed. Backend/phone integration is not covered.',
  );
}
