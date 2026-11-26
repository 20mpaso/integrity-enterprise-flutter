import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ledger.dart' as l;
import 'storage.dart';
import 'receipt_design.dart';
import 'cloud_probe.dart';
import 'cloud_auth.dart';
import 'shared_store.dart';
import 'payment_proof.dart';
import 'agent_report.dart';
import 'report_design.dart';
part 'agent_reports_page.dart';
part 'entry.dart';
part 'design.dart';
part 'connection_page.dart';
part 'account_page.dart';
part 'locations_page.dart';
part 'shared_page.dart';
part 'delivery_page.dart';
part 'cash_page.dart';
part 'manager_reports.dart';
part 'report_artwork.dart';
part 'reset_page.dart';

typedef Json = Map<String, dynamic>;
const green = Color(0xFF103D30),
    ink = Color(0xFF172C25),
    cream = Color(0xFFF4F6F0);
String fmt(int n) {
  final s = (n.abs() / 100).toStringAsFixed(2).split('.');
  final whole = s[0].replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]},',
  );
  return '${n < 0 ? '-' : ''}MK $whole${s[1] == '00' ? '' : '.${s[1]}'}';
}

String errorText(Object e) => e is FormatException
    ? e.message.toString()
    : e is PlatformException
    ? (e.message ?? 'Device operation failed.')
    : e.toString();
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const IntegrityApp());
}

class IntegrityApp extends StatefulWidget {
  final BusinessStore? store;
  const IntegrityApp({super.key, this.store});
  @override
  State<IntegrityApp> createState() => _IntegrityAppState();
}

class _IntegrityAppState extends State<IntegrityApp> {
  CloudSession? session;
  @override
  void initState() {
    super.initState();
    if (widget.store == null) {
      session = CloudSession(SupabaseAccountApi(), DeviceVault());
      session!.addListener(changed);
    }
  }

  void changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    session?.removeListener(changed);
    session?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = session;
    // Replacing the Navigator on identity/role changes closes any privileged
    // screens that were pushed before sign-out, revocation or a role change.
    final scope = s == null
        ? 'local-tests'
        : '${s.userId}:${s.businessId}:${s.role}:${s.mustChange}:${s.ready}';
    return MaterialApp(
      key: ValueKey(scope),
      title: 'Integrity Enterprise',
      debugShowCheckedModeBanner: false,
      theme: integrityTheme(),
      home: s == null
          ? Workspace(store: widget.store)
          : AccountGate(
              session: s,
              workspace: (session) =>
                  SharedHome(key: ValueKey(scope), session: session),
            ),
    );
  }
}

class Workspace extends StatefulWidget {
  final BusinessStore? store;
  const Workspace({super.key, this.store});
  @override
  State<Workspace> createState() => _WorkspaceState();
}

class _WorkspaceState extends State<Workspace> with WidgetsBindingObserver {
  final viewRevision = ValueNotifier<int>(0);
  late final BusinessStore store;
  bool loaded = false;
  String? bootError;
  int tab = 0;
  String stockQuery = '', stockLocation = 'all', journalQuery = '';
  DateTime selectedDate = DateTime.now().toUtc().add(const Duration(hours: 2));
  String reportPeriod = 'Monthly';
  String? reportAgent;
  String agentDate = l.day();
  final cart = <Json>[];
  String sellingLocation = 'store';
  Json get db => store.db;
  bool get isAgent => db['role'] == 'sales_agent';
  SharedBusinessStore? get shared =>
      store is SharedBusinessStore ? store as SharedBusinessStore : null;
  List<Json> get products => l.rows(db['products']);
  List<Json> get agents => l.rows(db['agents']);
  List<Json> get events => l.rows(db['events']);
  void updateView(VoidCallback fn) {
    if (mounted) {
      setState(fn);
      viewRevision.value++;
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => openNotificationTap());
    store = widget.store ?? BusinessStore();
    store.addListener(refresh);
    if (isAgent) sellingLocation = db['member_id'];
    if (widget.store != null) {
      loaded = true;
    } else {
      boot();
    }
  }

  Future<void> openNotificationTap() async {
    if (shared == null) return;
    try {
      final tapped =
          await DeviceFiles.channel.invokeMethod<bool>('takeNotificationTap') ??
          false;
      if (tapped && mounted) await notifications();
    } catch (_) {
      /* Optional native entry point. */
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) openNotificationTap();
  }

