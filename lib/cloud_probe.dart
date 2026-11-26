import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:supabase/supabase.dart' as sb;

// Publishable configuration only. Never put a secret/service_role key here.
const supabaseProjectUrl = 'https://jpyudgybisrpojbatxuz.supabase.co';
const supabasePublishableKey = 'sb_publishable_Wozr6D0vfnBk2rqC0SE6zg_l-Xt1PRe';
const probeTable = 'integrity_connection_probe';
typedef ProbeRow = Map<String, dynamic>;
typedef ProbeStatus = void Function(bool ready, String? problem);

abstract class ProbeBackend {
  void startSignal(ProbeStatus status, void Function(String, ProbeRow) receive);
  void startDatabase(ProbeStatus status, void Function(ProbeRow) receive);
  Future<void> broadcast(String event, ProbeRow payload);
  Future<ProbeRow?> readCounter();
  Future<ProbeRow> increment(String device);
  Future<void> close();
}

class SupabaseProbeBackend implements ProbeBackend {
  final sb.SupabaseClient client;
  sb.RealtimeChannel? signalChannel, databaseChannel;
  SupabaseProbeBackend()
    : client = sb.SupabaseClient(supabaseProjectUrl, supabasePublishableKey);
  void _status(
    sb.RealtimeSubscribeStatus state,
    dynamic error,
    ProbeStatus callback,
  ) {
    switch (state) {
      case sb.RealtimeSubscribeStatus.subscribed:
        callback(true, null);
      case sb.RealtimeSubscribeStatus.channelError:
        callback(
          false,
          'Connection failed. Check internet access, then reconnect.',
        );
      case sb.RealtimeSubscribeStatus.timedOut:
        callback(false, 'Connection timed out. Reconnect to try again.');
      case sb.RealtimeSubscribeStatus.closed:
        callback(false, 'Disconnected.');
    }
  }

  @override
  void startSignal(
    ProbeStatus status,
    void Function(String, ProbeRow) receive,
  ) {
    signalChannel =
        client.channel(
            'integrity-connectivity-v1',
            opts: const sb.RealtimeChannelConfig(ack: true, self: false),
          )
          ..onBroadcast(
            event: 'probe_ping',
            callback: (p) => receive('probe_ping', p),
          )
          ..onBroadcast(
            event: 'probe_ack',
            callback: (p) => receive('probe_ack', p),
          )
          ..subscribe((s, e) => _status(s, e, status));
  }

  @override
  void startDatabase(ProbeStatus status, void Function(ProbeRow) receive) {
    databaseChannel = client.channel('integrity-saved-test-v1')
      ..onPostgresChanges(
        event: sb.PostgresChangeEvent.update,
        schema: 'public',
        table: probeTable,
        callback: (p) => receive(p.newRecord),
      )
      ..subscribe((s, e) => _status(s, e, status));
  }

  @override
  Future<void> broadcast(String event, ProbeRow payload) async {
    final channel = signalChannel;
    if (channel == null) throw StateError('Not connected.');
    final result = await channel
        .sendBroadcastMessage(event: event, payload: payload)
        .timeout(const Duration(seconds: 12));
    if (result != sb.ChannelResponse.ok)
      throw StateError('The server did not acknowledge this signal.');
  }

  @override
  Future<ProbeRow?> readCounter() async => await client
      .from(probeTable)
      .select()
      .eq('id', 1)
      .maybeSingle()
      .timeout(const Duration(seconds: 12));
  @override
  Future<ProbeRow> increment(String device) async {
    final rows = await client
        .rpc('integrity_bump_probe', params: {'p_device': device})
        .timeout(const Duration(seconds: 12));
    if (rows is! List || rows.isEmpty)
      throw StateError('The test is not enabled.');
    return Map<String, dynamic>.from(rows.first as Map);
  }

  @override
  Future<void> close() async {
    await client.dispose();
  }
}

