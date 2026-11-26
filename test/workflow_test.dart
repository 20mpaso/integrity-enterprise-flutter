import 'receipt_test_helpers.dart';
import 'dart:convert';
import 'package:integrity_flutter/receipt_design.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integrity_flutter/main.dart';
import 'package:integrity_flutter/storage.dart';
import 'package:integrity_flutter/ledger.dart' as l;

BusinessStore seeded() {
  final s = BusinessStore();
  s.db['products'] = [
    {'id': 'p1', 'name': 'Ultra 3', 'sku': 'U3', 'price': 5500000, 'low': 2},
  ];
  s.db['agents'] = [
    {'id': 'a1', 'name': 'Agent One', 'phone': '0990000000'},
  ];
  l.post(s.db, {'type': 'capital', 'account': 'cash', 'amount': 100000000});
  l.post(s.db, {
    'type': 'purchase',
    'product': 'p1',
    'qty': 10,
    'unitCost': 3200000,
    'account': 'cash',
  });
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  String? saved;
  String? importData;
  bool failSave = false;
  final nativeCalls = <String>[];
  setUp(() {
    saved = null;
    importData = null;
    failSave = false;
    nativeCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DeviceFiles.channel, (call) async {
          nativeCalls.add(call.method);
          if (call.method == 'save') {
            if (failSave)
              throw PlatformException(
                code: 'disk_full',
                message: 'Storage is full.',
              );
            saved = call.arguments['content'];
          }
          if (call.method == 'load') return saved;
          if (call.method == 'import') return importData;
          if (call.method == 'export') return true;
          return null;
        });
  });
  Future<void> tap(WidgetTester t, Finder f) async {
    if (f.evaluate().isEmpty)
      await t.scrollUntilVisible(
        f,
        250,
        scrollable: find.byType(Scrollable).last,
      );
    await t.ensureVisible(f.first);
    await t.pumpAndSettle();
    await t.tap(f.first);
    await t.pumpAndSettle();
    await t.pump(const Duration(milliseconds: 400));
    if (find.byType(ReceiptArtwork).evaluate().isNotEmpty)
      await waitForReceipt(t);
    await t.pumpAndSettle();
  }

  Finder field(String label) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.labelText == label,
  );
  testWidgets(
    'Sale creates native Flutter receipt, persists, prints and shares',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final s = seeded();
      await t.pumpWidget(IntegrityApp(store: s));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await tap(t, find.text('Sell'));
      await tap(t, find.text('Add product'));
      await t.enterText(field('Quantity'), '2');
      await t.enterText(field('Total line discount (MK)'), '1000');
      await tap(t, find.text('Save'));
      await tap(t, find.text('Complete sale & receipt'));
      await t.enterText(field('Customer name (optional)'), 'Mary');
      await t.enterText(field('Customer phone (optional)'), '0888123456');
      await tap(t, find.text('Record paid sale'));
      expect(find.byType(ReceiptArtwork), findsOneWidget);
      expect(s.db['events'].last['customer'], 'Mary');
      expect(s.db['events'].last['total'], 10900000);
      expect(l.calculate(s.db).units, 8);
      expect(saved, isNotNull);
      await tap(t, find.text('Print / Save PDF'));
      expect(nativeCalls, contains('printReceipt'));
      await tap(t, find.text('Share'));
      expect(nativeCalls, contains('shareReceipt'));
      expect(t.takeException(), isNull);
      final loaded = BusinessStore();
      await loaded.load();
      expect(loaded.db, s.db);
    },
  );
  testWidgets('Failed persistence keeps records unchanged and form open', (
    t,
  ) async {
    final s = seeded();
    await t.pumpWidget(IntegrityApp(store: s));
    await t.pumpAndSettle();
    await tap(t, find.text('More'));
    await tap(t, find.text('Record expense'));
    await t.enterText(field('Amount (MK)'), '1000');
    final old = jsonEncode(s.db);
    failSave = true;
    await tap(t, find.text('Save'));
    expect(find.text('Storage is full.'), findsOneWidget);
    expect(jsonEncode(s.db), old);
    expect(t.takeException(), isNull);
  });
  testWidgets('Report filters and journal search refresh on their pages', (
    t,
  ) async {
    final s = seeded();
    await t.pumpWidget(IntegrityApp(store: s));
    await t.pumpAndSettle();
    await tap(t, find.text('More'));
    await tap(t, find.text('Reports'));
    await tap(t, find.text('Monthly'));
    await tap(t, find.text('Daily').last);
    expect(find.text('${l.day()} — ${l.day()}'), findsOneWidget);
    await tap(t, find.byTooltip('Back'));
    await tap(t, find.text('Activity & receipts'));
    await t.enterText(find.byType(TextField).first, 'No such transaction');
    await t.pumpAndSettle();
    expect(find.text('Merchandise purchase'), findsNothing);
    expect(t.takeException(), isNull);
  });
  testWidgets('Catalogue setup, stock issue and agent hand-in save correctly', (
    t,
  ) async {
    final s = seeded();
    await t.pumpWidget(IntegrityApp(store: s));
    await t.pumpAndSettle();
    await tap(t, find.text('Stock').last);
    await tap(t, find.text('Product'));
    await t.enterText(field('Product name'), 'W26');
    await t.enterText(field('Selling price (MK)'), '38000');
    await tap(t, find.text('Save'));
    expect(l.rows(s.db['products']).length, 2);
    await tap(t, find.text('Agents').last);
    await tap(t, find.text('Issue / return stock'));
    await t.enterText(field('Quantity'), '3');
    await tap(t, find.text('Save'));
    expect(l.calculate(s.db).stock['p1']!['a1'], 3);
    l.post(s.db, {
      'type': 'sale',
      'location': 'a1',
      'account': 'agent:a1',
      'lines': [
        {'product': 'p1', 'qty': 1, 'price': 5500000, 'discount': 0},
      ],
    });
    s.notifyListeners();
    await t.pumpAndSettle();
    await tap(t, find.text('Receive money'));
    await t.enterText(field('Amount (MK)'), '55000');
    await tap(t, find.text('Save'));
    expect(l.calculate(s.db).balances['agent:a1'], 0);
    expect(t.takeException(), isNull);
  });
  testWidgets('Refund and v1 backup restore preserve stock and money totals', (
    t,
  ) async {
    final s = seeded();
    l.post(s.db, {
      'type': 'sale',
      'location': 'store',
      'account': 'cash',
      'lines': [
        {'product': 'p1', 'qty': 1, 'price': 5500000, 'discount': 0},
      ],
    });
    await t.pumpWidget(IntegrityApp(store: s));
    await t.pumpAndSettle();
    await tap(t, find.byTooltip('Activity & receipts'));
    await tap(t, find.text('Sale'));
    await tap(t, find.text('Return & refund'));
    await t.enterText(field('Reason for refund'), 'Returned unused');
    await tap(t, find.text('Save'));
    expect(l.calculate(s.db).units, 10);
    expect(l.calculate(s.db).revenue, 0);
    expect(
      t.widget<ReceiptArtwork>(find.byType(ReceiptArtwork)).event['refunded'],
      true,
    );
    await tap(t, find.byTooltip('Back'));
    await tap(t, find.byTooltip('Back'));
    await tap(t, find.text('More'));
    await tap(t, find.text('Back up records'));
    expect(nativeCalls, contains('export'));
    final fixture =
        (jsonDecode(File('test/legacy_fixtures.json').readAsStringSync())
                as List)
            .last['db'];
    importData = jsonEncode(fixture);
    await tap(t, find.text('Restore backup'));
    await tap(t, find.text('Choose file'));
    await tap(t, find.text('Replace records'));
    expect(s.db, fixture);
    expect(jsonDecode(saved!), fixture);
    expect(t.takeException(), isNull);
  });
  testWidgets('Phone layouts render without overflow and capture overview', (
    t,
  ) async {
    final manrope = FontLoader('Manrope')
      ..addFont(
        Future.value(
          ByteData.sublistView(
            File('assets/fonts/Manrope.ttf').readAsBytesSync(),
          ),
        ),
      );
    await manrope.load();
    final fonts = Platform.environment['FLUTTER_ROOT'];
    if (fonts != null) {
      final f = FontLoader('Roboto')
        ..addFont(
          Future.value(
            ByteData.sublistView(
              File(
                '$fonts/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
              ).readAsBytesSync(),
            ),
          ),
        );
      await f.load();
      final icons = FontLoader('MaterialIcons')
        ..addFont(
          Future.value(
            ByteData.sublistView(
              File(
                '$fonts/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
              ).readAsBytesSync(),
            ),
          ),
        );
      await icons.load();
    }
    for (final width in [320.0, 390.0]) {
      t.view.physicalSize = Size(width, 844);
      t.view.devicePixelRatio = 1;
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: IntegrityApp(store: seeded()),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      if (width == 390) {
        await t.runAsync(() async {
          final b =
              key.currentContext!.findRenderObject() as RenderRepaintBoundary;
          final image = await b.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          Directory('test-output').createSync();
          File(
            'test-output/overview.png',
          ).writeAsBytesSync(data!.buffer.asUint8List());
        });
      }
      for (final tab in ['Stock', 'Sell', 'Agents', 'More']) {
        await tap(t, find.text(tab).last);
        expect(t.takeException(), isNull);
      }
    }
    t.view.resetPhysicalSize();
    t.view.resetDevicePixelRatio();
  });
}
