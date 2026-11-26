part of 'main.dart';

class AgentReportsPage extends StatefulWidget {
  final SharedBusinessStore store;
  const AgentReportsPage({super.key, required this.store});
  @override
  State<AgentReportsPage> createState() => _AgentReportsPageState();
}

class _AgentReportsPageState extends State<AgentReportsPage> {
  String period = 'Daily';
  DateTime selected = DateTime.parse(reportDay(DateTime.now()));
  bool sharing = false;
  Future<void> share() async {
    final values = await showDialog<Json>(
      context: context,
      builder: (_) => ReportShareDialog(period: period),
    );
    if (values == null || !mounted) return;
    setState(() => sharing = true);
    try {
      await widget.store.sync();
      l.check(
        widget.store.online &&
            widget.store.pendingCount == 0 &&
            !widget.store.hasConflict,
        'Connect and sync pending changes before sharing the final report.',
      );
      final current = AgentReport.build(widget.store.db, selected, period);
      final pages = await ReportDesign.render(
        current,
        note: values['note'],
        business: widget.store.db['settings']['name'],
      );
      await DeviceFiles.shareReceipt(
        '${current.period} report ${current.start} · ${current.agent}',
        '',
        values['phone'],
        pages: pages,
      );
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorText(e))));
    } finally {
      if (mounted) setState(() => sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) {
      final ready =
          widget.store.role == 'sales_agent' &&
          widget.store.db['report_version'] == 1;
      final report = AgentReport.build(widget.store.db, selected, period);
      return Scaffold(
        appBar: AppBar(
          title: const Text('Reports'),
          actions: [
            if (ready && ['Daily', 'Weekly'].contains(period))
              IconButton(
                tooltip: 'Share ${period.toLowerCase()} report',
                onPressed: sharing ? null : share,
                icon: const Icon(Icons.share_outlined),
              ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Your performance',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: period,
              decoration: const InputDecoration(labelText: 'Report period'),
              items: [
                for (final value in ['Daily', 'Weekly', 'Monthly'])
                  DropdownMenuItem(value: value, child: Text(value)),
              ],
              onChanged: sharing ? null : (v) => setState(() => period = v!),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text(
                '${report.start}${report.end == report.start ? '' : ' to ${report.end}'}',
              ),
              onPressed: sharing
                  ? null
                  : () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: selected,
                        firstDate: DateTime(2000),
                        lastDate: DateTime.parse(reportDay(DateTime.now())),
                      );
                      if (d != null && mounted) setState(() => selected = d);
                    },
            ),
            if (!ready)
              const Text('Connect and sync once to load your report history.'),
            if (ready) ...[
              if (widget.store.pendingCount > 0)
                Text(
                  '${widget.store.pendingCount} pending changes are excluded. Sync to update.',
                ),
              ReportArtwork(
                report: report,
                business: widget.store.db['settings']['name'],
              ),
              if (['Daily', 'Weekly'].contains(period))
                FilledButton.icon(
                  onPressed: sharing ? null : share,
                  icon: const Icon(Icons.share_outlined),
                  label: Text(
                    sharing
                        ? 'Preparing report…'
                        : 'Share ${period.toLowerCase()} report',
                  ),
                ),
            ],
          ],
        ),
      );
    },
  );
}

class ReportShareDialog extends StatefulWidget {
  final String period;
  const ReportShareDialog({super.key, this.period = 'Daily'});
  @override
  State<ReportShareDialog> createState() => _ReportShareDialogState();
}

class _ReportShareDialogState extends State<ReportShareDialog> {
  final phone = TextEditingController(), note = TextEditingController();
  String? error;
  @override
  void dispose() {
    phone.dispose();
    note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Send ${widget.period.toLowerCase()} report'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'WhatsApp number'),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: note,
            maxLength: 500,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Note (optional)'),
          ),
          Text(DeviceFiles.reportShareHelp),
          if (error != null)
            Text(error!, style: const TextStyle(color: Colors.red)),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          try {
            final number = normalizeCustomerPhone(phone.text);
            Navigator.pop(context, {'phone': number, 'note': note.text.trim()});
          } catch (e) {
            setState(() => error = errorText(e));
          }
        },
        child: const Text('Send'),
      ),
    ],
  );
}
