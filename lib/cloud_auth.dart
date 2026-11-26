import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/services.dart';
import 'package:supabase/supabase.dart' as sb;

import 'cloud_probe.dart' show supabaseProjectUrl, supabasePublishableKey;

typedef CloudRow = Map<String, dynamic>;

abstract class SecureVault {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class DeviceVault implements SecureVault {
  static const channel = MethodChannel('mw.integrity.business/device');
  @override
  Future<String?> read(String key) =>
      channel.invokeMethod<String>('secureLoad', {'key': key});
  @override
  Future<void> write(String key, String value) =>
      channel.invokeMethod<void>('secureSave', {'key': key, 'content': value});
  @override
  Future<void> delete(String key) =>
      channel.invokeMethod<void>('secureDelete', {'key': key});
}

class AccountFailure implements Exception {
  final String message;
  final bool denied, unavailable;
  const AccountFailure(
    this.message, {
    this.denied = false,
    this.unavailable = false,
  });
  @override
  String toString() => message;
}

abstract class AccountApi {
  String? get sessionJson;
  String? get userId;
  Stream<void> get changes;
  Future<void> restore(String raw);
  Future<CloudRow> login(String username, String password);
  Future<CloudRow> call(String action, [CloudRow body = const {}]);
  Future<void> signOut();
  Future<void> close();
}

class SupabaseAccountApi implements AccountApi {
  final sb.SupabaseClient client;
  SupabaseAccountApi({sb.SupabaseClient? client})
    : client =
          client ??
          sb.SupabaseClient(supabaseProjectUrl, supabasePublishableKey);
  @override
  String? get sessionJson => client.auth.currentSession == null
      ? null
      : jsonEncode(client.auth.currentSession!.toJson());
  @override
  String? get userId => client.auth.currentUser?.id;
  @override
  Stream<void> get changes => client.auth.onAuthStateChange.map((_) {});
  Future<T> _network<T>(Future<T> Function() run) async {
    try {
      return await run().timeout(const Duration(seconds: 20));
    } on http.ClientException {
      throw const AccountFailure(
        'No network. Your changes remain on this device.',
        unavailable: true,
      );
    } on SocketException {
      throw const AccountFailure(
        'No network. Your saved records are available offline.',
        unavailable: true,
      );
    } on TimeoutException {
      throw const AccountFailure(
        'Connection timed out. Please try again.',
        unavailable: true,
      );
    } on sb.FunctionException catch (e) {
      final details = e.details;
      throw AccountFailure(
        details is Map
            ? '${details['error'] ?? 'Request failed.'}'
            : 'Request failed.',
        denied: e.status == 401 || e.status == 403,
        unavailable: e.status >= 500,
      );
    } on sb.AuthException catch (e) {
      final code = int.tryParse(e.statusCode ?? '');
      throw AccountFailure(
        'Please sign in again.',
        denied: code == 400 || code == 401 || code == 403,
        unavailable: code == null || code >= 500,
      );
    }
  }

  @override
  Future<void> restore(String raw) => _network(() async {
    await client.auth.recoverSession(raw);
  });
  @override
  Future<CloudRow> call(String action, [CloudRow body = const {}]) =>
      _network(() async {
        final r = await client.functions.invoke(
          action == 'reset_data' ? 'integrity-reset' : 'integrity-account',
          body: {...body, 'action': action},
        );
        final result = Map<String, dynamic>.from(r.data as Map);
        if (action == 'change_password') {
          await client.auth.setSession(result['refresh_token'] as String);
        }
        return result;
      });
  @override
  Future<CloudRow> login(String username, String password) async {
    final r = await call('login', {
      'username': username.trim().toLowerCase(),
      'password': password,
    });
    await _network(() async {
      await client.auth.setSession(r['refresh_token'] as String);
    });
    return Map<String, dynamic>.from(r['context'] as Map);
  }

  @override
  Future<void> signOut() async {
    await client.auth.signOut(scope: sb.SignOutScope.local);
  }

  @override
  Future<void> close() => client.dispose();
}

class CloudSession extends ChangeNotifier {
  final AccountApi api;
  final SecureVault vault;
  final DateTime Function() now;
  CloudRow? info;
  String? businessId, error;
  bool loading = true, busy = false, offline = false;
  DateTime? verifiedAt;
  StreamSubscription<void>? _subscription;
  Future<void> _saving = Future<void>.value();
  bool _closed = false, _signedOut = false, _started = false;
  CloudSession(this.api, this.vault, {DateTime Function()? now})
    : now = now ?? DateTime.now;
  CloudRow? get profile => info?['profile'] as CloudRow?;
  List<CloudRow> get memberships =>
      ((info?['memberships'] ?? []) as List).cast<CloudRow>();
  CloudRow? get membership =>
      memberships.where((m) => m['business_id'] == businessId).firstOrNull;
  String? get userId => profile?['id'] as String?;
  String? get role => membership?['role'] as String?;
  bool get mustChange => profile?['must_change_password'] == true;
  bool get offlineLeaseValid =>
      verifiedAt != null &&
      !now().isBefore(verifiedAt!) &&
      now().difference(verifiedAt!) < const Duration(days: 7);
  bool get ready =>
      info != null &&
      membership != null &&
      !mustChange &&
      (!offline || offlineLeaseValid);
  void _notify() {
    if (!_closed) notifyListeners();
  }

