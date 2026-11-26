import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'payment_proof.dart';

import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:supabase/supabase.dart' as sb;

import 'cloud_auth.dart';
import 'ledger.dart' as l;
import 'storage.dart';

String normalizeCustomerPhone(String input) {
  var phone = input.replaceAll(RegExp(r'[ ()+.-]'), '');
  if (phone.startsWith('0')) phone = '265${phone.substring(1)}';
  l.check(
    RegExp(r'^[1-9][0-9]{7,14}$').hasMatch(phone),
    'Enter a valid customer phone number, including the country code for numbers outside Malawi.',
  );
  return phone;
}

String operationId() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 15) | 64;
  b[8] = (b[8] & 63) | 128;
  b[15] = r.nextInt(256);
  final h = b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

class SyncFailure implements Exception {
  final String message;
  final bool rejected, denied;
  const SyncFailure(this.message, {this.rejected = false, this.denied = false});
  @override
  String toString() => message;
}

abstract class SharedApi {
  Future<CloudRow> snapshot(String business);
  Future<CloudRow> send(String business, String id, CloudRow body);
  Stream<void> watch(String business);
  Future<void> close();
}

class SupabaseSharedApi implements SharedApi {
  final sb.SupabaseClient client;
  sb.RealtimeChannel? _channel;
  final _signals = StreamController<void>.broadcast();
  final SecureVault proofVault;
  SupabaseSharedApi(this.client, {SecureVault? proofVault})
    : proofVault = proofVault ?? DeviceVault();
  Future<CloudRow> _call(String name, CloudRow args) async {
    try {
      return Map<String, dynamic>.from(
        await client
                .rpc(name, params: args)
                .timeout(const Duration(seconds: 20))
            as Map,
      );
    } on sb.PostgrestException catch (e) {
      final denied = ['42501', 'PGRST301', 'PGRST303'].contains(e.code);
      final rejected = [
        'P0001',
        '23505',
        '23503',
        '23514',
        '22003',
        '22P02',
        '22023',
      ].contains(e.code);
      throw SyncFailure(
        e.code == 'P0001'
            ? e.message
            : denied
            ? 'Your account needs verification. Sign in again.'
            : rejected
            ? 'This change could not be accepted. Review the values and refresh.'
            : 'Server unavailable. Your changes remain saved.',
        denied: denied,
        rejected: rejected,
      );
    } on SocketException {
      throw const SyncFailure('Offline. Changes are saved on this device.');
    } on http.ClientException {
      throw const SyncFailure('Offline. Changes are saved on this device.');
    } on TimeoutException {
      throw const SyncFailure(
        'Connection timed out. Changes are saved for retry.',
      );
    }
  }

  @override
  Future<CloudRow> snapshot(String business) =>
      _call('integrity_snapshot', {'p_business_id': business});
  @override
  Future<CloudRow> send(String business, String id, CloudRow body) async {
    final isCash = body['kind'] == 'cash';
    final path =
        body['payload']?[isCash ? 'cash_proof_path' : 'payment_proof_path']
            as String?;
    if (path != null && path.isNotEmpty) {
      if (!path.startsWith('$business/${client.auth.currentUser?.id}/'))
        throw const SyncFailure(
          'Payment photo belongs to another account.',
          rejected: true,
        );
      try {
        await PaymentProofs.upload(
          client,
          proofVault,
          path,
          storageBucket: isCash
              ? 'integrity-cash-proofs'
              : PaymentProofs.bucket,
        );
      } catch (_) {
        throw const SyncFailure(
          'Payment photo upload pending. Keep the app open with internet to retry.',
        );
      }
    }
    return _call('integrity_command', {
      'p_business_id': business,
      'p_operation_id': id,
      'p_body': body,
    });
  }

  @override
  Stream<void> watch(String business) {
    _channel = client
        .channel('business-$business')
        .onPostgresChanges(
          event: sb.PostgresChangeEvent.update,
          schema: 'public',
          table: 'businesses',
          filter: sb.PostgresChangeFilter(
            type: sb.PostgresChangeFilterType.eq,
            column: 'id',
            value: business,
          ),
          callback: (_) {
            if (!_signals.isClosed) _signals.add(null);
          },
        )
        .subscribe();
    return _signals.stream;
  }

