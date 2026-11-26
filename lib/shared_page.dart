part of 'main.dart';

class SharedHome extends StatefulWidget {
  final CloudSession session;
  const SharedHome({super.key, required this.session});
  @override
  State<SharedHome> createState() => _SharedHomeState();
}

class _SharedHomeState extends State<SharedHome> with WidgetsBindingObserver {
  late final SharedBusinessStore store;
  String? error;
  bool loaded = false;
  bool notificationReady = false, notificationStarting = false;
  DateTime? notificationsRegisteredAt;
  int? notificationEpoch;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final s = widget.session;
    store = SharedBusinessStore(
      s,
      SupabaseSharedApi((s.api as SupabaseAccountApi).client),
      s.vault,
    );
    store.addListener(refresh);
    open();
  }

  void refresh() {
    if (mounted) setState(() {});
    updateNotifications();
  }

  Future<void> updateNotifications() async {
    if (!loaded || !store.active || !store.online || notificationStarting)
      return;
    notificationStarting = true;
    try {
      if (!notificationReady ||
          notificationEpoch != (store.db['reset_epoch'] ?? 0) ||
          DateTime.now().difference(notificationsRegisteredAt!).inHours >= 24) {
        final api = widget.session.api as SupabaseAccountApi;
        final token = await api.client.rpc(
          'integrity_notification_register',
          params: {'p_business': store.business},
        );
        if (!mounted || !store.active) return;
        await DeviceFiles.channel.invokeMethod<void>('configureNotifications', {
          'token': token,
          'scope': '${store.business}:${store.user}',
        });
        notificationReady = true;
        notificationsRegisteredAt = DateTime.now();
        notificationEpoch = store.db['reset_epoch'] ?? 0;
      }
      final items = <Json>[];
      for (final d in l.rows(store.db['deliveries'] ?? [])) {
        if (d['status'] == 'pending' &&
            (d['to'] == store.db['member_id'] ||
                (d['to'] == 'store' &&
                    ['owner', 'accountant'].contains(store.role)))) {
          items.add({
            'id': d['id'],
            'title': d['kind'] == 'damage'
                ? 'Damage / lost stock awaiting acceptance'
                : 'Stock delivery awaiting acceptance',
            'body': 'Open Integrity Enterprise to review this delivery.',
          });
        }
      }
      if (['owner', 'accountant'].contains(store.role)) {
        for (final c in l.rows(store.db['cash_submissions'] ?? [])) {
          if (c['status'] == 'pending')
            items.add({
              'id': c['id'],
              'title': 'Cash submission awaiting receipt',
              'body': 'Open Integrity Enterprise to review this submission.',
            });
        }
      }
      await DeviceFiles.channel.invokeMethod<void>('showNotifications', {
        'items': jsonEncode(items),
      });
    } catch (_) {
      // Notification failure must not prevent sales or sync.
    } finally {
      notificationStarting = false;
    }
  }

  Future<void> open() async {
    try {
      await store.load();
      if (mounted)
        setState(() {
          loaded = true;
          error = null;
        });
      await updateNotifications();
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) store.sync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    store.removeListener(refresh);
    store.dispose();
    super.dispose();
  }

  Future<void> accountMenu(String value) async {
    if (value == 'legacy' && widget.session.role == 'owner') {
      try {
        final raw = await DeviceFiles.load();
        if (raw == null || raw.isEmpty)
          throw const FormatException('No earlier device records were found.');
        await DeviceFiles.export(
          'Integrity-Legacy-Device-Archive.json',
          'application/json',
          raw,
        );
      } catch (e) {
        if (mounted)
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(errorText(e))));
      }
      return;
    }
    if (value == 'users') {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => UsersPage(session: widget.session),
        ),
      );
      await store.sync();
    }
    if (value == 'password' && mounted)
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => PasswordPage(session: widget.session),
        ),
      );
    if (value == 'sync' && mounted)
      await Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => SyncPage(store: store)),
      );
    if (value == 'logout') {
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Sign out?'),
          content: Text(
            store.pendingCount == 0
                ? 'Your shared records will be available when you sign in again.'
                : '${store.pendingCount} pending changes will stay on this phone. Sign in with this account again to sync them.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Stay signed in'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Sign out'),
            ),
          ],
        ),
      );
      if (yes == true) await widget.session.logout();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      bottom: false,
      child: Column(
        children: [
          Material(
            color: cream,
            child: Padding(
              padding: const EdgeInsets.only(left: 14, right: 4),
              child: Row(
                children: [
                  Icon(
                    store.online
                        ? Icons.cloud_done_outlined
                        : Icons.cloud_off_outlined,
                    size: 18,
                    color: store.hasConflict ? Colors.orange.shade900 : green,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: InkWell(
                      onTap: () => accountMenu('sync'),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Text(
                          store.pendingCount > 0
                              ? '${store.pendingCount} pending · ${store.hasConflict ? 'Review changes' : 'Saved on phone'}'
                              : store.status,
                          maxLines: 2,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                  ),
                  if (store.syncing)
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  PopupMenuButton<String>(
                    tooltip: 'Account and sync',
                    onSelected: accountMenu,
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        enabled: false,
                        child: Text(
                          '${widget.session.profile?['username']} · ${roleLabel(widget.session.role)}',
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'sync',
                        child: Text('Sync & pending changes'),
                      ),
                      if (widget.session.role == 'owner')
                        const PopupMenuItem(
                          value: 'users',
                          child: Text('Manage users'),
                        ),
                      if (widget.session.role == 'owner')
                        const PopupMenuItem(
                          value: 'legacy',
                          child: Text('Export earlier device records'),
                        ),
                      const PopupMenuItem(
                        value: 'password',
                        child: Text('Change password'),
                      ),
                      const PopupMenuItem(
                        value: 'logout',
                        child: Text('Sign out'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: loaded
                ? (widget.session.role == 'sales_agent'
                      ? AgentWorkspace(store: store)
                      : Workspace(store: store))
                : Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: error == null
                          ? const CircularProgressIndicator()
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.cloud_off_outlined, size: 48),
                                const SizedBox(height: 16),
                                const Text(
                                  'Shared records could not be opened',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Text(error!, textAlign: TextAlign.center),
                                const SizedBox(height: 16),
                                FilledButton(
                                  onPressed: open,
                                  child: const Text('Try again'),
                                ),
                              ],
                            ),
                    ),
                  ),
          ),
        ],
      ),
    ),
  );
}

class SyncPage extends StatelessWidget {
  final SharedBusinessStore store;
  const SyncPage({super.key, required this.store});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store,
    builder: (context, _) => Scaffold(
      appBar: AppBar(title: const Text('Sync & pending changes')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            store.status,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          const Text(
            'Changes are saved securely on this phone before upload. Sync retries automatically while the app is open and when you return to it. A pending sale is confirmed only after the server accepts it. Reports use the date the server accepts the transaction.',
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: store.syncing
                ? null
                : () async {
                    try {
                      await store.retry();
                    } catch (e) {
                      if (context.mounted)
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(errorText(e))));
                    }
                  },
            icon: const Icon(Icons.sync),
            label: const Text('Sync now / retry'),
          ),
          if (store.pendingCount == 0)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Text('No pending changes.'),
            ),
          for (final op in store.pending)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.typeNames[op['body']['payload']['type']] ??
                          '${op['body']['kind']}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text('Reference ${op['id']}'),
                    Text(
                      op['reason'] ?? 'Saved on phone · awaiting confirmation',
                    ),
                    if (op['rejected'] == true)
                      TextButton(
                        onPressed: () async {
                          final yes = await showDialog<bool>(
                            context: context,
                            builder: (c) => AlertDialog(
                              title: const Text('Cancel rejected change?'),
                              content: const Text(
                                'The server rejected this change. Cancelling removes its effect from the phone and keeps a local audit record. Dependent changes may also need review.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(c, false),
                                  child: const Text('Keep'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(c, true),
                                  child: const Text('Cancel change'),
                                ),
                              ],
                            ),
                          );
                          if (yes == true) {
                            try {
                              await store.cancelRejected(op['id']);
                            } catch (e) {
                              if (context.mounted)
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(errorText(e))),
                                );
                            }
                          }
                        },
                        child: const Text('Cancel rejected change'),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class AgentWorkspace extends StatelessWidget {
  final SharedBusinessStore store;
  const AgentWorkspace({super.key, required this.store});
  @override
  Widget build(BuildContext context) => Workspace(store: store);
}
