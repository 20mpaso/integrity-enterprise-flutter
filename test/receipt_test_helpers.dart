import 'package:flutter_test/flutter_test.dart';

Future<void> waitForReceipt(WidgetTester t) async {
  for (var i = 0; i < 200; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await t.pump();
    if (find.text('Preparing receipt…').evaluate().isEmpty) break;
  }
  expect(find.text('Preparing receipt…'), findsNothing);
  expect(
    find.text('Receipt could not be rendered. Reopen it to retry.'),
    findsNothing,
  );
  await t.pumpAndSettle();
}
