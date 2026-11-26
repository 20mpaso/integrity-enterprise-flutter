import 'receipt_test_helpers.dart';
import 'package:integrity_flutter/receipt_design.dart';
// Sample records used only for UI verification; never installed in the app.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integrity_flutter/main.dart';
import 'package:integrity_flutter/storage.dart';
import 'package:integrity_flutter/ledger.dart' as l;

BusinessStore sampleBusiness() {
  final s = BusinessStore();
  s.db['settings']['address'] = 'Lilongwe, Malawi';
  s.db['products'] = [
    {
      'id': 'p1',
      'name': 'Ultra 3 Smartwatch',
      'sku': 'ULTRA-03',
      'price': 5500000,
      'low': 3,
    },
    {
      'id': 'p2',
      'name': 'W26 Smartwatch',
      'sku': 'W26-01',
      'price': 3800000,
      'low': 3,
    },
  ];
  s.db['agents'] = [
    {'id': 'a1', 'name': 'Grace Banda', 'phone': 'Sales agent · Lilongwe'},
  ];
  final today = DateTime.parse(l.day());
  final first = today
      .subtract(const Duration(days: 6))
      .toIso8601String()
      .substring(0, 10);
  l.post(s.db, {
    'type': 'capital',
    'account': 'cash',
    'amount': 300000000,
  }, onDate: first);
  l.post(s.db, {
    'type': 'purchase',
    'product': 'p1',
    'qty': 40,
    'unitCost': 3200000,
    'account': 'cash',
  }, onDate: first);
  l.post(s.db, {
    'type': 'purchase',
    'product': 'p2',
    'qty': 15,
    'unitCost': 2200000,
    'account': 'cash',
  }, onDate: first);
  l.post(s.db, {
    'type': 'stockmove',
    'product': 'p1',
    'qty': 8,
    'from': 'store',
    'to': 'a1',
  }, onDate: first);
  for (var i = 0; i < 7; i++) {
    l.post(
      s.db,
      {
        'type': 'sale',
        'location': 'store',
        'account': 'cash',
        'customer': 'Mary Phiri',
        'lines': [
          {
            'product': 'p1',
            'qty': [1, 2, 1, 3, 2, 1, 3][i],
            'price': 5500000,
            'discount': 0,
          },
        ],
      },
      onDate: today
          .subtract(Duration(days: 6 - i))
          .toIso8601String()
          .substring(0, 10),
    );
  }
  l.post(s.db, {
    'type': 'sale',
    'location': 'a1',
    'account': 'agent:a1',
    'lines': [
      {'product': 'p1', 'qty': 2, 'price': 5500000, 'discount': 0},
    ],
  });
  return s;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader('Manrope')..addFont(
          Future.value(
            ByteData.sublistView(
              File('assets/fonts/Manrope.ttf').readAsBytesSync(),
            ),
          ),
        ))
        .load();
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
  });
  Future<void> tap(WidgetTester t, Finder f) async {
    if (f.evaluate().isEmpty)
      await t.scrollUntilVisible(
        f,
        200,
        scrollable: find.byType(Scrollable).first,
      );
    await t.ensureVisible(f.first);
    await t.pumpAndSettle();
    await t.tap(f.first);
    await t.pumpAndSettle();
    if (find.byType(ReceiptArtwork).evaluate().isNotEmpty)
      await waitForReceipt(t);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }

  testWidgets('Designed screens render at phone widths and larger text', (
    t,
  ) async {
    for (final variant in [(320.0, 1.0), (390.0, 1.0), (390.0, 1.3)]) {
      t.view.physicalSize = Size(variant.$1, 844);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = variant.$2;
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: IntegrityApp(store: sampleBusiness()),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      Future<void> capture(String name) async {
        expect(t.takeException(), isNull);
        if (variant.$1 != 390 || variant.$2 != 1) return;
        await t.runAsync(() async {
          final b =
              key.currentContext!.findRenderObject() as RenderRepaintBoundary;
          final image = await b.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          Directory('test-output/ui').createSync(recursive: true);
          File(
            'test-output/ui/$name.png',
          ).writeAsBytesSync(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      await capture('01-overview');
      await tap(t, find.text('Stock').last);
      await capture('02-stock');
      await tap(t, find.text('Agents').last);
      await capture('03-agents');
      await tap(t, find.text('Sell').last);
      await capture('04-sale');
      await tap(t, find.text('Add product'));
      await capture('05-product-form');
      await tap(t, find.byTooltip('Back'));
      await tap(t, find.byTooltip('Activity & receipts'));
      await tap(t, find.text('Sale').first);
      await capture('06-receipt');
      await tap(t, find.byTooltip('Back'));
      await tap(t, find.byTooltip('Back'));
      await tap(t, find.text('More'));
      await capture('07-business-tools');
      await tap(t, find.text('Reports'));
      await capture('08-reports');
      await tap(t, find.byTooltip('Back'));
      await tap(t, find.text('Home'));
      await t.drag(find.byType(ListView).first, const Offset(0, -380));
      await t.pumpAndSettle();
      await capture('09-sales-chart');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    }
    t.view.resetPhysicalSize();
    t.view.resetDevicePixelRatio();
    t.platformDispatcher.clearTextScaleFactorTestValue();
  });
}