  void refresh() => updateView(() {});
  Future<void> boot() async {
    try {
      await store.load();
      updateView(() {
        loaded = true;
        bootError = null;
      });
    } catch (e) {
      updateView(() => bootError = errorText(e));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    store.removeListener(refresh);
    viewRevision.dispose();
    if (widget.store == null) store.dispose();
    super.dispose();
  }

  void toast(String msg) {
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> attempt(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      toast(errorText(e));
    }
  }

  Future<bool> confirm(
    String title,
    String message, {
    String action = 'Confirm',
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;
  Widget note(String text) => Container(
    margin: const EdgeInsets.symmetric(vertical: 10),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: green.withValues(alpha: .07),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(text, style: const TextStyle(color: ink, height: 1.5)),
  );
  Widget section(String title, [String? sub]) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: sub == null ? 17 : 25,
            fontWeight: FontWeight.w800,
            letterSpacing: -.5,
            color: ink,
          ),
        ),
        if (sub != null) ...[
          const SizedBox(height: 5),
          Text(sub, style: const TextStyle(color: muted, fontSize: 12)),
        ],
      ],
    ),
  );
  Widget action(String text, IconData icon, VoidCallback onTap) =>
      OutlinedButton.icon(
        onPressed: store.busy ? null : onTap,
        icon: Icon(icon, size: 19),
        label: Text(text),
      );
  Widget actions(List<Widget> children) =>
      Wrap(spacing: 8, runSpacing: 6, children: children);
  Widget pair(String label, String value, {bool strong = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 9),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
              color: ink,
            ),
          ),
        ),
      ],
    ),
  );
  Widget panel(List<Widget> children) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
  Widget empty(String title, String text) => panel([
    const Icon(Icons.inventory_2_outlined, size: 44, color: green),
    const SizedBox(height: 12),
    Text(
      title,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
    ),
    const SizedBox(height: 6),
    Text(text, textAlign: TextAlign.center),
  ]);
  Widget metric(String title, String value, IconData icon) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: line),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconWell(icon, size: 32),
        const SizedBox(height: 13),
        Text(
          title,
          style: const TextStyle(
            color: muted,
            fontSize: 10,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          value,
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 18,
            letterSpacing: -.5,
            color: ink,
          ),
        ),
      ],
    ),
  );
  Widget metrics(List<Widget> children) => LayoutBuilder(
    builder: (c, b) => Wrap(
      spacing: 10,
      runSpacing: 10,
      children: children
          .map((w) => SizedBox(width: (b.maxWidth - 10) / 2, child: w))
          .toList(),
    ),
  );
  Map<String, String> get locations => {
    'store': 'Main store',
    for (final a in agents) a['id'] as String: a['name'] as String,
  };
  Map<String, String> get accountOptions => {
    for (final a in l.accountIds(db)) a: l.accountName(db, a),
  };
  Widget choice(
    String label,
    String value,
    Map<String, String> values,
    ValueChanged<String> changed,
  ) => DropdownButtonFormField<String>(
    initialValue: value,
    key: ValueKey('$label:$value:${values.keys.join()}'),
    decoration: InputDecoration(labelText: label),
    isExpanded: true,
    items: values.entries
        .map(
          (e) => DropdownMenuItem(
            value: e.key,
            child: Text(e.value, overflow: TextOverflow.ellipsis),
          ),
        )
        .toList(),
    onChanged: (v) {
      if (v != null) changed(v);
    },
  );
  @override
  Widget build(BuildContext context) {
    if (!loaded)
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: bootError == null
                  ? const CircularProgressIndicator()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.lock_outline, size: 48),
                        const Text(
                          'Records could not be opened',
                          style: TextStyle(fontSize: 24),
                        ),
                        Text(bootError!),
                        const Text(
                          'Existing records have not been overwritten.',
                        ),
                        TextButton(
                          onPressed: boot,
                          child: const Text('Try again'),
                        ),
                        TextButton(
                          onPressed: () => attempt(restore),
                          child: const Text('Restore a backup'),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      );
    final titles = [
      'Overview',
      'Stock',
      'Sell',
      isAgent ? 'My activity' : 'Agents',
      isAgent ? 'My tools' : 'Business tools',
    ];
    return PopScope(
      canPop: tab == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) updateView(() => tab = 0);
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: green,
          foregroundColor: Colors.white,
          toolbarHeight: 78,
          systemOverlayStyle: SystemUiOverlayStyle.light,
          titleSpacing: 18,
          title: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: lime,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Text(
                  'IE',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                    color: green,
                    letterSpacing: -1,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      db['settings']['name'],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Row(
                      children: [
                        Icon(Icons.circle, size: 5, color: lime),
                        SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            'YOUR BUSINESS, IN HAND',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 8,
                              letterSpacing: 1.3,
                              color: Color(0xFFCDDDCC),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            if (shared != null)
              IconButton(
                tooltip: 'Notifications',
                onPressed: notifications,
                icon: Badge(
                  label: Text('${incomingDeliveries + incomingCash}'),
                  isLabelVisible: incomingDeliveries + incomingCash > 0,
                  child: const Icon(Icons.notifications_outlined),
                ),
              ),
            IconButton(
              tooltip: 'Activity & receipts',
              onPressed: () => openPage('Activity & receipts', journal),
              icon: const Icon(Icons.receipt_long_outlined, size: 22),
            ),
            const SizedBox(width: 5),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              if (store.busy) const LinearProgressIndicator(minHeight: 2),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 900),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
                      children: [
                        section(
                          titles[tab],
                          tab == 0
                              ? 'Your business at a glance • ${l.day()}'
                              : [
                                  '',
                                  'Your products, organised.',
                                  'A new sale starts here.',
                                  'Your team, connected by numbers.',
                                  'Everything you need to run your business.',
                                ][tab],
                        ),
                        ...[
                          home,
                          stock,
                          sell,
                          isAgent ? journal : agentList,
                          isAgent ? agentMore : more,
                        ][tab](),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: BusinessNavigation(
          selected: tab,
          agent: isAgent,
          onSelected: (i) => updateView(() => tab = i),
        ),
      ),
    );
  }

  Future<void> openPage(String title, List<Widget> Function() content) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (context) => ListenableBuilder(
          listenable: Listenable.merge([store, viewRevision]),
          builder: (context, _) => Scaffold(
            appBar: AppBar(title: Text(title)),
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: ListView(
                    padding: const EdgeInsets.all(18),
                    children: content(),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> home() {
    final s = l.calculate(db), r = l.Period(db, l.day(), l.day()).metrics;
    return [
      SalesHero(
        revenue: r['revenue'],
        profit: isAgent ? (db['held_balance'] ?? 0) : r['net'],
        units: r['qtySold'],
        profitLabel: isAgent ? 'Cash held' : 'Net profit',
      ),
      section('Quick actions'),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: QuickTile(
              'New sale',
              Icons.add_shopping_cart_rounded,
              () => updateView(() => tab = 2),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: QuickTile(
              isAgent ? 'Accept stock' : 'Buy stock',
              Icons.inventory_2_outlined,
              store.busy
                  ? null
                  : (isAgent ? deliveryInbox : () => edit('purchase')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: QuickTile(
              isAgent ? 'Send stock' : 'Expense',
              Icons.payments_outlined,
              store.busy
                  ? null
                  : (isAgent ? () => sendDelivery() : () => edit('expense')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: QuickTile(
              isAgent ? 'Activity' : 'Reports',
              Icons.bar_chart_rounded,
              () => openPage(
                isAgent ? 'My activity' : 'Reports',
                isAgent ? journal : reports,
              ),
            ),
          ),
        ],
      ),
      section('Business snapshot'),
      metrics([
        if (!isAgent)
          metric(
            'Business funds',
            fmt(l.sum(l.accounts, (a) => s.balances[a]!)),
            Icons.account_balance_wallet_outlined,
          ),
        metric(
          isAgent ? 'Cash held by you' : 'Money with agents',
          fmt(
            isAgent
                ? (db['held_balance'] ?? 0)
                : l.sum(agents, (a) => s.balances['agent:${a['id']}']!),
          ),
          Icons.groups_outlined,
        ),
        metric('Stock on hand', '${s.units} units', Icons.inventory_2_outlined),
        metric(
          isAgent ? 'Stock value (selling)' : 'Inventory value',
          fmt(s.inventory),
          Icons.stacked_bar_chart_rounded,
        ),
      ]),
      section('Sales this week'),
      salesChart(),
      section('Your accounts'),
      panel([
        for (final a in (isAgent ? ['cash'] : l.accounts))
          accountBalance(a, s.balances[a]!),
        const Divider(),
        if (!isAgent)
          TextButton.icon(
            onPressed: () => openPage('Money & accounts', accountPage),
            icon: const Icon(Icons.arrow_forward_rounded, size: 16),
            label: const Text('Manage money'),
          ),
      ]),
      if (products.isEmpty)
        note(
          'Start with your business details, account opening balances and products. Add existing stock at its original cost.',
        ),
      if (products.any((p) => s.quantity(p['id']) <= (p['low'] ?? 0))) ...[
        section('Stock needs attention'),
        panel(
          products
              .where((p) => s.quantity(p['id']) <= (p['low'] ?? 0))
              .map((p) => pair(p['name'], '${s.quantity(p['id'])} remaining'))
              .toList(),
        ),
      ],
      section('Recent activity'),
      if (events.isEmpty)
        empty(
          'Your next chapter starts here',
          'Add stock or opening money to begin your business records.',
        ),
      ...events.reversed.take(5).map(eventTile),
    ];
  }

  Widget accountBalance(String account, int amount) {
    const colors = [
      Color(0xFF9BAF49),
      Color(0xFF5476B7),
      Color(0xFFCB5E55),
      Color(0xFF4C9C73),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: colors[l.accounts.indexOf(account) % colors.length],
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              l.accountName(db, account),
              style: const TextStyle(fontSize: 13),
            ),
          ),
          Flexible(
            child: Text(
              fmt(amount),
              textAlign: TextAlign.right,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }

  Widget salesChart() {
    final today = DateTime.parse(l.day());
    final days = List.generate(7, (i) => today.subtract(Duration(days: 6 - i)));
    final values = days.map((d) {
      final date = d.toIso8601String().substring(0, 10);
      return l.Period(db, date, date).metrics['revenue'] as int;
    }).toList();
    final peak = values.fold<int>(1, (a, b) => a > b.abs() ? a : b.abs());
    const weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return panel([
      Row(
        children: [
          Expanded(
            child: Text(
              fmt(values.fold<int>(0, (a, b) => a + b)),
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -.6,
              ),
            ),
          ),
          const StatusPill('Last 7 days'),
        ],
      ),
      const SizedBox(height: 4),
      const Text(
        'Net sales • refunds included',
        style: TextStyle(color: muted, fontSize: 11),
      ),
      const SizedBox(height: 20),
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(
          7,
          (i) => Expanded(
            child: Semantics(
              label:
                  '${days[i].toIso8601String().substring(0, 10)}: ${fmt(values[i])}',
              child: Column(
                children: [
                  SizedBox(
                    height: 70,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Container(
                        width: 23,
                        height: values[i] == 0
                            ? 4
                            : 6 + 64 * values[i].abs() / peak,
                        decoration: BoxDecoration(
                          color: values[i] < 0
                              ? const Color(0xFFD59675)
                              : i == 6
                              ? green
                              : const Color(0xFFD7E7B1),
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    weekdays[days[i].weekday - 1],
                    style: TextStyle(
                      fontSize: 10,
                      color: i == 6 ? green : muted,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      if (values.any((v) => v < 0))
        const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text(
            'Peach bars show negative net sales.',
            style: TextStyle(fontSize: 10, color: muted),
          ),
        ),
    ]);
  }

  List<Widget> stock() {
    if (isAgent) return agentStock();
    final s = l.calculate(db);
    final visible = products.where(
      (p) => '${p['name']} ${p['sku'] ?? ''}'.toLowerCase().contains(
        stockQuery.toLowerCase(),
      ),
    );
    return [
      panel([
        Row(
          children: [
            const IconWell(Icons.category_outlined, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '${products.length} products',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text(
                    'INVENTORY VALUE',
                    style: TextStyle(
                      fontSize: 8,
                      letterSpacing: .8,
                      color: muted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    fmt(s.inventory),
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ]),
      actions([
        action('Product', Icons.add, () => edit('product')),
        action(
          'Buy stock',
          Icons.shopping_bag_outlined,
          () => edit('purchase'),
        ),
        action(
          'Existing stock',
          Icons.inventory_outlined,
          () => edit('opening'),
        ),
        action(
          'Send stock',
          Icons.swap_horiz,
          shared == null ? () => edit('stockmove') : () => sendDelivery(),
        ),
        if (shared != null)
          action('Receive stock', Icons.move_to_inbox_outlined, deliveryInbox),
        action('Loss / damage', Icons.warning_amber, () => edit('damage')),
      ]),
      const SizedBox(height: 14),
      TextField(
        decoration: const InputDecoration(
          labelText: 'Search products',
          prefixIcon: Icon(Icons.search),
        ),
        onChanged: (v) => updateView(() => stockQuery = v),
      ),
      const SizedBox(height: 12),
      choice('Stock location', stockLocation, {
        'all': 'All stock',
        ...locations,
      }, (v) => updateView(() => stockLocation = v)),
      const SizedBox(height: 16),
      if (visible.isEmpty)
        empty(
          'No products found',
          'Add your merchandise to start tracking stock.',
        ),
      ...visible.map((p) {
        final n = stockLocation == 'all'
            ? s.quantity(p['id'])
            : s.stock[p['id']]![stockLocation] ?? 0;
        return panel([
          Row(
            children: [
              const IconWell(Icons.inventory_2_outlined, size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p['name'],
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '${p['sku'] ?? ''} • ${fmt(p['price'])}',
                      style: const TextStyle(color: muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Edit product',
                onPressed: () => edit('product', id: p['id']),
                icon: const Icon(Icons.edit_outlined),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  '$n units available',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
              StatusPill(
                n <= (p['low'] ?? 0) ? 'Low stock' : 'In stock',
                warning: n <= (p['low'] ?? 0),
              ),
            ],
          ),
          const Divider(),
          if (stockLocation == 'all')
            ...locations.entries.map(
              (loc) => pair(loc.value, '${s.stock[p['id']]![loc.key] ?? 0}'),
            ),
          actions([
            action('Purchase', Icons.add, () => edit('purchase', id: p['id'])),
            action(
              'Move',
              Icons.swap_horiz,
              () => edit('stockmove', id: p['id']),
            ),
          ]),
        ]);
      }),
    ];
  }

  List<Widget> sell() {
    final s = l.calculate(db),
        total = l.sum(cart, (x) => x['qty'] * x['price'] - x['discount']);
    return [
      note(
        'Choose where the goods are held. Payment can go straight to a business account or be held by the selling agent.',
      ),
      if (!isAgent)
        choice('Selling location', sellingLocation, locations, (v) async {
          if (cart.isNotEmpty &&
              !await confirm(
                'Change location?',
                'This clears the current basket.',
                action: 'Clear basket',
              ))
            return;
          updateView(() {
            sellingLocation = v;
            cart.clear();
          });
        }),
      const SizedBox(height: 14),
      FilledButton.icon(
        onPressed: products.isEmpty ? null : () => addLine(),
        icon: const Icon(Icons.add),
        label: const Text('Add product'),
      ),
      if (products.isEmpty)
        note('Add products and stock before making a sale.'),
      const SizedBox(height: 14),
      if (cart.isEmpty)
        empty(
          'Your basket is empty',
          'Add one or more products to create a receipt.',
        ),
      ...cart.asMap().entries.map((e) {
        final x = e.value,
            p = products.firstWhere((p) => p['id'] == x['product']);
        return panel([
          Text(
            p['name'],
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          Text(
            '${x['qty']} × ${fmt(x['price'])} • ${s.stock[p['id']]![sellingLocation] ?? 0} in stock',
          ),
          pair('Line discount', fmt(x['discount'])),
          pair(
            'Total',
            fmt(x['qty'] * x['price'] - x['discount']),
            strong: true,
          ),
          actions([
            action('Edit', Icons.edit_outlined, () => addLine(index: e.key)),
            action(
              'Remove',
              Icons.delete_outline,
              () => updateView(() => cart.removeAt(e.key)),
            ),
          ]),
        ]);
      }),
      if (cart.isNotEmpty)
        panel([
          pair('Total to receive', fmt(total), strong: true),
          FilledButton.icon(
            onPressed: checkout,
            icon: const Icon(Icons.check_circle_outline),
            label: const Text('Complete sale & receipt'),
          ),
        ]),
    ];
  }

  Future<void> addLine({int? index}) async {
    final x = index == null ? null : cart[index];
    final selected = x?['product'] ?? products.first['id'];
    final result = await showEntry(
      'Basket product',
      [
        Field.select('product', 'Product', {
          for (final p in products) p['id'] as String: p['name'] as String,
        }, selected),
        Field.number('qty', 'Quantity', x?['qty']?.toString() ?? '1'),
        Field.number(
          'price',
          'Selling price (MK)',
          ((x?['price'] ??
                      products.firstWhere(
                        (p) => p['id'] == selected,
                      )['price']) /
                  100)
              .toString(),
          money: true,
          disabled: isAgent,
        ),
        Field.number(
          'discount',
          'Total line discount (MK)',
          ((x?['discount'] ?? 0) / 100).toString(),
          money: true,
        ),
      ],
      (v) async {
        final item = <String, dynamic>{
          'product': v['product'],
          'qty': int.tryParse(v['qty']!) ?? -1,
          'price': isAgent
              ? products.firstWhere((p) => p['id'] == v['product'])['price']
              : l.money(v['price']!),
          'discount': l.money(v['discount']!),
        };
        l.integer(item['qty'], 1);
        l.check(
          !cart.asMap().entries.any(
            (e) => e.key != index && e.value['product'] == item['product'],
          ),
          'This product is already in the basket. Edit its existing line.',
        );
        l.check(
          item['discount'] <= item['qty'] * item['price'],
          'Discount exceeds the line amount.',
        );
        l.check(
          (l.calculate(db).stock[item['product']]![sellingLocation] ?? 0) >=
              item['qty'],
          'Not enough stock at this location.',
        );
        return item;
      },
      productPrices: {
        for (final p in products)
          p['id'] as String: (p['price'] / 100).toString(),
      },
    );
    if (result != null)
      updateView(() {
        if (index == null) {
          cart.add(result);
        } else {
          cart[index] = result;
        }
      });
  }

  Future<void> checkout() async {
    final result = await showEntry(
      'Complete sale',
      [
        Field.text('customer', 'Customer name (optional)'),
        Field.text(
          'phone',
          isAgent ? 'Customer phone' : 'Customer phone (optional)',
          required: isAgent,
        ),
        Field.text(
          'meeting_place',
          isAgent ? 'Meeting Place' : 'Meeting Place (optional)',
          required: isAgent,
        ),
        Field.select('account', 'Payment received into', {
          for (final a in l.accounts.where((a) => !isAgent || a != 'cash'))
            a: l.labels[a]!,
          if (sellingLocation != 'store')
            'agent:$sellingLocation': l.accountName(
              db,
              'agent:$sellingLocation',
            ),
        }, sellingLocation == 'store' ? 'cash' : 'agent:$sellingLocation'),
        Field.text('note', 'Note (optional)'),
      ],
      (v) {
        return store.post({
          'type': 'sale',
          'location': sellingLocation,
          'lines': cart,
          ...v,
        });
      },
      savePaymentProof: isAgent
          ? (store as SharedBusinessStore).savePaymentProof
          : null,
      description:
          'Confirm payment of ${fmt(l.sum(cart, (x) => x['qty'] * x['price'] - x['discount']))} before saving.',
      submit: 'Record paid sale',
    );
    if (result != null) {
      updateView(() => cart.clear());
      await receipt(result);
    }
  }

  Future<DateTime?> pickDate(DateTime current) => showDatePicker(
    context: context,
    initialDate: current,
    firstDate: DateTime(2000),
    lastDate: DateTime(2100),
  );
  Future<void> chooseAgentDate() async {
    final d = await pickDate(DateTime.parse(agentDate));
    if (d != null)
      updateView(() => agentDate = d.toIso8601String().substring(0, 10));
  }

  List<Widget> agentList() => [
    actions([
      action('Add agent', Icons.person_add_alt, () => edit('agent')),
      action('Issue / return stock', Icons.swap_horiz, () => edit('stockmove')),
      action(agentDate, Icons.calendar_today, chooseAgentDate),
    ]),
    const SizedBox(height: 12),
    if (agents.isEmpty)
      empty(
        'Add your sales team',
        'Track each agent’s merchandise, sales and unsettled money.',
      ),
    ...agents.map((a) {
      final r = l.agentSummary(db, a['id'], agentDate, agentDate);
      return panel([
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(
            backgroundColor: cream,
            child: Text((a['name'] as String).substring(0, 1).toUpperCase()),
          ),
          title: Text(
            a['name'],
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          subtitle: Text(
            (a['phone'] ?? '').isEmpty ? 'Sales agent' : a['phone'],
            style: const TextStyle(fontSize: 11, color: muted),
          ),
          trailing: StatusPill(
            r['held'] == 0 ? 'Cleared' : 'To settle',
            warning: r['held'] != 0,
          ),
        ),
        const Divider(),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'STOCK HELD',
                    style: TextStyle(
                      color: muted,
                      fontSize: 9,
                      letterSpacing: 1,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${r['closing']} units',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 19,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'NET UNITS SOLD',
                    style: TextStyle(
                      color: muted,
                      fontSize: 9,
                      letterSpacing: 1,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${r['sold']}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 19,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        pair('Money held', fmt(r['held']), strong: true),
        const SizedBox(height: 6),
        actions([
          action(
            'Daily detail',
            Icons.list_alt,
            () => openPage(a['name'], () => agentDetail(a['id'])),
          ),
          action(
            'Receive money',
            Icons.payments_outlined,
            () => edit('transfer', id: 'agent:${a['id']}'),
          ),
        ]),
      ]);
    }),
  ];
  List<Widget> agentDetail(String id) {
    final a = agents.firstWhere((a) => a['id'] == id),
        r = l.agentSummary(db, id, agentDate, agentDate),
        s = l.calculate(db, agentDate);
    return [
      note(
        'Daily activity • $agentDate. Money held includes earlier unsettled collections.',
      ),
      panel([
        for (final e in {
          'Opening stock': 'opening',
          'Stock received': 'issued',
          'Stock moved out': 'returned',
          'Units sold before returns': 'grossSold',
          'Customer returns received': 'customerReturns',
          'Net units sold': 'sold',
          'Damaged / lost units': 'damage',
          'Closing stock': 'closing',
        }.entries)
          pair(e.key, '${r[e.value]}'),
        for (final e in {
          'Net sales': 'sales',
          'Money handed in': 'handed',
          'Attributed expenses': 'expenses',
          'Money still held': 'held',
        }.entries)
          pair(e.key, fmt(r[e.value])),
      ]),
      section('Daily merchandise detail'),
      ...products.map((p) {
        final lines = events
            .where(
              (e) =>
                  e['voided'] != true &&
                  e['type'] == 'sale' &&
                  e['location'] == id &&
                  e['date'] == agentDate,
            )
            .expand((e) => l.rows(e['lines']))
            .where((x) => x['product'] == p['id']);
        return panel([
          Text(
            p['name'],
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          pair(
            'Units sold before refunds',
            '${l.sum(lines, (x) => x['qty'] as int)}',
          ),
          pair(
            'Sales before refunds',
            fmt(l.sum(lines, (x) => x['total'] as int)),
          ),
          pair('Closing stock', '${s.stock[p['id']]![id] ?? 0} units'),
        ]);
      }),
      note(
        'Product sales above are before refunds. Daily totals include refunds.',
      ),
      actions([
        action('Edit agent', Icons.edit, () => edit('agent', id: a['id'])),
        action(
          'Record expense',
          Icons.payments,
          () => edit('expense', id: 'agent:$id'),
        ),
      ]),
    ];
  }

  List<Widget> accountPage() {
    final s = l.calculate(db);
    return [
      actions([
        action('Add money', Icons.add, () => edit('capital')),
        action('Transfer / hand-in', Icons.swap_horiz, () => edit('transfer')),
        action('Owner withdrawal', Icons.remove, () => edit('withdrawal')),
      ]),
      note(
        'These are recorded balances. Enter payments and transfers as they happen.',
      ),
      panel(
        l
            .accountIds(db)
            .map(
              (a) =>
                  pair(l.accountName(db, a), fmt(s.balances[a]!), strong: true),
            )
            .toList(),
      ),
    ];
  }

  List<String> range() => reportRange(selectedDate, reportPeriod);
  List<Widget> reports() => managerReports();

  String description(Json e) {
    if (e['type'] == 'sale')
      return '${e['receipt']} • ${e['customer'] == '' || e['customer'] == null ? '' : e['customer']}';
    if (e['type'] == 'refund') return '${e['originalReceipt']} • ${e['note']}';
    if (e['product'] != null)
      return '${products.where((p) => p['id'] == e['product']).firstOrNull?['name'] ?? e['product']} • ${e['qty']} units';
    if (e['type'] == 'transfer')
      return '${l.accountName(db, e['from'])} → ${l.accountName(db, e['to'])}';
    if (e['type'] == 'expense' && e['category'] == 'Other')
      return 'Other: ${e['expense_detail'] ?? ''}';
    return '${e['category'] ?? ''} ${e['account'] == null ? '' : l.accountName(db, e['account'])}'
        .trim();
  }

  Widget eventTile(Json e) {
    final icons = <String, IconData>{
      'sale': Icons.shopping_bag_outlined,
      'purchase': Icons.inventory_2_outlined,
      'expense': Icons.payments_outlined,
      'transfer': Icons.swap_horiz_rounded,
      'capital': Icons.account_balance_wallet_outlined,
      'refund': Icons.assignment_return_outlined,
      'stockmove': Icons.local_shipping_outlined,
      'damage': Icons.warning_amber_rounded,
    };
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        leading: IconWell(
          icons[e['type']] ?? Icons.receipt_long_outlined,
          size: 38,
        ),
        title: Text(
          '${l.typeNames[e['type']]}${e['voided'] == true ? ' · Voided' : ''}',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '${description(e)}\n${e['date']} • ${e.containsKey('amount') || e.containsKey('total') || e.containsKey('cost') ? fmt(e['amount'] ?? e['total'] ?? e['cost']) : '${e['qty']} units'}',
            style: const TextStyle(color: muted, fontSize: 11, height: 1.6),
          ),
        ),
        trailing: const Icon(
          Icons.chevron_right_rounded,
          size: 18,
          color: muted,
        ),
        onTap: () => e['type'] == 'sale' && e['voided'] != true
            ? receipt(e)
            : e['cash_id'] != null
            ? cashDetail(e['cash_id'])
            : eventDetail(e),
      ),
    );
  }

  List<Widget> journal() => [
    TextField(
      decoration: const InputDecoration(
        labelText: 'Search activity',
        prefixIcon: Icon(Icons.search),
      ),
      onChanged: (v) => updateView(() => journalQuery = v),
    ),
    const SizedBox(height: 12),
    actions([
      action(
        'Export CSV',
        Icons.download_outlined,
        () => attempt(exportLedger),
      ),
      if (!isAgent) action('Correct latest entry', Icons.undo, undo),
    ]),
    const SizedBox(height: 12),
    ...events.reversed
        .where(
          (e) =>
              '${description(e)} ${e['date']} ${e['note']} ${l.typeNames[e['type']]}'
                  .toLowerCase()
                  .contains(journalQuery.toLowerCase()),
        )
        .map(eventTile),
    if (events.isEmpty)
      empty('No activity yet', 'Every recorded transaction will appear here.'),
  ];
  Future<void> eventDetail(Json e) => openPage(
    l.typeNames[e['type']] ?? 'Entry',
    () => [
      panel([
        pair('Reference', e['id']),
        pair('Date', e['date']),
        pair('Details', description(e)),
        pair('Note', e['note'] ?? '—'),
        pair(
          'Status',
          e['voided'] == true
              ? 'Voided: ${e['voidReason']}'
              : e['pending'] == true
              ? 'Pending server confirmation'
              : 'Posted',
        ),
      ]),
    ],
  );
  Future<void> undo() async {
    if (store is SharedBusinessStore &&
        (store as SharedBusinessStore).role != 'owner') {
      toast('Administrator access required.');
      return;
    }
    final active = events.where((e) => e['voided'] != true);
    if (active.isEmpty) {
      toast('There are no entries to correct.');
      return;
    }
    await showEntry(
      'Correct latest entry',
      [Field.text('reason', 'Reason for correction', required: true)],
      (v) async {
        await store.change((d) => l.voidLatest(d, v['reason']!));
        return <String, dynamic>{};
      },
      description:
          'Reverse ${l.typeNames[active.last['type']]} — ${description(active.last)}. Its audit record will remain. Re-enter the correct transaction afterwards.',
      submit: 'Void latest entry',
    );
  }

  List<Widget> more() {
    final entries = <(String, String, IconData, VoidCallback)>[
      if (store is SharedBusinessStore &&
          (store as SharedBusinessStore).role == 'owner')
        (
          'Manage users',
          'Create users, roles and temporary passwords',
          Icons.manage_accounts_outlined,
          () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) =>
                  UsersPage(session: (store as SharedBusinessStore).session),
            ),
          ),
        ),
      if (store is SharedBusinessStore &&
          (store as SharedBusinessStore).role == 'owner')
        (
          'Manage locations',
          'District names and receipt abbreviations',
          Icons.location_on_outlined,
          () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => LocationsPage(
                session: (store as SharedBusinessStore).session,
              ),
            ),
          ),
        ),
      (
        'Live connection test',
        'Check two-phone signals and saved updates',
        Icons.sensors_rounded,
        () => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => const ConnectionTestPage()),
        ),
      ),
      (
        'Money & accounts',
        'Balances, capital and agent hand-ins',
        Icons.account_balance_wallet_outlined,
        () => openPage('Money & accounts', accountPage),
      ),
      (
        'Record expense',
        'Transport, rent, commission and more',
        Icons.payments_outlined,
        () => edit('expense'),
      ),
      (
        'Reports',
        'Daily, weekly, monthly and yearly summaries',
        Icons.bar_chart,
        () => openPage('Reports', reports),
      ),
      (
        'Activity & receipts',
        'Transactions and corrections',
        Icons.receipt_long_outlined,
        () => openPage('Activity & receipts', journal),
      ),
      (
        'Business & receipts',
        'Your contact details and receipt message',
        Icons.business_outlined,
        () => edit('settings'),
      ),
      (
        store is SharedBusinessStore
            ? 'Export business records'
            : 'Back up records',
        store is SharedBusinessStore
            ? 'JSON snapshot for review'
            : 'Save a complete JSON backup',
        Icons.backup_outlined,
        () => attempt(backup),
      ),
      if (store is! SharedBusinessStore)
        (
          'Restore backup',
          'Import v1.0 or Flutter records',
          Icons.restore,
          () => attempt(restore),
        ),
      (
        'Getting started',
        'Setup and daily workflow',
        Icons.help_outline,
        () => openPage(
          'Getting started',
          () => [
            note(
              '1. Set business and receipt details.\n\n2. Add opening money to each account.\n\n3. Create products and add existing stock at cost.\n\n4. Add agents and move stock to them.\n\n5. Record paid sales and share receipts.\n\n6. Record expenses and transfer agent collections into business accounts.\n\n7. Review reports and save a backup.',
            ),
            note(
              store is SharedBusinessStore
                  ? 'Shared business records with offline pending changes. Fully paid sales and purchases, whole-unit stock and full refunds. Server confirmation uses the Malawi date of acceptance; pending records are marked until confirmed. No credit sales, automatic bank connections or VAT calculation.'
                  : 'Offline on one device. Fully paid sales and purchases; whole-unit stock; full refunds only. No credit sales, cloud sync, automatic bank connections or VAT calculation. Transactions use today’s Malawi date. Print or save a PDF using your device’s printing options.',
            ),
          ],
        ),
      ),
      if (shared?.role == 'owner')
        (
          'Reset Data',
          'Erase business records · cmulawuzi only',
          Icons.delete_forever_outlined,
          () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => ResetDataPage(store: shared!),
            ),
          ),
        ),
    ];
    return [
      ...entries.map(
        (e) => Card(
          child: ListTile(
            contentPadding: const EdgeInsets.all(14),
            leading: IconWell(e.$3),
            title: Text(
              e.$1,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              e.$2,
              style: const TextStyle(color: muted, fontSize: 11, height: 1.5),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: e.$4,
          ),
        ),
      ),
      note(
        'Keep regular backups. Uninstalling or clearing app data removes local records. Backup files contain your business information; store them privately.',
      ),
      const Center(
        child: Text(
          'Integrity Enterprise • Flutter 1.3 • Connection test\nMWK • Malawi time',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.black54),
        ),
      ),
    ];
  }

  Future<void> edit(String type, {String id = ''}) async {
    if (store is SharedBusinessStore) {
      final shared = store as SharedBusinessStore;
      if (type == 'agent') {
        if (shared.role == 'owner')
          await Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => UsersPage(session: shared.session),
            ),
          );
        else
          toast('Ask your administrator to manage users.');
        return;
      }
      if (['settings', 'capital', 'withdrawal', 'opening'].contains(type) &&
          shared.role != 'owner') {
        toast('Administrator access required.');
        return;
      }
    }
    if (['purchase', 'opening', 'damage', 'stockmove'].contains(type) &&
        products.isEmpty) {
      toast('Add a product first.');
      return edit('product');
    }
    final p = products.where((p) => p['id'] == id).firstOrNull,
        a = agents.where((a) => a['id'] == id).firstOrNull;
    final fields = <Field>[];
    String title = l.typeNames[type] ?? '', help = '';
    Field product() => Field.select('product', 'Product', {
      for (final p in products) p['id'] as String: p['name'] as String,
    }, p?['id'] ?? products.first['id']);
    Field quantity() => Field.number('qty', 'Quantity', '1');
    Field amount() => Field.number('amount', 'Amount (MK)', '', money: true);
    Field account([
      String value = 'cash',
      String key = 'account',
      String label = 'Account',
    ]) => Field.select(key, label, accountOptions, value);
    Field note() => Field.text('note', 'Note / reference (optional)');
    if (type == 'product') {
      title = p == null ? 'Add product' : 'Edit product';
      fields.addAll([
        Field.text(
          'name',
          'Product name',
          value: p?['name'] ?? '',
          required: true,
        ),
        Field.text('sku', 'SKU / model', value: p?['sku'] ?? ''),
        Field.number(
          'price',
          'Selling price (MK)',
          ((p?['price'] ?? 0) / 100).toString(),
          money: true,
        ),
        Field.number('low', 'Low-stock alert at', (p?['low'] ?? 2).toString()),
      ]);
    }
    if (type == 'agent') {
      title = a == null ? 'Add agent' : 'Edit agent';
      fields.addAll([
        Field.text(
          'name',
          'Agent name',
          value: a?['name'] ?? '',
          required: true,
        ),
        Field.text('phone', 'Phone (optional)', value: a?['phone'] ?? ''),
      ]);
    }
    if (type == 'settings') {
      title = 'Business & receipts';
      fields.addAll([
        Field.text(
          'name',
          'Business name',
          value: db['settings']['name'],
          required: true,
        ),
        Field.text(
          'phone',
          'Business phone',
          value: db['settings']['phone'] ?? '',
        ),
        Field.text(
          'address',
          'Business address',
          value: db['settings']['address'] ?? '',
        ),
        Field.text(
          'footer',
          'Receipt message',
          value: db['settings']['footer'] ?? '',
        ),
      ]);
    }
    if (type == 'purchase' || type == 'opening') {
      help = type == 'purchase'
          ? 'Stock increases and payment leaves the selected account.'
          : 'Add goods already owned when starting. This does not deduct money.';
      fields.addAll([
        product(),
        quantity(),
        Field.number('unitCost', 'Cost per item (MK)', '', money: true),
        if (type == 'purchase') ...[
          account(),
          Field.text(
            'supplier',
            store is SharedBusinessStore
                ? 'Supplier name'
                : 'Supplier (optional)',
            required: store is SharedBusinessStore,
          ),
        ],
        note(),
      ]);
    }
    if (type == 'capital' || type == 'withdrawal') {
      help = type == 'capital'
          ? 'Opening balances or new owner investment. This is not sales income.'
          : 'Owner money taken out. This is not an operating expense.';
      fields.addAll([
        Field.select('account', 'Account', l.labels, 'cash'),
        amount(),
        note(),
      ]);
    }
    if (type == 'transfer') {
      help =
          'Agent hand-ins transfer held money into a business account. They are not another sale.';
      fields.addAll([
        account(id.startsWith('agent:') ? id : 'cash', 'from', 'From account'),
        Field.select(
          'to',
          'To account',
          l.labels,
          id.startsWith('agent:') ? 'cash' : 'bank',
        ),
        amount(),
        note(),
      ]);
    }
    if (type == 'stockmove') {
      help =
          'Move goods between the main store and agents without recording a sale.';
      fields.addAll([
        product(),
        Field.select('from', 'From location', locations, 'store'),
        Field.select(
          'to',
          'To location',
          locations,
          agents.isEmpty ? 'store' : agents.first['id'],
        ),
        quantity(),
        note(),
      ]);
    }
    if (type == 'damage') {
      fields.addAll([
        product(),
        Field.select('location', 'Stock location', locations, 'store'),
        quantity(),
        Field.text('note', 'Reason for loss', required: true),
      ]);
      help = 'Removes stock and deducts its cost from net profit.';
    }
    if (type == 'expense') {
      fields.addAll([
        Field.select('category', 'Category', {
          for (final x in [
            'Transport',
            'Lunch',
            'Airtime',
            'Commission',
            'Advertising',
            'Rent',
            'Allowances',
            'Utilities',
            'Other',
          ])
            x: x,
        }, 'Transport'),
        amount(),
        account(id.startsWith('agent:') ? id : 'cash'),
        Field.select('agent', 'Agent attribution', {
          '': 'General business',
          for (final a in agents) a['id'] as String: a['name'] as String,
        }, id.startsWith('agent:') ? id.substring(6) : ''),
        note(),
      ]);
    }
    if (type == 'refund') {
      final sale = events.firstWhere((e) => e['id'] == id);
      help =
          'Refund ${fmt(sale['total'])} for ${sale['receipt']}. Confirm all items have been received back.';
      fields.addAll([
        account(sale['account'], 'account', 'Refund from'),
        Field.select(
          'location',
          'Return items to',
          locations,
          sale['location'],
        ),
        Field.text('note', 'Reason for refund', required: true),
      ]);
    }
    await showEntry(title, fields, (v) async {
      if (type == 'product' || type == 'agent') {
        final listName = type == 'product' ? 'products' : 'agents';
        l.check(
          !l
              .rows(db[listName])
              .any(
                (r) =>
                    r['id'] != id &&
                    (r['name'] as String).toLowerCase() ==
                        v['name']!.trim().toLowerCase(),
              ),
          'That name already exists.',
        );
        return store.change((d) {
          final record = <String, dynamic>{
            ...v,
            'id': id.isEmpty
                ? '${type == 'product' ? 'p' : 'a'}${DateTime.now().microsecondsSinceEpoch}'
                : id,
            'name': v['name']!.trim(),
          };
          if (type == 'product') {
            record['price'] = l.money(v['price']!);
            record['low'] = int.tryParse(v['low']!) ?? -1;
            l.integer(record['low']);
          }
          final list = l.rows(d[listName]),
              i = list.indexWhere((r) => r['id'] == id);
          if (i < 0) {
            list.add(record);
          } else {
            list[i] = record;
          }
          return record;
        });
      }
      if (type == 'settings')
        return store.change((d) {
          d['settings'] = {...v, 'name': v['name']!.trim()};
          return d['settings'] as Json;
        });
      final data = <String, dynamic>{...v, 'type': type};
      for (final k in ['amount', 'unitCost']) {
        if (data.containsKey(k)) data[k] = l.money(data[k]);
      }
      if (data.containsKey('qty'))
        data['qty'] = int.tryParse(data['qty']) ?? -1;
      if (type == 'refund') data['sale'] = id;
      return store.post(data);
    }, description: help);
  }

  Future<Json?> showEntry(
    String title,
    List<Field> fields,
    Future<Json> Function(Map<String, String>) save, {
    String description = '',
    String submit = 'Save',
    Map<String, String>? productPrices,
    Future<String> Function(Uint8List)? savePaymentProof,
  }) => Navigator.push<Json>(
    context,
    MaterialPageRoute(
      builder: (_) => EntryPage(
        title: title,
        fields: fields,
        save: save,
        description: description,
        submit: submit,
        productPrices: productPrices,
        savePaymentProof: savePaymentProof,
      ),
    ),
  );
  bool refunded(Json e) => events.any(
    (r) => r['type'] == 'refund' && r['sale'] == e['id'] && r['voided'] != true,
  );
  String receiptText(Json e) {
    final biz = e['business'] ?? db['settings'];
    return '${biz['name']}\n${biz['address'] ?? ''}\n${biz['phone'] ?? ''}\n\nSALES RECEIPT ${e['receipt']}\n${e['date']}\nSTATUS: ${e['pending'] == true
        ? 'PENDING SERVER CONFIRMATION'
        : refunded(e)
        ? 'REFUNDED'
        : 'PAID'}\nCustomer: ${e['customer'] == '' || e['customer'] == null ? '' : e['customer']}\n${e['phone'] ?? ''}\nServed by: ${l.locationName(db, e['location'])}\n\n${l.rows(e['lines']).map((x) => '${x['name']}\n${x['qty']} x ${fmt(x['price'])}  Discount ${fmt(x['discount'])}\n${fmt(x['total'])}').join('\n\n')}\n\nTOTAL PAID: ${fmt(e['total'])}\n${e['note'] ?? ''}\n\n${biz['footer'] ?? ''}';
  }

  Future<void> receipt(Json e) => openPage('Receipt', () {
    e = events.where((x) => x['id'] == e['id']).firstOrNull ?? e;
    final current = {...e, 'refunded': refunded(e)};
    return [
      ReceiptArtwork(event: current),
      if ((current['payment_proof_path'] ?? '').toString().isNotEmpty &&
          store is SharedBusinessStore)
        action(
          'View payment proof',
          Icons.photo_outlined,
          () => attempt(() async {
            final shared = store as SharedBusinessStore,
                api = shared.session.api;
            if (api is! SupabaseAccountApi)
              throw const FormatException(
                'Reconnect to view the payment photo.',
              );
            final bytes = await PaymentProofs.read(
              api.client,
              shared.vault,
              current['payment_proof_path'],
            );
            if (!mounted) return;
            await Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  appBar: AppBar(title: const Text('Payment proof')),
                  body: Center(
                    child: InteractiveViewer(
                      maxScale: 5,
                      child: Image.memory(bytes),
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      note(DeviceFiles.receiptShareHelp),
      actions([
        action(
          'Print / Save PDF',
          Icons.print_outlined,
          () => attempt(() async {
            final pages = await ReceiptDesign.render(current);
            await DeviceFiles.printReceipt(e['receipt'], pages);
          }),
        ),
        action(
          'Share',
          Icons.share_outlined,
          () => attempt(() async {
            l.check(
              e['pending'] != true,
              'Wait for the sale to sync before sharing the final receipt.',
            );
            final phone = normalizeCustomerPhone(e['phone'] ?? '');
            final pages = await ReceiptDesign.render(current);
            await DeviceFiles.shareReceipt(
              e['receipt'],
              receiptText(e),
              phone,
              pages: pages,
            );
          }),
        ),
        if (!isAgent && !refunded(e))
          action(
            'Return & refund',
            Icons.assignment_return_outlined,
            () => edit('refund', id: e['id']),
          ),
      ]),
    ];
  });
  String csv(List<List<dynamic>> data) =>
      '\ufeff${data.map((row) => row.map((value) {
        var s = (value ?? '').toString();
        if (value is! num && RegExp(r'^[=+@\-\t\r]').hasMatch(s)) s = "'$s";
        return '"${s.replaceAll('"', '""')}"';
      }).join(',')).join('\r\n')}';
  List<List<dynamic>> reportRows() => managerReportRows();

  String reportText() => reportRows().map((r) => r.join('   |   ')).join('\n');
  Future<void> exportReport() async {
    if (await DeviceFiles.export(
      'Integrity-Report-${range()[0]}.csv',
      'text/csv',
      csv(reportRows()),
    ))
      toast('Report saved.');
  }

  Future<void> exportLedger() async {
    final data = <List<dynamic>>[
      [
        'Date',
        'Reference',
        'Type',
        'Description',
        'Account / from',
        'To',
        'Quantity',
        'Amount MWK',
        'Note',
        'Status',
      ],
      ...events.map(
        (e) => [
          e['date'],
          e['receipt'] ?? e['id'],
          l.typeNames[e['type']],
          description(e),
          e['account'] != null
              ? l.accountName(db, e['account'])
              : e['from'] ?? '',
          e['to'] ?? '',
          e['qty'] ??
              (e['lines'] == null ? '' : l.sum(e['lines'], (x) => x['qty'])),
          (e['amount'] ?? e['total'] ?? e['cost'] ?? 0) / 100,
          e['note'] ?? '',
          e['voided'] == true
              ? 'Voided: ${e['voidReason']}'
              : e['pending'] == true
              ? 'Pending server confirmation'
              : 'Posted',
        ],
      ),
    ];
    if (await DeviceFiles.export(
      'Integrity-Ledger-${l.day()}.csv',
      'text/csv',
      csv(data),
    ))
      toast('Ledger saved.');
  }

  Future<void> backup() async {
    if (await DeviceFiles.export(
      'Integrity-Backup-${l.day()}.json',
      'application/json',
      const JsonEncoder.withIndent('  ').convert(db),
    ))
      toast('Backup saved.');
  }

  Future<void> restore() async {
    if (!await confirm(
      'Restore a backup',
      'Restoring replaces the records on this device. Export a current backup first. Choose a file to validate before confirming replacement.',
      action: 'Choose file',
    ))
      return;
    final raw = await DeviceFiles.importBackup();
    if (raw == null) return;
    final candidate = l.validate(jsonDecode(raw));
    if (!await confirm(
      'Replace current records?',
      '${candidate['settings']['name']}\n${(candidate['products'] as List).length} products\n${(candidate['agents'] as List).length} agents\n${(candidate['events'] as List).length} activity entries\n\nThese records will replace the current data.',
      action: 'Replace records',
    ))
      return;
    await store.restore(candidate);
    updateView(() {
      loaded = true;
      bootError = null;
      cart.clear();
      sellingLocation = 'store';
      stockLocation = 'all';
      tab = 0;
    });
    toast('Backup restored.');
  }
}
