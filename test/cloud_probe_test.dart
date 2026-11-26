import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integrity_flutter/cloud_probe.dart';
import 'package:integrity_flutter/main.dart';

ProbeRow row(
  int revision, {
  String device = 'BBBBBBBB',
  bool expired = false,
}) => {
  'id': 1,
  'revision': revision,
  'last_device': device,
  'enabled_until': DateTime.now()
      .toUtc()
      .add(Duration(hours: expired ? -1 : 24))
      .toIso8601String(),
};

class FakeBackend implements ProbeBackend {
  late ProbeStatus signalStatus, databaseStatus;
  late void Function(String, ProbeRow) receive;
  late void Function(ProbeRow) databaseReceive;
  FakeBackend? peer;
  ProbeRow? current;
  Future<ProbeRow?>? delayedRead;
  bool failSend = false, failSave = false, failRead = false, disposed = false;
  int writes = 0;
  @override
  void startSignal(ProbeStatus s, void Function(String, ProbeRow) r) {
    signalStatus = s;
    receive = r;
    s(true, null);
  }

  @override
  void startDatabase(ProbeStatus s, void Function(ProbeRow) r) {
    databaseStatus = s;
    databaseReceive = r;
  }

  @override
  Future<void> broadcast(String event, ProbeRow payload) async {
    if (failSend) throw Exception('network');
    peer?.receive(event, Map.of(payload));
  }

  @override
  Future<ProbeRow?> readCounter() async {
    if (failRead) throw Exception('missing table');
    return delayedRead ?? current;
  }

  @override
  Future<ProbeRow> increment(String device) async {
    writes++;
    if (failSave) throw TimeoutException('unknown');
    return current = row((current?['revision'] ?? 0) + 1, device: device);
  }

  @override
  Future<void> close() async {
    disposed = true;
  }
}