  void _accept(CloudRow value) {
    if (value['profile'] is! Map ||
        value['memberships'] is! List ||
        value['profile']['id'] != api.userId)
      throw const FormatException('Account details could not be verified.');
    info = value;
    if (!memberships.any((m) => m['business_id'] == businessId))
      businessId = memberships.length == 1
          ? memberships.first['business_id'] as String
          : null;
  }

  Future<void> _persist() {
    // Serialize token rotation writes so an older refresh token cannot overwrite a newer one.
    final session = api.sessionJson;
    final raw = info != null && session != null
        ? jsonEncode({
            'session': session,
            'info': info,
            'business_id': businessId,
            'verified_at': verifiedAt?.toUtc().toIso8601String(),
          })
        : null;
    _saving = _saving.catchError((Object _) {}).then((_) async {
      if (raw != null && !_signedOut) await vault.write('session', raw);
    });
    return _saving;
  }

  Future<void> start() async {
    if (_started) return;
    _started = true;
    CloudRow? saved;
    try {
      final raw = await vault.read('session');
      if (raw != null) {
        saved = jsonDecode(raw) as CloudRow;
        businessId = saved['business_id'] as String?;
        verifiedAt = DateTime.tryParse(saved['verified_at'] ?? '');
        await api.restore(saved['session'] as String);
        _accept(await api.call('session'));
        verifiedAt = now();
        await _persist();
      }
    } on AccountFailure catch (e) {
      if (e.unavailable &&
          saved != null &&
          verifiedAt != null &&
          offlineLeaseValid) {
        final previous = Map<String, dynamic>.from(saved['info'] as Map);
        final auth = jsonDecode(saved['session'] as String) as Map;
        if (previous['profile']['id'] == auth['user']['id'] &&
            previous['profile']['must_change_password'] != true) {
          info = previous;
          offline = true;
          error = 'Offline · using records previously saved on this device.';
        }
      } else {
        error = e.message;
        if (e.denied) await vault.delete('session');
      }
    } catch (_) {
      error = 'Saved sign-in could not be opened. Please sign in again.';
    }
    _subscription = api.changes.listen(
      (_) {
        if (info != null &&
            api.sessionJson == null &&
            !offline &&
            !_signedOut &&
            !busy) {
          unawaited(logout());
          return;
        }
        if (info != null && !_signedOut)
          unawaited(
            _persist().catchError((Object _) {
              error = 'Sign-in could not be saved on this device.';
              _notify();
            }),
          );
      },
      onError: (Object _) {
        offline = true;
        _notify();
      },
    );
    loading = false;
    _notify();
  }

  Future<void> login(String username, String password) async {
    if (busy) return;
    busy = true;
    error = null;
    _signedOut = false;
    _notify();
    try {
      _accept(await api.login(username, password));
      verifiedAt = now();
      offline = false;
      await _persist();
    } catch (e) {
      info = null;
      error = e is AccountFailure
          ? e.message
          : 'Sign-in could not be completed. Please try again.';
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> selectBusiness(String id) async {
    if (!memberships.any((m) => m['business_id'] == id))
      throw const AccountFailure('Business access denied.', denied: true);
    businessId = id;
    await _persist();
    _notify();
  }

  Future<bool> refresh() async {
    if (info == null || busy) return false;
    try {
      if (api.userId == null) {
        final raw = await vault.read('session');
        if (raw == null) return false;
        await api.restore((jsonDecode(raw) as Map)['session']);
      }
      _accept(await api.call('session'));
      verifiedAt = now();
      offline = false;
      error = null;
      await _persist();
      _notify();
      return true;
    } on AccountFailure catch (e) {
      if (e.denied) {
        info = null;
        businessId = null;
        _signedOut = true;
        await _saving.catchError((Object _) {});
        await vault.delete('session');
      }
      offline = e.unavailable;
      error = e.message;
      _notify();
      return false;
    } catch (_) {
      offline = true;
      error = 'Connection unavailable. Pending changes remain on this device.';
      _notify();
      return false;
    }
  }

  Future<void> changePassword(String password) async {
    if (busy) return;
    if (password.runes.length < 8) {
      throw const AccountFailure('Use at least 8 characters.');
    }
    busy = true;
    error = null;
    _notify();
    try {
      final result = await api.call('change_password', {'password': password});
      _accept(Map<String, dynamic>.from(result['context'] as Map));
      if (mustChange)
        throw const AccountFailure('Password change was not completed.');
      verifiedAt = now();
      offline = false;
      await _persist();
    } on AccountFailure catch (e) {
      if (e.denied) await logout();
      error = e.message;
      rethrow;
    } catch (_) {
      // Never open the workspace if the replacement session cannot be saved.
      await logout();
      error = 'Password may have been saved. Sign in with your new password.';
      throw AccountFailure(error!);
    } finally {
      busy = false;
      _notify();
    }
  }

  Future<void> logout() async {
    _signedOut = true;
    info = null;
    businessId = null;
    offline = false;
    _notify();
    await _saving.catchError((Object _) {});
    await vault.delete('session');
    try {
      await api.signOut().timeout(const Duration(seconds: 8));
    } catch (_) {
      /* Local sign-in is already removed; pending records stay scoped. */
    }
  }

  @override
  void dispose() {
    _closed = true;
    _subscription?.cancel();
    unawaited(api.close());
    super.dispose();
  }
}
