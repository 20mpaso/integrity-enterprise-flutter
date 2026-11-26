import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integrity_flutter/cloud_auth.dart';
import 'package:integrity_flutter/main.dart';

class MemoryVault implements SecureVault {
  final values = <String, String>{};
  bool fail = false;
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async {
    if (fail) throw StateError('Disk full');
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    values.remove(key);
  }
}

class FakeAccount implements AccountApi {
  final String user, role;
  bool unavailable = false, denied = false, change = false;
  String? uid;
  int passwordChanges = 0;
  bool failChange = false;
  final calls = <Map<String, dynamic>>[];
  List<CloudRow> users = [];
  final stream = StreamController<void>.broadcast();
  FakeAccount({this.user = 'user-a', this.role = 'owner'});
  CloudRow get info => {
    'profile': {'id': user, 'username': user, 'must_change_password': change},
    'memberships': [
      {
        'id': 'member-a',
        'business_id': 'business-a',
        'role': role,
        'business_name': 'Integrity Enterprise',
      },
    ],
  };
  @override
  String? get userId => uid;
  @override
  String? get sessionJson => uid == null
      ? null
      : jsonEncode({
          'user': {'id': uid},
          'refresh_token': 'token-for-$uid',
        });
  @override
  Stream<void> get changes => stream.stream;
  void check() {
    if (unavailable) throw const AccountFailure('Offline', unavailable: true);
    if (denied) throw const AccountFailure('Disabled', denied: true);
  }

  @override
  Future<void> restore(String raw) async {
    check();
    uid = jsonDecode(raw)['user']['id'];
  }

  @override
  Future<CloudRow> login(String u, String password) async {
    check();
    uid = user;
    return info;
  }

  @override
  Future<CloudRow> call(String action, [CloudRow body = const {}]) async {
    check();
    calls.add({'action': action, ...body});
    if (action == 'change_password') {
      if (failChange)
        throw const AccountFailure('Session expired', denied: true);
      passwordChanges++;
      change = false;
      return {'context': info};
    }
    if (action == 'list_locations') return {'locations': [{'id': 'location-a', 'district_name': 'Lilongwe', 'abbreviation': 'LL'}]};
    if (action == 'list_users') return {'users': users, 'has_more': false};
    if (action == 'create_user' || action == 'reset_password')
      return {'success': true};
    return info;
  }

  @override
  Future<void> signOut() async {
    uid = null;
    stream.add(null);
  }

  @override
  Future<void> close() => stream.close();
}

