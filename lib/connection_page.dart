part of 'main.dart';

class ConnectionTestPage extends StatefulWidget {
  final ProbeBackend Function()? backendFactory;
  const ConnectionTestPage({super.key, this.backendFactory});
  @override
  State<ConnectionTestPage> createState() => _ConnectionTestPageState();
}

class _ConnectionTestPageState extends State<ConnectionTestPage>
    with WidgetsBindingObserver {
  late LiveProbeController probe;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _create();
  }

  void _create() {
    probe = LiveProbeController(
      widget.backendFactory?.call() ?? SupabaseProbeBackend(),
    );
    probe.start();
  }

  void _reconnect() {
    probe.dispose();
    setState(_create);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reconnect();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    probe.dispose();
    super.dispose();
  }

  Widget card(List<Widget> children) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
  Widget heading(String title, String detail) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 8),
      Text(
        detail,
        style: const TextStyle(fontSize: 12, color: muted, height: 1.5),
      ),
      const SizedBox(height: 16),
    ],
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Live connection test'),
      actions: [
        IconButton(
          tooltip: 'Reconnect',
          onPressed: _reconnect,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: SafeArea(
      child: AnimatedBuilder(
        animation: probe,
        builder: (context, _) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 650),
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: green,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.sensors_rounded, color: lime, size: 30),
                      const SizedBox(height: 12),
                      const Text(
                        'Two phones. One live test.',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 23,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Open this screen on both phones. No login is needed for these synthetic tests.',
                        style: TextStyle(
                          color: Color(0xFFD5E3D7),
                          fontSize: 12,
                          height: 1.6,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'THIS SESSION  ${probe.device}',
                        style: const TextStyle(
                          color: lime,
                          fontSize: 11,
                          letterSpacing: 1,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                card([
                  heading(
                    '1. Live signal',
                    'Send a signal from one phone. The other phone should receive it and confirm delivery automatically.',
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: StatusPill(
                      probe.signalReady ? 'Connected' : 'Not connected',
                      warning: !probe.signalReady,
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (probe.signalProblem != null)
                    Text(
                      probe.signalProblem!,
                      style: const TextStyle(color: muted, fontSize: 12),
                    ),
                  Text(
                    '${probe.confirmed}',
                    style: const TextStyle(
                      fontSize: 38,
                      fontWeight: FontWeight.w800,
                      color: green,
                    ),
                  ),
                  const Text(
                    'signals confirmed by another device',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Sent: ${probe.sent}   •   Received: ${probe.received}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: probe.signalReady && !probe.sending
                        ? probe.sendPing
                        : null,
                    icon: const Icon(Icons.send_rounded, size: 18),
                    label: Text(
                      probe.sending ? 'Sending…' : 'Send test signal',
                    ),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Signals are temporary. This tests delivery, not database storage.',
                    style: TextStyle(fontSize: 11, color: muted, height: 1.5),
                  ),
                ]),
                card([
                  heading(
                    '2. Saved database update',
                    'After the SQL setup, increase this shared counter. Both phones should show the same saved number, including after reopening this screen.',
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: StatusPill(
                      probe.databaseLive
                          ? 'Database listener connected'
                          : 'Database listener not ready',
                      warning: !probe.databaseLive,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    probe.counter == null
                        ? '—'
                        : '${probe.counter!['revision']}',
                    style: const TextStyle(
                      fontSize: 38,
                      fontWeight: FontWeight.w800,
                      color: green,
                    ),
                  ),
                  if (probe.counter != null)
                    Text(
                      'Last device: ${probe.counter!['last_device']}\nRemote updates received here: ${probe.remoteDatabaseUpdates}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: muted,
                        height: 1.6,
                      ),
                    ),
                  if (probe.databaseProblem != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        probe.databaseProblem!,
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.5,
                          color: muted,
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: probe.activeCounter && !probe.saving
                        ? probe.increment
                        : null,
                    icon: const Icon(Icons.add),
                    label: Text(
                      probe.saving ? 'Saving…' : 'Increase shared test counter',
                    ),
                  ),
                  TextButton.icon(
                    onPressed: probe.reading ? null : probe.refreshCounter,
                    icon: const Icon(Icons.refresh, size: 17),
                    label: Text(
                      probe.reading ? 'Checking…' : 'Refresh saved counter',
                    ),
                  ),
                  const Text(
                    'The SQL setup allows only this test counter for 48 hours. It does not give anonymous users access to business transactions.',
                    style: TextStyle(fontSize: 11, color: muted, height: 1.5),
                  ),
                ]),
                if (probe.actionProblem != null)
                  card([
                    Text(
                      probe.actionProblem!,
                      style: const TextStyle(
                        color: Color(0xFF9D6120),
                        height: 1.5,
                      ),
                    ),
                  ]),
                if (probe.activity.isNotEmpty)
                  card([
                    heading('Test activity', 'Most recent first'),
                    ...probe.activity.map(
                      (x) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          x,
                          style: const TextStyle(fontSize: 11, height: 1.5),
                        ),
                      ),
                    ),
                  ]),
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text(
                    'Business records are still stored on this phone. Shared sales, stock and accounts will be connected after the live schema and access rules are verified.',
                    style: TextStyle(fontSize: 12, color: muted, height: 1.6),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
