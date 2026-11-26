import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integrity_flutter/cloud_auth.dart';
import 'package:integrity_flutter/main.dart';
import 'cloud_auth_test.dart' show FakeAccount, MemoryVault;

class LocationAccount extends FakeAccount {
  bool rejectDeletion = false;
  LocationAccount({super.role});
  @override
  Future<CloudRow> call(String action, [CloudRow body = const {}]) async {
    if (action == 'delete_user' && rejectDeletion) {
      throw const AccountFailure('This user has recorded activity and cannot be deleted.');
    }
    return super.call(action, body);
  }
}

void main() {
  for (final role in ['owner']) {
    testWidgets('$role can add a normalized district', (t) async {
      final api = LocationAccount(role: role);
      final session = CloudSession(api, MemoryVault());
      await session.start(); await session.login('test', 'password');
      await t.pumpWidget(MaterialApp(home: LocationsPage(session: session)));
      await t.pumpAndSettle();
      expect(find.text('Lilongwe'), findsOneWidget);
      await t.tap(find.text('Add location')); await t.pumpAndSettle();
      await t.enterText(find.widgetWithText(TextFormField, 'District Name'), 'Zomba');
      await t.enterText(find.widgetWithText(TextFormField, 'Abbreviation'), 'za');
      await t.tap(find.text('Save')); await t.pumpAndSettle();
      final call = api.calls.singleWhere((c) => c['action'] == 'save_location');
      expect(call['district_name'], 'Zomba'); expect(call['abbreviation'], 'ZA');
      expect(t.takeException(), isNull); session.dispose();
    });
  }
  testWidgets('agent cannot open location management or fetch districts', (t) async {
    final api = LocationAccount(role: 'sales_agent');
    final session = CloudSession(api, MemoryVault());
    await session.start(); await session.login('test', 'password');
    await t.pumpWidget(MaterialApp(home: LocationsPage(session: session)));
    await t.pumpAndSettle();
    expect(find.text('Add location'), findsNothing);
    expect(api.calls.where((c) => c['action'] == 'list_locations'), isEmpty);
    session.dispose();
  });
  testWidgets('edit preserves user location and deletion refuses history without removing user', (t) async {
    final api = LocationAccount()..rejectDeletion = true;
    api.users = [{ 'user_id': 'agent', 'location_id': 'location-a', 'role': 'sales_agent', 'is_active': true,
      'profiles': {'full_name': 'Cephas Maxwell', 'username': 'cephas', 'phone': '0888123456'}}];
    final session = CloudSession(api, MemoryVault());
    await session.start(); await session.login('test', 'password');
    await t.pumpWidget(MaterialApp(home: UsersPage(session: session)));
    await t.pumpAndSettle();
    await t.tap(find.byType(PopupMenuButton<String>)); await t.pumpAndSettle();
    await t.tap(find.text('Edit user')); await t.pumpAndSettle();
    expect(find.text('Lilongwe (LL)'), findsOneWidget);
    await t.ensureVisible(find.text('Save')); await t.tap(find.text('Save')); await t.pumpAndSettle();
    expect(api.calls.singleWhere((c) => c['action'] == 'update_user')['location_id'], 'location-a');
    await t.tap(find.byType(PopupMenuButton<String>)); await t.pumpAndSettle();
    await t.tap(find.text('Delete user')); await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Delete user')); await t.pumpAndSettle();
    expect(find.textContaining('has recorded activity'), findsOneWidget);
    expect(find.text('Cephas Maxwell'), findsOneWidget);
    expect(t.takeException(), isNull); session.dispose();
  });
}
