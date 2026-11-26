import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integrity_flutter/main.dart';
import 'agent_v15_test.dart' show fixture, AgentRemote;

void main() {
  testWidgets('Capture agent v1.5 screens', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    for (final entry in {
      'Manrope': 'assets/fonts/Manrope.ttf',
      'Roboto':
          '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      'MaterialIcons':
          '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    }.entries) {
      await (FontLoader(entry.key)..addFont(
            Future.value(
              ByteData.sublistView(File(entry.value).readAsBytesSync()),
            ),
          ))
          .load();
    }
    final remote = AgentRemote();
    remote.data['deliveries'] = [
      {
        'id': 'delivery-a',
        'product': 'p1',
        'qty': 12,
        'from': 'store',
        'to': 'member-a',
        'kind': 'stock',
        'status': 'pending',
        'note': 'Check the goods before accepting.',
      },
    ];
    final (s, store, _) = await fixture(null, remote);
    final key = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          theme: integrityTheme(),
          home: AgentWorkspace(store: store),
        ),
      ),
    );
    await t.pumpAndSettle();
    Future<void> capture(String name) async {
      expect(t.takeException(), isNull);
      await t.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        final im = await b.toImage(pixelRatio: 2);
        final bytes = await im.toByteData(format: ui.ImageByteFormat.png);
        Directory('validation/screenshots/v1.5').createSync(recursive: true);
        File(
          'validation/screenshots/v1.5/$name.png',
        ).writeAsBytesSync(bytes!.buffer.asUint8List());
        im.dispose();
      });
    }

    await capture('01-agent-overview');
    await t.tap(find.text('Stock').last);
    await t.pumpAndSettle();
    await capture('02-agent-stock');
    await t.tap(find.text('Accept stock').last);
    await t.pumpAndSettle();
    await capture('03-stock-notifications');
    store.dispose();
    s.dispose();
  });
}