  @override
  Future<void> close() async {
    if (_channel != null) await client.removeChannel(_channel!);
    await _signals.close();
  }
}

/// One encrypted atomic document contains confirmed records AND the outbox.
/// A server acknowledgement can never remove a queued change without also saving
/// the resulting confirmed snapshot. Legacy phone records are never loaded here.
class SharedBusinessStore extends BusinessStore {
  final CloudSession session;
  final SharedApi remote;
  final SecureVault vault;
  final String business, user, role;
  CloudRow _confirmed = l.initial();
  List<CloudRow> _pending = [], _cancelled = [];
  Future<void> _serial = Future<void>.value();
  Future<void>? _syncing;
  Timer? _timer;
  StreamSubscription<void>? _watch;
  bool _closed = false, _loaded = false;
  String status = 'Opening shared records…';
  bool online = false;
  DateTime? lastSync;
  SharedBusinessStore(this.session, this.remote, this.vault)
    : business = session.businessId!,
      user = session.userId!,
      role = session.role!;
  String get key => 'shared-$business-$user-$role';
  bool get active =>
      !_closed &&
      session.ready &&
      session.businessId == business &&
      session.userId == user &&
      session.role == role;
  int get pendingCount => _pending.length;
  bool get syncing => _syncing != null;
  List<CloudRow> get pending => _pending.map(l.copy).toList();
  bool get hasConflict => _pending.any((x) => x['state'] == 'conflict');
  void _notify() {
    if (!_closed) notifyListeners();
  }

  Future<T> _exclusive<T>(Future<T> Function() f) {
    final c = Completer<T>();
    _serial = _serial.then((_) async {
      try {
        c.complete(await f());
      } catch (e, s) {
        c.completeError(e, s);
      }
    });
    return c.future;
  }

  void _require() {
    l.check(active, 'Sign in to the original business account.');
    l.check(_loaded, 'Wait for records to open.');
    l.check(
      db['reset_in_progress'] != true,
      'Business reset is in progress. Finish Reset Data before adding records.',
    );
  }

  CloudRow _snapshot(CloudRow value) {
    l.check(
      value['version'] == 1 &&
          value['role'] == role &&
          value['settings'] is Map &&
          value['products'] is List &&
          value['agents'] is List &&
          value['events'] is List &&
          value['revision'] is int,
      'Shared records could not be verified.',
    );
    if (role == 'sales_agent')
      l.check(value['available'] is Map, 'Agent stock could not be verified.');
    return l.copy(value);
  }

