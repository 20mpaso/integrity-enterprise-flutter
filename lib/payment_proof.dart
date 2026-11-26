import 'dart:convert';
import 'dart:typed_data';

import 'package:supabase/supabase.dart' as sb;

import 'cloud_auth.dart';

class PaymentProofs {
  static const bucket = 'integrity-payment-proofs';
  static String key(String path) {
    if (!RegExp(r'^[0-9a-f-]{36}/[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$')
        .hasMatch(path))
      throw const FormatException('Invalid payment photo reference.');
    return 'proof-${path.replaceAll('/', '-')}';
  }

  static Future<void> save(
    SecureVault vault,
    String path,
    Uint8List bytes,
  ) async {
    if (bytes.length < 4 ||
        bytes.length > 1048576 ||
        bytes[0] != 255 ||
        bytes[1] != 216)
      throw const FormatException('Take a JPEG photo smaller than 1 MB.');
    await vault.write(key(path), base64Encode(bytes));
  }

  static Future<Uint8List?> local(SecureVault vault, String path) async {
    final raw = await vault.read(key(path));
    return raw == null ? null : base64Decode(raw);
  }

  static Future<void> upload(
    sb.SupabaseClient client,
    SecureVault vault,
    String path, {
    String storageBucket = bucket,
  }) async {
    final bytes = await local(vault, path);
    final storage = client.storage.from(storageBucket);
    if (bytes == null) {
      await storage.download(path).timeout(const Duration(seconds: 30));
      return;
    }
    try {
      await storage
          .uploadBinary(
            path,
            bytes,
            fileOptions: const sb.FileOptions(
              contentType: 'image/jpeg',
              upsert: false,
            ),
          )
          .timeout(const Duration(seconds: 45));
    } on sb.StorageException catch (e) {
      if (e.statusCode != '409' && e.error != 'Duplicate') rethrow;
      final previous = await storage
          .download(path)
          .timeout(const Duration(seconds: 30));
      if (base64Encode(previous) != base64Encode(bytes))
        throw const FormatException(
          'Payment photo differs from its saved upload.',
        );
    }
  }

  static Future<Uint8List> read(
    sb.SupabaseClient client,
    SecureVault vault,
    String path,
  ) async {
    key(path);
    if (path.split('/')[1] == client.auth.currentUser?.id) {
      final cached = await local(vault, path);
      if (cached != null) return cached;
    }
    return client.storage
        .from(bucket)
        .download(path)
        .timeout(const Duration(seconds: 30));
  }
}
