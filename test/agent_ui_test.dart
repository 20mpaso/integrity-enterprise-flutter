import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integrity_flutter/cloud_auth.dart';
import 'package:integrity_flutter/main.dart';
import 'package:integrity_flutter/shared_store.dart';

import 'cloud_auth_test.dart' show MemoryVault, FakeAccount;
import 'shared_store_test.dart' show FakeRemote, Server;

void main() {
  testWidgets(
    'sales agent screen displays own quantities and no finance controls',
    (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final vault = MemoryVault(),
          session = CloudSession(
            FakeAccount(role: 'sales_agent'),
            MemoryVault(),
          );
      await session.start();
      await session.login('user-a', 'password');
      final store = SharedBusinessStore(session, FakeRemote(Server()), vault);
      store.db = {
        'version': 1,
        'settings': {'name': 'Integrity Enterprise'},
        'member_id': 'member-a',
        'role': 'sales_agent',
        'products': [
          {'id': 'p1', 'name': 'Rice', 'price': 1500, 'active': true},
        ],
        'agents': [],
        'events': [],
        'available': {'p1': 4},
        'revision': 1,
        'seq': 1,
      };
      await t.pumpWidget(
        MaterialApp(
          theme: integrityTheme(),
          builder: (c, w) => MediaQuery(
            data: MediaQuery.of(
              c,
            ).copyWith(textScaler: const TextScaler.linear(1.4)),
            child: w!,
          ),
          home: AgentWorkspace(store: store),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Overview'), findsOneWidget);
      expect(find.text('Business funds'), findsNothing);
      await t.tap(find.text('Stock').last);
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('4 units'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      expect(find.text('4 units'), findsOneWidget);
      expect(find.text('Buy stock'), findsNothing);
      expect(find.text('Reports'), findsNothing);
      expect(find.textContaining('profit'), findsNothing);
      expect(find.text('Manage users'), findsNothing);
      expect(t.takeException(), isNull);
      store.dispose();
      session.dispose();
    },
  );
}