class LiveProbeController extends ChangeNotifier {
  final ProbeBackend backend;
  final String device;
  bool signalReady = false,
      databaseLive = false,
      sending = false,
      saving = false,
      reading = false,
      closed = false;
  int sent = 0, received = 0, confirmed = 0, remoteDatabaseUpdates = 0;
  ProbeRow? counter;
  String? signalProblem, databaseProblem, actionProblem;
  final List<String> activity = [];
  final Set<String> _seen = {}, _pending = {};
  LiveProbeController(this.backend, {String? device})
    : device = device ?? _code();
  static String _code() => List.generate(
    4,
    (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join().toUpperCase();
  bool get activeCounter {
    final expiry = DateTime.tryParse(
      counter?['enabled_until']?.toString() ?? '',
    );
    return expiry != null && expiry.isAfter(DateTime.now().toUtc());
  }

  void _notify() {
    if (!closed) notifyListeners();
  }

  void _log(String message) {
    final t = DateTime.now();
    activity.insert(
      0,
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}  $message',
    );
    if (activity.length > 12) activity.removeLast();
  }

  void start() {
    backend.startSignal((ready, problem) {
      if (closed) return;
      signalReady = ready;
      signalProblem = problem;
      _notify();
    }, _receive);
    backend.startDatabase((ready, problem) {
      if (closed) return;
      databaseLive = ready;
      if (!ready && problem != null) databaseProblem = problem;
      _notify();
      if (ready) unawaited(refreshCounter());
    }, (row) => _merge(row, fromRealtime: true));
    unawaited(refreshCounter());
  }

  Future<void> sendPing() async {
    if (closed || !signalReady || sending) return;
    sending = true;
    actionProblem = null;
    _notify();
    final id = '$device-${_code()}';
    _pending.add(id);
    if (_pending.length > 100) _pending.remove(_pending.first);
    try {
      await backend.broadcast('probe_ping', {
        'id': id,
        'device': device,
        'version': 1,
      });
      if (closed) return;
      sent++;
      _log('Signal accepted by server.');
    } catch (_) {
      if (!closed) {
        _pending.remove(id);
        actionProblem = 'Signal not confirmed by the server. Check the connection and try again.';
      }
    } finally {
      sending = false;
      _notify();
    }
  }

  void _receive(String event, ProbeRow p) {
    if (closed || p['version'] != 1) return;
    final other = p['device'], id = p['id'];
    if (other is! String ||
        !RegExp(r'^[A-F0-9]{8}$').hasMatch(other) ||
        other == device ||
        id is! String ||
        !RegExp(r'^[A-F0-9]{8}-[A-F0-9]{8}$').hasMatch(id))
      return;
    if (event == 'probe_ack' && p['to'] == device && _pending.remove(id)) {
      confirmed++;
      _log('Another device ($other) confirmed your signal.');
      _notify();
    } else if (event == 'probe_ping' &&
        id.startsWith('$other-') &&
        _seen.add(id)) {
      if (_seen.length > 200) _seen.remove(_seen.first);
      received++;
      _log('Signal received from $other.');
      _notify();
      unawaited(_ack(other, id));
    }
  }

  Future<void> _ack(String other, String id) async {
    try {
      await backend.broadcast('probe_ack', {
        'id': id,
        'device': device,
        'to': other,
        'version': 1,
      });
    } catch (_) {
      if (!closed) {
        actionProblem =
            'Signal received, but its acknowledgement could not be sent.';
        _notify();
      }
    }
  }

  void _merge(ProbeRow row, {bool fromRealtime = false}) {
    if (closed ||
        row['id'] != 1 ||
        row['revision'] is! num ||
        (row['revision'] as num) < 0 ||
        (row['revision'] as num) > 10000)
      return;
    final revision = (row['revision'] as num).toInt();
    if (counter != null && revision <= (counter!['revision'] as num).toInt())
      return;
    counter = Map.of(row);
    databaseProblem = null;
    if (fromRealtime && row['last_device'] != device) {
      remoteDatabaseUpdates++;
      _log('Saved update #$revision arrived from another device.');
    }
    _notify();
  }

  Future<void> refreshCounter() async {
    if (closed || reading) return;
    reading = true;
    _notify();
    try {
      final row = await backend.readCounter();
      if (closed) return;
      if (row == null) {
        counter = null;
        databaseProblem = 'Database test is not enabled or has expired. Run 01_connection_test.sql in Supabase SQL Editor.';
      } else {
        _merge(row);
        databaseProblem = null;
      }
    } catch (_) {
      if (!closed) databaseProblem = 'Cannot read the test counter. Check internet access and run 01_connection_test.sql if it has not been installed.';
    } finally {
      reading = false;
      _notify();
    }
  }

  Future<void> increment() async {
    if (closed || saving || !activeCounter) return;
    saving = true;
    actionProblem = null;
    _notify();
    try {
      final row = await backend.increment(device);
      _merge(row);
      if (!closed) _log('Server saved counter #${row['revision']}.');
    } catch (_) {
      if (!closed) actionProblem = 'Save was not confirmed. It may have reached the server. Refresh the counter before trying again; this app does not retry writes automatically.';
    } finally {
      saving = false;
      _notify();
    }
  }

  @override
  void dispose() {
    closed = true;
    unawaited(backend.close());
    super.dispose();
  }
}