void main() {
  test(
    'Two independent controllers confirm remote delivery without self confirmation',
    () async {
      final a = FakeBackend(), b = FakeBackend();
      a.peer = b;
      b.peer = a;
      final ca = LiveProbeController(a, device: 'AAAAAAAA'),
          cb = LiveProbeController(b, device: 'BBBBBBBB');
      ca.start();
      cb.start();
      await ca.sendPing();
      expect(ca.sent, 1);
      expect(ca.confirmed, 1);
      expect(ca.received, 0);
      expect(cb.received, 1);
      expect(cb.confirmed, 0);
      ca.dispose();
      cb.dispose();
    },
  );
  test(
    'A server acknowledgement alone does not claim another device received it',
    () async {
      final b = FakeBackend();
      final p = LiveProbeController(b, device: 'AAAAAAAA');
      p.start();
      await p.sendPing();
      expect(p.sent, 1);
      expect(p.confirmed, 0);
      b.receive('probe_ack', {
        'version': 1,
        'id': 'AAAAAAAA-11111111',
        'device': 'BBBBBBBB',
        'to': 'AAAAAAAA',
      });
      expect(p.confirmed, 0);
      b.signalStatus(false, 'Disconnected');
      await p.sendPing();
      expect(p.sent, 1);
      p.dispose();
    },
  );
  test('Duplicate, malformed and own broadcasts are ignored', () async {
    final b = FakeBackend();
    final c = LiveProbeController(b, device: 'AAAAAAAA');
    c.start();
    final message = {
      'version': 1,
      'id': 'BBBBBBBB-11111111',
      'device': 'BBBBBBBB',
    };
    b.receive('probe_ping', message);
    b.receive('probe_ping', message);
    b.receive('probe_ping', {
      'version': 1,
      'id': 'AAAAAAAA-11111111',
      'device': 'AAAAAAAA',
    });
    b.receive('probe_ping', {'version': 1, 'id': null, 'device': 123});
    expect(c.received, 1);
    c.dispose();
  });
  test(
    'Realtime revision cannot regress when an older REST read finishes later',
    () async {
      final read = Completer<ProbeRow?>(), b = FakeBackend();
      b.delayedRead = read.future;
      final p = LiveProbeController(b, device: 'AAAAAAAA');
      p.start();
      b.databaseReceive(row(5));
      b.databaseReceive(row(5));
      read.complete(row(2));
      await Future<void>.delayed(Duration.zero);
      expect(p.counter!['revision'], 5);
      expect(p.remoteDatabaseUpdates, 1);
      p.dispose();
    },
  );
  test(
    'Expired counters cannot be written and failed writes are not automatically retried',
    () async {
      final b = FakeBackend()..current = row(2, expired: true);
      final c = LiveProbeController(b, device: 'AAAAAAAA');
      c.start();
      await Future<void>.delayed(Duration.zero);
      await c.increment();
      expect(b.writes, 0);
      b.databaseReceive(row(3));
      b.failSave = true;
      await c.increment();
      expect(b.writes, 1);
      expect(c.counter!['revision'], 3);
      expect(c.actionProblem, contains('may have reached'));
      c.dispose();
    },
  );
  test(
    'Missing setup and late callbacks after disposal do not overwrite business data or notify disposed listeners',
    () async {
      final b = FakeBackend()..failRead = true;
      final p = LiveProbeController(b);
      p.start();
      await Future<void>.delayed(Duration.zero);
      expect(p.databaseProblem, contains('01_connection_test.sql'));
      p.dispose();
      b.signalStatus(true, null);
      b.databaseReceive(row(1));
      expect(b.disposed, true);
    },
  );
  testWidgets(
    'Reconnect and resume close old connections and ignore late callbacks',
    (t) async {
      final backends = <FakeBackend>[];
      await t.pumpWidget(
        MaterialApp(
          home: ConnectionTestPage(
            backendFactory: () {
              final backend = FakeBackend();
              backends.add(backend);
              return backend;
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Reconnect'));
      await t.pumpAndSettle();
      expect(backends.length, 2);
      expect(backends.first.disposed, true);
      backends.first.signalStatus(false, 'Old closed channel');
      await t.pumpAndSettle();
      expect(find.text('Old closed channel'), findsNothing);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(backends.length, 3);
      expect(backends[1].disposed, true);
      await t.pumpWidget(const SizedBox());
      expect(backends.last.disposed, true);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Connection test has usable controls at narrow and larger-text sizes',
    (t) async {
      final font = FontLoader('Manrope')
        ..addFont(
          Future.value(
            ByteData.sublistView(
              File('assets/fonts/Manrope.ttf').readAsBytesSync(),
            ),
          ),
        );
      await font.load();
      final root = Platform.environment['FLUTTER_ROOT'];
      if (root != null)
        await (FontLoader('MaterialIcons')..addFont(
              Future.value(
                ByteData.sublistView(
                  File(
                    '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
                  ).readAsBytesSync(),
                ),
              ),
            ))
            .load();
      for (final width in [320.0, 390.0]) {
        t.view.physicalSize = Size(width, 844);
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = width == 320 ? 1.3 : 1;
        final key = GlobalKey();
        final b = FakeBackend();
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: integrityTheme(),
              home: ConnectionTestPage(backendFactory: () => b),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(find.text('Send test signal'), findsOneWidget);
        await t.tap(find.text('Send test signal'));
        await t.pumpAndSettle();
        expect(find.text('Sent: 1   •   Received: 0'), findsOneWidget);
        if (width == 390)
          await t.runAsync(() async {
            final image =
                await (key.currentContext!.findRenderObject()
                        as RenderRepaintBoundary)
                    .toImage(pixelRatio: 2);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            Directory('test-output').createSync();
            File(
              'test-output/connection-screen.png',
            ).writeAsBytesSync(bytes!.buffer.asUint8List());
            image.dispose();
          });
        await t.scrollUntilVisible(
          find.text('Refresh saved counter'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      }
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
      t.platformDispatcher.clearTextScaleFactorTestValue();
    },
  );
}
