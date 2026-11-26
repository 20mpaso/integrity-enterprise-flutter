// Offline queue foundation. Not yet connected to BusinessStore or Supabase.
// The server adapter must validate membership and atomically deduplicate by ID.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

typedef Record = Map<String, dynamic>;

class SyncScope {
  final String businessId, userId;
  const SyncScope(this.businessId, this.userId);
  bool matches(SyncScope other) =>
      businessId == other.businessId && userId == other.userId;
  Record toJson() => {'business_id': businessId, 'user_id': userId};
}

/// Adapter must durably replace the whole document atomically before returning.
/// Use a separate encrypted, app-private store per business AND authenticated user.
/// Never implement this with the legacy integrity-v1.json file.
abstract class OutboxPersistence {
  Future<String?> read(SyncScope scope);
  Future<void> write(SyncScope scope, String document);
}

enum Delivery { confirmed, retry, conflict, accessDenied }

class SyncReply {
  final Delivery delivery;

  /// A safe user-facing reason; never raw auth/database exceptions or tokens.
  final String? reason;
  const SyncReply(this.delivery, [this.reason]);
}

abstract class OutboxTransport {
  /// Must reflect the current authenticated identity, not a caller-supplied ID.
  SyncScope? get activeScope;

  /// Must time out. Network uncertainty returns retry, preserving operation_id.
  /// Confirmation means a committed server result, including an idempotent replay.
  /// Every server request must recheck live active profile + membership + role.
  Future<SyncReply> deliver(Record operation);
}

/// Serial FIFO preserves local dependencies. A conflict blocks subsequent writes
/// until a future review workflow resolves it. Entries are never silently dropped.
class Outbox {
  final SyncScope scope;
  final OutboxPersistence persistence;
  final DateTime Function() clock;
  final String Function() newId;
  List<Record> _items = [];
  bool _loaded = false;
  Future<void> _serial = Future<void>.value();
  String? status;

  Outbox(
    this.scope,
    this.persistence, {
    DateTime Function()? clock,
    String Function()? newId,
  }) : clock = clock ?? DateTime.now,
       newId = newId ?? _uuid;

  List<Record> get items => _clone(_items);
  int get pendingCount => _items.length;

  static List<Record> _clone(List<Record> rows) =>
      (jsonDecode(jsonEncode(rows)) as List).cast<Record>();

  static String _uuid() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<T> _exclusive<T>(Future<T> Function() run) {
    final result = Completer<T>();
    _serial = _serial.then((_) async {
      try {
        result.complete(await run());
      } catch (error, stack) {
        result.completeError(error, stack);
      }
    });
    return result.future;
  }

  Future<void> load() => _exclusive(() async {
    if (_loaded) return;
    final raw = await persistence.read(scope);
    if (raw != null) {
      final document = jsonDecode(raw) as Record;
      if (document['version'] != 1 ||
          document['business_id'] != scope.businessId ||
          document['user_id'] != scope.userId) {
        throw const FormatException(
          'Offline records belong to another account or version.',
        );
      }
      final restored = (document['items'] as List).cast<Record>();
      final ids = <String>{};
      for (final row in restored) {
        if (row['business_id'] != scope.businessId ||
            row['user_id'] != scope.userId ||
            row['operation_id'] is! String ||
            !ids.add(row['operation_id'] as String) ||
            row['kind'] is! String ||
            row['payload'] is! Record ||
            !['pending', 'conflict'].contains(row['state']) ||
            row['attempts'] is! int ||
            (row['attempts'] as int) < 0 ||
            row['next_attempt_ms'] is! int) {
          throw const FormatException(
            'Offline records need recovery; they were not overwritten.',
          );
        }
      }
      _items = _clone(restored);
    }
    _loaded = true;
  });

  void _requireLoaded() {
    if (!_loaded)
      throw StateError('Load offline records before changing them.');
  }

  Future<void> _commit(List<Record> next) async {
    await persistence.write(
      scope,
      jsonEncode({'version': 1, ...scope.toJson(), 'items': next}),
    );
    _items = next; // Publish only AFTER a durable save.
  }

  /// Only domain commands belong here. Never enqueue login, passwords, sessions,
  /// administrator provisioning, or unrestricted table writes.
  Future<String> enqueue(String kind, Record payload) => _exclusive(() async {
    _requireLoaded();
    if (kind.isEmpty || payload.isEmpty)
      throw ArgumentError('An operation is required.');
    final id = newId();
    if (_items.any((row) => row['operation_id'] == id)) {
      throw StateError('Duplicate operation identifier.');
    }
    final next = _clone(_items)
      ..add({
        'operation_id': id,
        ...scope.toJson(),
        'kind': kind,
        'payload': jsonDecode(jsonEncode(payload)),
        'created_at': clock().toUtc().toIso8601String(),
        'state': 'pending',
        'attempts': 0,
        'next_attempt_ms': 0,
      });
    await _commit(next);
    status = 'Saved on this device; pending sync.';
    return id;
  });

  Future<void> flush(OutboxTransport transport) => _exclusive(() async {
    _requireLoaded();
    while (_items.isNotEmpty) {
      final active = transport.activeScope;
      if (active == null || !scope.matches(active)) {
        status = 'Sign in to the original account to sync these changes.';
        return;
      }
      final head = _items.first;
      if (head['state'] == 'conflict') {
        status = 'A pending change needs review before syncing can continue.';
        return;
      }
      if ((head['next_attempt_ms'] as int) > clock().millisecondsSinceEpoch)
        return;
      SyncReply reply;
      try {
        // Deliver an isolated copy: the adapter cannot mutate saved operations.
        reply = await transport
            .deliver(_clone([head]).single)
            .timeout(const Duration(seconds: 20));
      } catch (_) {
        // Unknown outcomes can be committed remotely. Retry the SAME UUID.
        reply = const SyncReply(Delivery.retry);
      }
      final next = _clone(_items);
      switch (reply.delivery) {
        case Delivery.confirmed:
          next.removeAt(0);
          await _commit(next);
          break;
        case Delivery.accessDenied:
          status = 'Access could not be verified. Pending changes are kept on this device.';
          return;
        case Delivery.conflict:
          next.first['state'] = 'conflict';
          next.first['reason'] = reply.reason ?? 'This change needs review.';
          await _commit(next);
          status = next.first['reason'] as String;
          return;
        case Delivery.retry:
          final attempts = (next.first['attempts'] as int) + 1;
          next.first['attempts'] = attempts;
          final seconds = min(300, 5 * (1 << min(attempts - 1, 6)));
          next.first['next_attempt_ms'] =
              clock().millisecondsSinceEpoch + seconds * 1000;
          await _commit(next);
          status = 'Waiting to sync. Your changes are saved on this device.';
          return;
      }
    }
    status = 'All pending changes confirmed by the server.';
  });
}
