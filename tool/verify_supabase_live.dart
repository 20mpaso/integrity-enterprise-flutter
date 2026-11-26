// Run with: dart run tool/verify_supabase_live.dart
// Add --database only after running supabase/01_connection_test.sql.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:supabase/supabase.dart';

class EnvProxy extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..findProxy = (uri) => HttpClient.findProxyFromEnvironment(uri);
}

Future<void> main(List<String> args) async {
  if (Platform.environment.containsKey('HTTPS_PROXY'))
    HttpOverrides.global = EnvProxy();
  const url = 'https://jpyudgybisrpojbatxuz.supabase.co',
      key = 'sb_publishable_Wozr6D0vfnBk2rqC0SE6zg_l-Xt1PRe';
  final a = SupabaseClient(url, key),
      b = SupabaseClient(url, key),
      started = DateTime.now();
  final topic = 'verify-${started.microsecondsSinceEpoch}';
  final received = Completer<void>();
  final id = '$topic-A';
  final ca = a.channel(
    topic,
    opts: const RealtimeChannelConfig(ack: true, self: false),
  );
  final cb = b.channel(
    topic,
    opts: const RealtimeChannelConfig(ack: true, self: false),
  );
  Future<void> join(RealtimeChannel c) async {
    final ready = Completer<void>();
    c.subscribe((state, error) {
      if (ready.isCompleted) return;
      if (state == RealtimeSubscribeStatus.subscribed)
        ready.complete();
      else if (state == RealtimeSubscribeStatus.channelError ||
          state == RealtimeSubscribeStatus.timedOut)
        ready.completeError(StateError('Subscription failed: $state'));
    });
    await ready.future.timeout(const Duration(seconds: 25));
  }

  try {
    cb.onBroadcast(
      event: 'verify',
      callback: (p) {
        if (p['id'] == id && !received.isCompleted) received.complete();
      },
    );
    await Future.wait([join(ca), join(cb)]);
    final clock = Stopwatch()..start();
    final ack = await ca.sendBroadcastMessage(
      event: 'verify',
      payload: {'id': id, 'synthetic': true},
    );
    if (ack != ChannelResponse.ok)
      throw StateError('Server rejected broadcast');
    await received.future.timeout(const Duration(seconds: 15));
    final results = <String, dynamic>{
      'checked_at_utc': DateTime.now().toUtc().toIso8601String(),
      'sdk': 'supabase 2.16.5',
      'two_client_broadcast': 'passed',
      'latency_ms': clock.elapsedMilliseconds,
      'business_records_modified': false,
      'database_test': 'not requested',
    };
    if (args.contains('--database')) {
      final change = Completer<int>();
      final dbChannel = b.channel('$topic-db')
        ..onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'integrity_connection_probe',
          callback: (p) {
            if (p.newRecord['last_device'] == 'AAAAAAAA' && !change.isCompleted)
              change.complete((p.newRecord['revision'] as num).toInt());
          },
        );
      await join(dbChannel);
      final saved = await a.rpc(
        'integrity_bump_probe',
        params: {'p_device': 'AAAAAAAA'},
      );
      final expected = (saved as List).single['revision'];
      final observed = await change.future.timeout(const Duration(seconds: 15));
      if (expected != observed) throw StateError('Revision mismatch');
      final fresh = await b
          .from('integrity_connection_probe')
          .select()
          .eq('id', 1)
          .single();
      if ((fresh['revision'] as num) < observed)
        throw StateError('Stored revision did not persist');
      results['database_test'] =
          'passed: RPC write, other-client realtime event, fresh REST read';
      results['revision'] = observed;
    }
    stdout.writeln(jsonEncode(results));
  } finally {
    await a.dispose();
    await b.dispose();
  }
}