void main() {
  test(
    'password is never persisted; disk failure prevents ready login',
    () async {
      final vault = MemoryVault(), api = FakeAccount();
      final s = CloudSession(api, vault);
      await s.start();
      await s.login('user-a', 'secret-not-saved');
      expect(s.ready, true);
      expect(vault.values['session'], isNot(contains('secret-not-saved')));
      await s.logout();
      vault.fail = true;
      await s.login('user-a', 'secret-not-saved');
      expect(s.ready, false);
      s.dispose();
    },
  );
  test(
    'recent offline account restores but lease expires while app remains open',
    () async {
      var now = DateTime.utc(2026, 10, 31);
      final vault = MemoryVault();
      final s = CloudSession(FakeAccount(), vault, now: () => now);
      await s.start();
      await s.login('user-a', 'password');
      s.dispose();
      now = now.add(const Duration(hours: 1));
      final offline = CloudSession(
        FakeAccount()..unavailable = true,
        vault,
        now: () => now,
      );
      await offline.start();
      expect(offline.ready, true);
      now = now.add(const Duration(days: 8));
      expect(offline.ready, false);
      offline.dispose();
    },
  );
  test(
    'server revocation clears session and preserves unsynced document',
    () async {
      final vault = MemoryVault()..values['pending'] = 'durable';
      final api = FakeAccount();
      final s = CloudSession(api, vault);
      await s.start();
      await s.login('user-a', 'password');
      api.denied = true;
      await s.refresh();
      expect(s.ready, false);
      expect(vault.values['session'], isNull);
      expect(vault.values['pending'], 'durable');
      s.dispose();
    },
  );
  test(
    'mismatched cached identity and forced password changes cannot open offline',
    () async {
      final vault = MemoryVault();
      final s = CloudSession(FakeAccount()..change = true, vault);
      await s.start();
      await s.login('user-a', 'password');
      expect(s.mustChange, true);
      expect(s.ready, false);
      s.dispose();
      final offline = CloudSession(FakeAccount()..unavailable = true, vault);
      await offline.start();
      expect(offline.ready, false);
      offline.dispose();
      final doc = jsonDecode(vault.values['session']!) as Map;
      doc['info']['profile']['must_change_password'] = false;
      doc['info']['profile']['id'] = 'other';
      vault.values['session'] = jsonEncode(doc);
      final bad = CloudSession(FakeAccount()..unavailable = true, vault);
      await bad.start();
      expect(bad.ready, false);
      bad.dispose();
    },
  );
  test('SDK sign-out closes privileged controller state', () async {
    final api = FakeAccount(), vault = MemoryVault();
    final s = CloudSession(api, vault);
    await s.start();
    await s.login('user-a', 'password');
    await api.signOut();
    await Future<void>.delayed(Duration.zero);
    expect(s.info, isNull);
    expect(vault.values['session'], isNull);
    s.dispose();
  });
  test(
    'eight-character personal password opens and persists the new session',
    () async {
      final vault = MemoryVault(), api = FakeAccount()..change = true;
      final s = CloudSession(api, vault);
      await s.start();
      await s.login('user-a', 'temporary');
      await expectLater(
        s.changePassword('1234567'),
        throwsA(isA<AccountFailure>()),
      );
      expect(api.passwordChanges, 0);
      await s.changePassword('12345678');
      expect(s.ready, true);
      expect(s.mustChange, false);
      expect(vault.values['session'], isNot(contains('12345678')));
      expect(
        jsonDecode(
          vault.values['session']!,
        )['info']['profile']['must_change_password'],
        false,
      );
      s.dispose();
      final restored = CloudSession(FakeAccount(), vault);
      await restored.start();
      expect(restored.ready, true);
      restored.dispose();
    },
  );
  test(
    'expired password-change session returns to login instead of looping',
    () async {
      final api = FakeAccount()..change = true;
      final s = CloudSession(api, MemoryVault());
      await s.start();
      await s.login('user-a', 'temporary');
      api.failChange = true;
      await expectLater(
        s.changePassword('abcdefgh'),
        throwsA(isA<AccountFailure>()),
      );
      expect(s.info, isNull);
      expect(s.error, 'Session expired');
      expect(s.busy, false);
      s.dispose();
    },
  );
  test(
    'failed secure save after password change keeps workspace closed',
    () async {
      final vault = MemoryVault(), api = FakeAccount()..change = true;
      final s = CloudSession(api, vault);
      await s.start();
      await s.login('user-a', 'temporary');
      vault.fail = true;
      await expectLater(
        s.changePassword('abcdefgh'),
        throwsA(isA<AccountFailure>()),
      );
      expect(s.ready, false);
      expect(vault.values['session'], isNull);
      s.dispose();
    },
  );
  testWidgets(
    'first-login password confirmation enters business without another login',
    (t) async {
      final api = FakeAccount()..change = true;
      final s = CloudSession(api, MemoryVault());
      await s.start();
      await s.login('user-a', 'temporary');
      await t.pumpWidget(
        MaterialApp(
          home: AccountGate(
            session: s,
            workspace: (_) => const Text('Business'),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).at(0), 'abcdefgh');
      await t.enterText(find.byType(TextField).at(1), 'mismatch');
      await t.tap(find.text('Login'));
      await t.pumpAndSettle();
      expect(api.passwordChanges, 0);
      await t.enterText(find.byType(TextField).at(1), 'abcdefgh');
      await t.tap(find.text('Login'));
      await t.pumpAndSettle();
      expect(find.text('Business'), findsOneWidget);
      expect(find.text('New Password'), findsNothing);
      expect(t.takeException(), isNull);
      s.dispose();
    },
  );
  testWidgets(
    'create user accepts blank email and preserves a chosen password including spaces',
    (t) async {
      await t.binding.setSurfaceSize(const Size(600, 1200));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final api = FakeAccount();
      // Use the same API as the session so role checks and form submissions agree.
      final owner = CloudSession(api, MemoryVault());
      await owner.start();
      await owner.login('owner', 'password');
      await t.pumpWidget(MaterialApp(home: UsersPage(session: owner)));
      await t.pumpAndSettle();
      await t.tap(find.text('Create user'));
      await t.pumpAndSettle();
      final inputs = find.byType(TextFormField);
      await t.enterText(inputs.at(0), 'Test User');
      await t.enterText(inputs.at(1), 'testuser');

      await t.tap(find.widgetWithText(DropdownButtonFormField<String>, 'Location'));
      await t.pumpAndSettle();
      await t.tap(find.text('Lilongwe (LL)').last);
      await t.pumpAndSettle();

      await t.enterText(
        find.widgetWithText(
          TextFormField,
          'Temporary password · minimum 8 characters',
        ),
        ' abcdef ',
      );
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      final call = api.calls.singleWhere((c) => c['action'] == 'create_user');
      expect(call['location_id'], 'location-a');
      expect(call['email'], '');
      expect(call['password'], ' abcdef ');
      expect(t.takeException(), isNull);
      owner.dispose();
    },
  );
  testWidgets('owner reset requires matching chosen temporary passwords', (
    t,
  ) async {
    final api = FakeAccount()
      ..users = [
        {
          'user_id': 'agent',
          'role': 'sales_agent',
          'is_active': true,
          'profiles': {'username': 'agent', 'full_name': 'Agent'},
        },
      ];
    final s = CloudSession(api, MemoryVault());
    await s.start();
    await s.login('owner', 'password');
    await t.pumpWidget(MaterialApp(home: UsersPage(session: s)));
    await t.pumpAndSettle();
    await t.tap(find.byType(PopupMenuButton<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('Reset password'));
    await t.pumpAndSettle();
    final inputs = find.byType(TextFormField);
    await t.enterText(inputs.at(0), '12345678');
    await t.enterText(inputs.at(1), '87654321');
    await t.tap(find.widgetWithText(FilledButton, 'Reset password'));
    await t.pumpAndSettle();
    expect(api.calls.where((c) => c['action'] == 'reset_password'), isEmpty);
    await t.enterText(inputs.at(1), '12345678');
    await t.tap(find.widgetWithText(FilledButton, 'Reset password'));
    await t.pumpAndSettle();
    expect(
      api.calls.singleWhere((c) => c['action'] == 'reset_password')['password'],
      '12345678',
    );
    expect(t.takeException(), isNull);
    s.dispose();
  });
  testWidgets('username screen fits a narrow phone and large text', (t) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final s = CloudSession(FakeAccount(), MemoryVault());
    await t.pumpWidget(
      MaterialApp(
        theme: integrityTheme(),
        builder: (c, w) => MediaQuery(
          data: MediaQuery.of(
            c,
          ).copyWith(textScaler: const TextScaler.linear(1.5)),
          child: w!,
        ),
        home: AccountGate(session: s, workspace: (_) => const Text('Business')),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Username'), findsOneWidget);
    expect(find.text('Email'), findsNothing);
    expect(t.takeException(), isNull);
    s.dispose();
  });
}
