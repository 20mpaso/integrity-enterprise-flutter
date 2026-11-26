import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integrity_flutter/cloud_auth.dart';
import 'package:integrity_flutter/storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];
  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DeviceFiles.channel, (call) async {
          calls.add(call);
          switch (call.method) {
            case 'secureLoad':
              return 'saved offline records';
            case 'capturePaymentProof':
              return Uint8List.fromList([255, 216, 255]);
            case 'selectPaymentProof':
              return null;
            case 'export':
              return false;
            default:
              return null;
          }
        });
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DeviceFiles.channel, null);
  });
  test(
    'iOS uses the same secure session and scoped offline storage protocol',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final vault = DeviceVault();
      expect(
        await vault.read('shared-business-user-agent'),
        'saved offline records',
      );
      await vault.write('proof-offline-sale', 'encoded-image');
      await vault.delete('session');
      expect(calls.map((c) => c.method), [
        'secureLoad',
        'secureSave',
        'secureDelete',
      ]);
      expect(calls[1].arguments, {
        'key': 'proof-offline-sale',
        'content': 'encoded-image',
      });
      expect(calls[2].arguments, {'key': 'session'});
    },
  );
  test(
    'camera returns bytes and a cancelled gallery/export stays cancelled',
    () async {
      expect(await DeviceFiles.capturePaymentProof(), [255, 216, 255]);
      expect(await DeviceFiles.selectPaymentProof(), isNull);
      expect(
        await DeviceFiles.export('backup.json', 'application/json', '{}'),
        isFalse,
      );
    },
  );
  test(
    'receipt and report images reach the native channel unchanged',
    () async {
      final pages = [
        Uint8List.fromList([1, 2, 3]),
        Uint8List.fromList([4, 5]),
      ];
      await DeviceFiles.shareReceipt(
        'Weekly report',
        'Summary',
        '+265997501136',
        pages: pages,
      );
      await DeviceFiles.printReceipt('Weekly report', pages);
      expect(calls[0].arguments['pages'], pages);
      expect(calls[0].arguments['phone'], '+265997501136');
      expect(calls[1].arguments['pages'], pages);
    },
  );
  test(
    'iPhone sharing instructions require choosing WhatsApp and recipient',
    () {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      expect(DeviceFiles.receiptShareHelp, contains('iPhone share sheet'));
      expect(DeviceFiles.reportShareHelp, contains('select the recipient'));
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(DeviceFiles.receiptShareHelp, contains('WhatsApp may ask'));
    },
  );
}