  @override
  Future<void> load() async {
    await _exclusive(() async {
      final raw = await vault.read(key);
      if (raw != null) {
        final doc = jsonDecode(raw) as CloudRow;
        l.check(
          doc['version'] == 1 &&
              doc['business'] == business &&
              doc['user'] == user &&
              doc['role'] == role,
          'Saved records belong to another account.',
        );
        _confirmed = _snapshot(Map<String, dynamic>.from(doc['confirmed']));
        _pending = l.rows(doc['pending']).map(l.copy).toList();
        _cancelled = l.rows(doc['cancelled'] ?? []).map(l.copy).toList();
        final ids = <String>{};
        for (final op in _pending) {
          l.check(
            op['id'] is String &&
                ids.add(op['id']) &&
                op['body'] is Map &&
                ['pending', 'conflict'].contains(op['state']),
            'Pending records need recovery. They have not been overwritten.',
          );
        }
        db = _project(_confirmed, _pending);
        _loaded = true;
        status = _pending.isEmpty
            ? 'Saved records · checking connection'
            : '${_pending.length} changes saved on this device';
      }
    });
    if (!_loaded) {
      if (!await session.refresh())
        throw const SyncFailure(
          'Connect to the internet to load this business for the first time.',
        );
      l.check(active, 'Your business access changed. Open the account again.');
      final fresh = _snapshot(await remote.snapshot(business));
      await _exclusive(() async {
        await _commit(fresh, []);
        _loaded = true;
      });
    }
    if (!active) return;
    _watch = remote.watch(business).listen((_) {
      unawaited(sync());
    }, onError: (Object _) {});
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      unawaited(sync());
    });
    _notify();
    unawaited(sync());
  }

  CloudRow _project(CloudRow confirmed, List<CloudRow> operations) {
    final result = l.copy(confirmed);
    final known = (confirmed['confirmed_ids'] ?? []) as List;
    for (final op in operations) {
      if (known.contains(op['id'])) continue;
      if (op['state'] == 'conflict') break;
      try {
        _apply(result, op);
      } catch (e) {
        op['state'] = 'conflict';
        op['reason'] = e is FormatException
            ? e.message.toString()
            : 'This pending change needs review.';
        break;
      }
    }
    return result;
  }

  CloudRow? _apply(CloudRow d, CloudRow op) {
    final body = op['body'] as CloudRow,
        p = l.copy(body['payload'] as CloudRow);
    final revision = (d['revision'] ?? 0) as int;
    CloudRow? result;
    switch (body['kind']) {
      case 'cash':
        result = _cash(d, p, op);
        break;
      case 'delivery':
        result = _delivery(d, p, op);
        break;
      case 'product':
        final list = l.rows(d['products']);
        final i = list.indexWhere((x) => x['id'] == p['id']);
        l.check(
          (i < 0 ? 0 : list[i]['revision']) == p['revision'],
          'Product changed on another device. Review this edit.',
        );
        p['revision'] = (p['revision'] as int) + 1;
        if (i < 0) {
          list.add(p);
        } else {
          list[i] = p;
        }
        result = p;
        break;
      case 'settings':
        l.check(
          p['revision'] == revision,
          'Business details changed. Review this edit.',
        );
        p.remove('revision');
        d['settings'] = p;
        result = p;
        break;
      case 'void':
        final live = l.rows(d['events']).where((e) => e['voided'] != true);
        l.check(
          live.isNotEmpty && live.last['id'] == p['id'],
          'Only the latest transaction can be corrected.',
        );
        l.voidLatest(d, p['reason']);
        break;
      case 'event':
        if (role == 'sales_agent') {
          result = p['type'] == 'expense'
              ? _agentExpense(d, p)
              : _agentSale(d, p);
        } else {
          final dates = l.rows(d['events']);
          final date =
              dates.isNotEmpty &&
                  (dates.last['date'] as String).compareTo(l.day()) > 0
              ? dates.last['date'] as String
              : l.day();
          result = l.post(d, p, onDate: date);
        }
        result['id'] = op['id'];
        result['pending'] = true;
        result['at'] = body['created_at'];
        if (result['type'] == 'sale')
          result['receipt'] = 'PENDING-${(op['id'] as String).substring(0, 8)}';
        break;
      default:
        throw const FormatException('Unknown pending operation.');
    }
    d['revision'] = revision + 1;
    d['seq'] = revision + 1;
    return result;
  }

  Future<CloudRow> sendCash(int amount, String destination, String proof) =>
      _exclusive(
        () async => (await _enqueue('cash', {
          'action': 'send',
          'amount': amount,
          'destination': destination,
          'cash_proof_path': proof,
        }))!,
      );

  Future<void> receiveCash(String id) async {
    await sync();
    l.check(online, 'Connect to the internet to receive cash.');
    await _exclusive(
      () => _enqueue('cash', {'action': 'receive', 'cash_id': id}),
    );
    await sync();
  }

  CloudRow _cash(CloudRow d, CloudRow p, CloudRow op) {
    l.check(
      d['cash_version'] == 1,
      'Sync the app before sending or receiving cash.',
    );
    final list = l.rows(d.putIfAbsent('cash_submissions', () => <CloudRow>[]));
    if (p['action'] == 'receive') {
      l.check(
        ['owner', 'accountant'].contains(role),
        'Owner or Accountant access required.',
      );
      final row = list.where((x) => x['id'] == p['cash_id']).firstOrNull;
      l.check(
        row != null &&
            row['status'] == 'pending' &&
            row['resolution_pending'] != true,
        'Cash already received or awaiting sync.',
      );
      row!['resolution_pending'] = true;
      return row;
    }
    l.check(
      role == 'sales_agent' && p['action'] == 'send',
      'Sales agent access required.',
    );
    l.integer(p['amount'], 1);
    l.check(
      ['bank', 'airtel', 'mpamba'].contains(p['destination']),
      'Choose a destination account.',
    );
    l.check(
      (d['held_balance'] ?? 0) >= p['amount'],
      'Insufficient cash in hand.',
    );
    final path = p['cash_proof_path'] as String? ?? '';
    PaymentProofs.key(path);
    l.check(
      path.startsWith('$business/$user/'),
      'Take a proof photo using your account.',
    );
    d['held_balance'] = (d['held_balance'] ?? 0) - p['amount'];
    final row = <String, dynamic>{
      'id': op['id'],
      'agent': d['member_id'],
      'amount': p['amount'],
      'destination': p['destination'],
      'status': 'pending',
      'proof_state': 'available',
      'sent_at': op['body']['created_at'],
      'upload_pending': true,
    };
    list.add(row);
    l.rows(d['events']).add({
      'id': op['id'],
      'type': 'cash_sent',
      'cash_id': op['id'],
      'agent': d['member_id'],
      'from': 'agent:${d['member_id']}',
      'to': 'in_transit',
      'destination': p['destination'],
      'amount': p['amount'],
      'date': l.day(),
      'at': row['sent_at'],
      'pending': true,
    });
    return row;
  }

  CloudRow _agentExpense(CloudRow d, CloudRow input) {
    final member = d['member_id'];
    l.check(
      input['agent'] == member && input['account'] == 'agent:$member',
      'Record expenses only from your own held cash.',
    );
    l.check(
      ['Transport', 'Lunch', 'Airtime', 'Other'].contains(input['category']),
      'Choose an expense category.',
    );
    if (input['category'] == 'Other')
      l.check(
        (input['expense_detail'] ?? '').toString().trim().isNotEmpty,
        'Specify the expense.',
      );
    l.integer(input['amount'], 1);
    l.check(
      (d['held_balance'] ?? 0) >= input['amount'],
      'Insufficient held cash.',
    );
    d['held_balance'] = (d['held_balance'] ?? 0) - input['amount'];
    final e = {...input, 'date': l.day()};
    l.rows(d['events']).add(e);
    return e;
  }

  Future<String> savePaymentProof(Uint8List bytes) async {
    l.check(active, 'Your account needs verification.');
    final path = '$business/$user/${operationId()}.jpg';
    await PaymentProofs.save(vault, path, bytes);
    return path;
  }

  CloudRow _agentSale(CloudRow d, CloudRow input) {
    l.check(
      input['type'] == 'sale',
      'Sales agents can only post their own sales.',
    );
    final member = d['member_id'];
    l.check(
      input['location'] == member &&
          [
            'bank',
            'airtel',
            'mpamba',
            'agent:$member',
          ].contains(input['account']),
      'Choose your own stock and held money.',
    );
    input['phone'] = normalizeCustomerPhone(input['phone'] ?? '');
    l.check(
      (input['meeting_place'] ?? '').toString().trim().isNotEmpty,
      'Enter the meeting place.',
    );
    if (d['report_version'] == 1) {
      if (d['assigned_location_id'] != null)
        input['transaction_location_id'] = d['assigned_location_id'];
      final district = l
          .rows(d['transaction_locations'] ?? [])
          .where((x) => x['id'] == input['transaction_location_id'])
          .firstOrNull;
      l.check(
        district != null,
        'Your account needs an assigned location. Ask the owner to edit your user location, then sync.',
      );
      input['transaction_location_name'] = district!['district_name'];
      if (['bank', 'airtel', 'mpamba'].contains(input['account']))
        l.check(
          (input['payment_proof_path'] ?? '').toString().startsWith(
            '$business/$user/',
          ),
          'Take a payment proof photo.',
        );
    }
    final available = d['available'] as Map;
    final lines = l.rows(input['lines']);
    l.check(
      lines.isNotEmpty && lines.length <= 100,
      'Add products to the sale.',
    );
    l.check(
      lines.map((x) => x['product']).toSet().length == lines.length,
      'Combine repeated products.',
    );
    int total = 0;
    for (final x in lines) {
      final product = l
          .rows(d['products'])
          .where((p) => p['id'] == x['product'] && p['active'] != false)
          .firstOrNull;
      l.check(product != null, 'Product is unavailable.');
      l.integer(x['qty'], 1);
      l.integer(x['price']);
      l.check(
        x['price'] == product!['price'],
        'Use the current catalogue price.',
      );
      l.check(
        (available[x['product']] ?? 0) >= x['qty'],
        'Not enough stock assigned to you.',
      );
      available[x['product']] =
          (available[x['product']] as int) - (x['qty'] as int);
      x['name'] = product['name'];
      l.integer(x['discount']);
      l.check(
        x['discount'] <= x['qty'] * x['price'],
        'Discount exceeds the line amount.',
      );
      x['total'] =
          (x['qty'] as int) * (x['price'] as int) - (x['discount'] as int);
      total += x['total'] as int;
    }
    l.integer(total, 1);
    final event = {
      ...input,
      'total': total,
      'date': l.day(),
      'business': l.copy(d['settings']),
    };
    l.rows(d['events']).add(event);
    if (input['account'] == 'agent:$member')
      d['held_balance'] = (d['held_balance'] ?? 0) + total;
    return event;
  }

  Future<void> resolveDelivery(String id, bool accept, String reason) =>
      _exclusive(() async {
        await _enqueue('delivery', {
          'action': accept ? 'accept' : 'reject',
          'delivery_id': id,
          'note': reason,
        });
      });

  CloudRow _delivery(CloudRow d, CloudRow p, CloudRow op) {
    final deliveries = d.putIfAbsent('deliveries', () => <CloudRow>[]) as List;
    final member = d['member_id'];
    if (p['action'] == 'send') {
      l.integer(p['qty'], 1);
      l.check(p['from'] != p['to'], 'Choose another recipient.');
      l.check(
        role != 'sales_agent' || p['from'] == member,
        'Send only your own stock.',
      );
      l.check(
        p['kind'] != 'damage' ||
            (p['to'] == 'store' &&
                (p['note'] ?? '').toString().trim().isNotEmpty),
        'Send damage to the main store with a reason.',
      );
      final held = role == 'sales_agent'
          ? (d['available'][p['product']] ?? 0) as int
          : (l.calculate(d).stock[p['product']]?[p['from']] ?? 0) -
                l.sum(
                  deliveries.where(
                    (x) =>
                        x['status'] == 'pending' &&
                        x['from'] == p['from'] &&
                        x['product'] == p['product'],
                  ),
                  (x) => x['qty'] as int,
                );
      l.check(
        held >= p['qty'],
        'Not enough available stock. Pending deliveries are reserved.',
      );
      if (role == 'sales_agent')
        d['available'][p['product']] = held - (p['qty'] as int);
      final delivery = {
        ...p,
        'id': op['id'],
        'status': 'pending',
        'upload_pending': true,
        'created_at': op['body']['created_at'],
      };
      deliveries.add(delivery);
      final event = {
        ...delivery,
        'type': p['kind'] == 'damage' ? 'damage_sent' : 'delivery_sent',
        'date': l.day(),
        'pending': true,
        'delivery_id': op['id'],
      };
      l.rows(d['events']).add(event);
      return event;
    }
    final delivery = deliveries
        .where((x) => x['id'] == p['delivery_id'])
        .firstOrNull;
    l.check(
      delivery != null &&
          delivery['status'] == 'pending' &&
          delivery['resolution_pending'] != true,
      'Delivery is already resolved or pending sync.',
    );
    l.check(
      delivery['to'] == member ||
          (delivery['to'] == 'store' && ['owner', 'accountant'].contains(role)),
      'Only the recipient can decide on this delivery.',
    );
    l.check(
      p['action'] == 'accept' || (p['note'] ?? '').toString().trim().isNotEmpty,
      'Enter a rejection reason.',
    );
    // Do not expose incoming stock before the server confirms acceptance.
    delivery['resolution_pending'] = true;
    return Map<String, dynamic>.from(delivery);
  }

  Future<void> _commit(
    CloudRow confirmed,
    List<CloudRow> pending, {
    List<CloudRow>? cancelled,
  }) async {
    final nextConfirmed = l.copy(confirmed),
        nextPending =
            (confirmed['reset_epoch'] ?? 0) != (_confirmed['reset_epoch'] ?? 0)
            ? <CloudRow>[]
            : pending.map(l.copy).toList();
    final projection = _project(nextConfirmed, nextPending),
        archive =
            (confirmed['reset_epoch'] ?? 0) != (_confirmed['reset_epoch'] ?? 0)
            ? <CloudRow>[]
            : cancelled ?? _cancelled;
    await vault.write(
      key,
      jsonEncode({
        'version': 1,
        'business': business,
        'user': user,
        'role': role,
        'confirmed': nextConfirmed,
        'pending': nextPending,
        'cancelled': archive,
      }),
    );
    _confirmed = nextConfirmed;
    _pending = nextPending;
    _cancelled = archive;
    db = projection;
    _notify();
  }

  Future<CloudRow?> _enqueue(String kind, CloudRow payload) async {
    _require();
    l.check(
      !hasConflict,
      'Review the pending change before adding more records.',
    );
    final op = {
      'id': operationId(),
      'state': 'pending',
      'body': {
        'kind': kind,
        'reset_epoch': _confirmed['reset_epoch'] ?? 0,
        'payload': l.copy(payload),
        'created_at': DateTime.now().toUtc().toIso8601String(),
      },
    };
    final preview = l.copy(db);
    final result = _apply(preview, op);
    await _commit(_confirmed, [..._pending, op]);
    status = 'Saved on this device · pending sync';
    unawaited(sync());
    return result;
  }

  @override
  Future<CloudRow> post(CloudRow input) => _exclusive(() async {
    busy = true;
    _notify();
    try {
      if (input['type'] == 'purchase')
        l.check(
          (input['supplier'] ?? '').toString().trim().isNotEmpty,
          'Enter the supplier name.',
        );
      if (input['type'] == 'stockmove' ||
          (role == 'sales_agent' && input['type'] == 'damage')) {
        return (await _enqueue('delivery', {
          'action': 'send',
          'kind': input['type'] == 'damage' ? 'damage' : 'stock',
          'product': input['product'],
          'qty': input['qty'],
          'from': input['from'] ?? input['location'],
          'to': input['to'] ?? 'store',
          'note': input['note'] ?? '',
        }))!;
      }
      return (await _enqueue('event', input))!;
    } finally {
      busy = false;
      _notify();
    }
  });
  @override
  Future<T> change<T>(T Function(CloudRow) action) => _exclusive(() async {
    _require();
    busy = true;
    _notify();
    try {
      final next = l.copy(db);
      final result = action(next);
      if (jsonEncode(next['agents']) != jsonEncode(db['agents']))
        throw const FormatException(
          'Create and manage agents in Administrator > Users.',
        );
      if (jsonEncode(next['products']) != jsonEncode(db['products'])) {
        final changed = l.rows(next['products']).where((p) {
          final old = l
              .rows(db['products'])
              .where((x) => x['id'] == p['id'])
              .firstOrNull;
          return jsonEncode(old) != jsonEncode(p);
        }).toList();
        l.check(
          changed.length == 1 &&
              l.rows(next['products']).length >= l.rows(db['products']).length,
          'Edit one product at a time.',
        );
        final p = changed.single,
            old = l
                .rows(db['products'])
                .where((x) => x['id'] == p['id'])
                .firstOrNull;
        if (old == null) p['id'] = operationId();
        p['revision'] = old?['revision'] ?? 0;
        p['active'] = old?['active'] ?? true;
        final saved = await _enqueue('product', p);
        return saved as T;
      }
      if (jsonEncode(next['settings']) != jsonEncode(db['settings'])) {
        await _enqueue('settings', {
          ...next['settings'],
          'revision': db['revision'],
        });
        return result;
      }
      if (jsonEncode(next['events']) != jsonEncode(db['events'])) {
        final e = l
            .rows(next['events'])
            .where(
              (e) =>
                  e['voided'] == true &&
                  l
                      .rows(db['events'])
                      .any((x) => x['id'] == e['id'] && x['voided'] != true),
            )
            .single;
        await _enqueue('void', {'id': e['id'], 'reason': e['voidReason']});
        return result;
      }
      return result;
    } finally {
      busy = false;
      _notify();
    }
  });
  @override
  Future<void> restore(CloudRow candidate) async {
    throw const FormatException(
      'Local backups cannot replace shared records. Keep the old backup for a reviewed import.',
    );
  }

  Future<void> retry() async {
    await _exclusive(() async {
      final pending = _pending.map(l.copy).toList();
      for (final x in pending) {
        x['state'] = 'pending';
        x.remove('reason');
      }
      await _commit(_confirmed, pending);
    });
    await sync(force: true);
  }

  Future<void> cancelRejected(String id) => _exclusive(() async {
    _require();
    l.check(
      _pending.isNotEmpty &&
          _pending.first['id'] == id &&
          _pending.first['rejected'] == true,
      'Reconnect and retry first to confirm this change was not accepted.',
    );
    await _commit(
      _confirmed,
      _pending.skip(1).toList(),
      cancelled: [
        ..._cancelled,
        {
          ..._pending.first,
          'cancelled_at': DateTime.now().toUtc().toIso8601String(),
        },
      ],
    );
    status = 'Rejected change cancelled. Review any dependent changes.';
    _notify();
  });
  Future<void> sync({bool force = false}) {
    if (_syncing != null) return _syncing!;
    if (!active || !_loaded) return Future<void>.value();
    final c = Completer<void>();
    _syncing = c.future;
    _notify();
    unawaited(() async {
      try {
        await _flush(force);
      } catch (_) {
        online = false;
        status = 'Connection unavailable. Pending changes remain saved.';
      } finally {
        _syncing = null;
        _notify();
        c.complete();
      }
    }());
    return c.future;
  }

  Future<void> _flush(bool force) async {
    if (!await session.refresh() || !active) {
      online = false;
      status = session.error ?? 'Sign in again to sync.';
      return;
    }
    var fresh = _snapshot(await remote.snapshot(business));
    if (!active) return;
    await _exclusive(() async {
      if (active && (fresh['revision'] as int) >= (_confirmed['revision'] ?? 0))
        await _commit(
          fresh,
          _pending
              .where(
                (x) =>
                    !(fresh['confirmed_ids'] as List? ?? []).contains(x['id']),
              )
              .toList(),
        );
    });
    online = true;
    while (active && _pending.isNotEmpty) {
      final head = l.copy(_pending.first);
      if (head['state'] == 'conflict' && !force) {
        status = head['reason'] ?? 'A change needs review.';
        return;
      }
      try {
        final reply = await remote.send(business, head['id'], head['body']);
        if (!active) return;
        l.check(
          reply['operation_id'] == head['id'],
          'The server acknowledgement did not match.',
        );
        fresh = _snapshot(Map<String, dynamic>.from(reply['snapshot']));
        await _exclusive(() async {
          if (!active) return;
          await _commit(
            (fresh['revision'] as int) >= (_confirmed['revision'] ?? 0)
                ? fresh
                : _confirmed,
            _pending.where((x) => x['id'] != head['id']).toList(),
          );
        });
      } on SyncFailure catch (e) {
        online = e.rejected;
        status = e.message;
        if (e.rejected)
          await _exclusive(() async {
            final pending = _pending.map(l.copy).toList();
            final found = pending
                .where((x) => x['id'] == head['id'])
                .firstOrNull;
            if (found != null) {
              found['state'] = 'conflict';
              found['reason'] = e.message;
              found['rejected'] = true;
              await _commit(_confirmed, pending);
            }
          });
        if (e.denied) await session.refresh();
        return;
      }
    }
    if (active) {
      lastSync = DateTime.now();
      status = 'All changes synced';
      online = true;
    }
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    _watch?.cancel();
    unawaited(remote.close());
    super.dispose();
  }
}
