import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'ledger.dart' as l;

class DeviceFiles {
  static bool get isIOS =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  static String get receiptShareHelp => isIOS
      ? 'Share opens the iPhone share sheet with this receipt image. Choose WhatsApp, select the customer and tap Send.'
      : 'Share prepares this same receipt image in WhatsApp. Check the customer number before tapping Send. WhatsApp may ask you to select the customer.';
  static String get reportShareHelp => isIOS
      ? 'Choose WhatsApp in the iPhone share sheet, select the recipient and tap Send. You can copy the entered number before sharing.'
      : 'WhatsApp will open with the report images. Check the recipient and tap Send; some versions may ask you to select the contact.';
  static const channel = MethodChannel('mw.integrity.business/device');
  static Future<Uint8List?> capturePaymentProof() =>
      channel.invokeMethod<Uint8List>('capturePaymentProof');
  static Future<Uint8List?> selectPaymentProof() =>
      channel.invokeMethod<Uint8List>('selectPaymentProof');
  static Future<String?> load() => channel.invokeMethod<String>('load');
  static Future<void> save(String raw) =>
      channel.invokeMethod<void>('save', {'content': raw});
  static Future<bool> export(String name, String mime, String content) async =>
      await channel.invokeMethod<bool>('export', {
        'name': name,
        'mime': mime,
        'content': content,
      }) ??
      false;
  static Future<String?> importBackup() =>
      channel.invokeMethod<String>('import');
  static Future<void> shareReceipt(
    String title,
    String text,
    String phone, {
    required List<Uint8List> pages,
  }) => channel.invokeMethod<void>('shareReceipt', {
    'title': title,
    'text': text,
    'phone': phone,
    'pages': pages,
  });
  static Future<void> printReceipt(String title, List<Uint8List> pages) =>
      channel.invokeMethod<void>('printReceipt', {
        'title': title,
        'pages': pages,
      });
  static Future<void> share(String text) =>
      channel.invokeMethod<void>('share', {'text': text});
  static Future<void> printDocument(String title, String text) =>
      channel.invokeMethod<void>('print', {'title': title, 'text': text});
}

class BusinessStore extends ChangeNotifier {
  l.Row db = l.initial();
  bool busy = false;
  Future<void> load() async {
    final raw = await DeviceFiles.load();
    db = raw == null || raw.isEmpty ? l.initial() : l.validate(jsonDecode(raw));
    notifyListeners();
  }

  Future<T> change<T>(T Function(l.Row) action) async {
    l.check(!busy, 'A save is already in progress.');
    busy = true;
    notifyListeners();
    try {
      final next = l.copy(db);
      final result = action(next);
      await DeviceFiles.save(jsonEncode(next));
      db = next;
      return result;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<l.Row> post(l.Row input) => change((d) => l.post(d, input));
  Future<void> restore(l.Row candidate) async {
    l.validate(candidate);
    await change((d) {
      d.clear();
      d.addAll(l.copy(candidate));
    });
  }
}
