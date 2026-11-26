part of 'main.dart';

extension CashViews on _WorkspaceState {
  List<Json> get cashSubmissions => l.rows(db['cash_submissions'] ?? []);
  int get incomingCash => isAgent
      ? 0
      : cashSubmissions.where((x) => x['status'] == 'pending').length;
  Future<void> notifications() => openPage(
    'Notifications',
    () => [
      action(
        'Stock notifications ($incomingDeliveries)',
        Icons.local_shipping_outlined,
        deliveryInbox,
      ),
      action(
        isAgent ? 'Cash submissions' : 'Cash awaiting receipt ($incomingCash)',
        Icons.payments_outlined,
        cashInbox,
      ),
    ],
  );
  Future<void> sendCashPage() async {
    final result = await Navigator.push<Json>(
      context,
      MaterialPageRoute(
        builder: (_) => EntryPage(
          title: 'Send Cash in Hand',
          description:
              'Cash in hand: ${fmt(db['held_balance'] ?? 0)}. Sent money is reserved immediately and awaits receipt by the owner or accountant.',
          submit: 'Send',
          fields: [
            Field.number('amount', 'Amount (MK)', '', money: true),
            Field.select('account', 'To Account', {
              'bank': 'Bank',
              'airtel': 'Airtel Money',
              'mpamba': 'Mpamba',
            }, 'bank'),
          ],
          savePaymentProof: shared!.savePaymentProof,
          save: (v) => shared!.sendCash(
            l.money(v['amount']!),
            v['account']!,
            v['payment_proof_path']!,
          ),
        ),
      ),
    );
    if (result != null && mounted) {
      toast('Cash submission saved. Keep the app open with internet to sync.');
      await cashInbox();
    }
  }

  Future<void> cashInbox() => openPage(
    isAgent ? 'Cash submissions' : 'Receive cash',
    () => [
      if (cashSubmissions.isEmpty)
        empty(
          'No cash submissions',
          'Cash sent by sales agents will appear here.',
        ),
      for (final c in cashSubmissions.reversed)
        panel([
          Text(
            deliveryLocation(c['agent']),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          pair('Amount', fmt(c['amount'])),
          pair(
            'Status',
            c['upload_pending'] == true
                ? 'Awaiting upload'
                : c['resolution_pending'] == true
                ? 'Receipt awaiting sync'
                : c['status'] == 'received'
                ? 'Received'
                : 'Awaiting receipt',
          ),
          if (c['status'] == 'pending' &&
              !isAgent &&
              c['resolution_pending'] != true)
            action(
              'Receive',
              Icons.check_circle_outline,
              () => attempt(() async {
                if (!await confirm(
                  'Receive cash?',
                  'Confirm receipt of ${fmt(c['amount'])} from ${deliveryLocation(c['agent'])}. The amount will be recorded in the destination account.',
                ))
                  return;
                await shared!.receiveCash(c['id']);
                if (cashSubmissions.any(
                  (x) => x['id'] == c['id'] && x['status'] == 'received',
                ))
                  await cashDetail(c['id']);
                else
                  toast(shared!.status);
              }),
            ),
          if (isAgent || c['status'] == 'received')
            action(
              'View record',
              Icons.receipt_long_outlined,
              () => cashDetail(c['id']),
            ),
        ]),
    ],
  );
  Future<void> cashDetail(String id) => openPage('Cash record', () {
    final c = cashSubmissions.where((x) => x['id'] == id).firstOrNull;
    if (c == null) return [note('Sync to load this cash record.')];
    if (!isAgent && c['status'] != 'received')
      return [
        note(
          'Receive this submission in notifications before viewing its details.',
        ),
        action('Receive cash', Icons.move_to_inbox_outlined, cashInbox),
      ];
    return [
      panel([
        pair('Sales agent', deliveryLocation(c['agent'])),
        pair('Amount', fmt(c['amount'])),
        pair('To account', l.accountName(db, c['destination'])),
        pair('Sent', cashTime(c['sent_at'])),
        pair('Status', c['status']),
        if (c['received_at'] != null)
          pair('Received', cashTime(c['received_at'])),
        pair('Reference', c['id']),
      ]),
      if (!isAgent && c['status'] == 'received') ...[
        if (c['proof_state'] == 'consumed')
          note(
            'Proof photo already opened and deleted. This cash record is retained.',
          )
        else
          action(
            'View once & delete photo',
            Icons.visibility_outlined,
            () => attempt(() async {
              if (!await confirm(
                'Open photo once?',
                'Only one owner or accountant can open this photo. It will be deleted from storage before display. Use a stable connection: an interrupted download cannot be recovered.',
                action: 'Open once',
              ))
                return;
              if (!mounted) return;
              await Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => CashProofPage(store: shared!, id: id),
                ),
              );
              await shared!.sync();
            }),
          ),
      ],
    ];
  });
}

String cashTime(dynamic value) => value == null
    ? '—'
    : '${DateTime.parse(value).toUtc().add(const Duration(hours: 2)).toIso8601String().substring(0, 19).replaceFirst('T', ' ')} CAT';

class CashProofPage extends StatefulWidget {
  final SharedBusinessStore store;
  final String id;
  const CashProofPage({super.key, required this.store, required this.id});
  @override
  State<CashProofPage> createState() => _CashProofPageState();
}

class _CashProofPageState extends State<CashProofPage> {
  MemoryImage? photo;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final api = widget.store.session.api;
      l.check(
        api is SupabaseAccountApi,
        'Connect to the live account to view this photo.',
      );
      l.check(
        await widget.store.session.refresh() && widget.store.active,
        'Sign in again before viewing the photo.',
      );
      final r = await (api as SupabaseAccountApi).client.functions.invoke(
        'integrity-cash-proof',
        body: {'business_id': widget.store.business, 'id': widget.id},
      );
      final data = Map<String, dynamic>.from(r.data as Map);
      l.check(
        r.status == 200 && data['image'] is String,
        data['error'] ?? 'Photo unavailable.',
      );
      final bytes = base64Decode(data['image']);
      if (mounted)
        setState(() => photo = MemoryImage(bytes));
      else
        bytes.fillRange(0, bytes.length, 0);
    } catch (_) {
      if (mounted)
        setState(
          () => error = 'This photo could not be opened. It may already have been viewed, or the connection was interrupted. Close this page and sync the cash record.',
        );
    }
  }

  @override
  void dispose() {
    photo?.evict();
    photo = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Cash proof · one viewing')),
    body: SafeArea(
      child: Center(
        child: photo != null
            ? Column(
                children: [
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Photo deleted from storage. Closing this page ends this viewing.',
                    ),
                  ),
                  Expanded(
                    child: InteractiveViewer(child: Image(image: photo!)),
                  ),
                ],
              )
            : error != null
            ? Padding(padding: const EdgeInsets.all(24), child: Text(error!))
            : const CircularProgressIndicator(),
      ),
    ),
  );
}
