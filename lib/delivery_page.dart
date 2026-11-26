part of 'main.dart';

extension DeliveryViews on _WorkspaceState {
  List<Json> get deliveries => l.rows(db['deliveries'] ?? []);
  bool canResolve(Json d) =>
      d['to'] == db['member_id'] ||
      (d['to'] == 'store' && ['owner', 'accountant'].contains(db['role']));
  int get incomingDeliveries =>
      deliveries.where((d) => d['status'] == 'pending' && canResolve(d)).length;
  String deliveryLocation(String id) => id == 'store'
      ? 'Main store'
      : l
                .rows(db['recipients'] ?? db['agents'])
                .where((x) => x['id'] == id)
                .firstOrNull?['name'] ??
            l.locationName(db, id);

  Future<void> deliveryInbox() => openPage(
    'Stock notifications',
    () => [
      note(
        'Accept a delivery only after checking the goods. Stock becomes available after acceptance syncs. Damage/loss goes to the main store for owner or accountant approval.',
      ),
      if (deliveries.isEmpty)
        empty(
          'No deliveries',
          'New stock deliveries and decisions will appear here.',
        ),
      for (final d in deliveries.reversed)
        panel([
          Row(
            children: [
              Icon(
                d['kind'] == 'damage'
                    ? Icons.warning_amber
                    : Icons.local_shipping_outlined,
                color: green,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  d['kind'] == 'damage'
                      ? 'Damage / loss approval'
                      : 'Stock delivery',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          pair(
            'Product',
            products
                    .where((p) => p['id'] == d['product'])
                    .firstOrNull?['name'] ??
                'Product',
          ),
          pair('Quantity', '${d['qty']}'),
          pair('From', deliveryLocation(d['from'])),
          pair('To', deliveryLocation(d['to'])),
          pair(
            'Status',
            d['resolution_pending'] == true
                ? 'Decision awaiting sync'
                : d['upload_pending'] == true
                ? 'Sending · awaiting sync'
                : '${d['status']}',
          ),
          if ((d['note'] ?? '').isNotEmpty) Text(d['note']),
          if ((d['resolution_note'] ?? '').isNotEmpty)
            Text('Decision: ${d['resolution_note']}'),
          if (d['status'] == 'pending' &&
              d['resolution_pending'] != true &&
              d['upload_pending'] != true &&
              canResolve(d))
            actions([
              action(
                d['kind'] == 'damage'
                    ? 'Approve damage / loss'
                    : 'Accept stock',
                Icons.check_circle_outline,
                () => attempt(() async {
                  if (!await confirm(
                    'Confirm receipt?',
                    d['kind'] == 'damage'
                        ? 'Approve this damage/loss and remove the units from usable stock?'
                        : 'Confirm that you received and checked ${d['qty']} units?',
                  ))
                    return;
                  await shared!.resolveDelivery(d['id'], true, '');
                  toast(
                    'Acceptance saved. Stock updates when the decision syncs.',
                  );
                }),
              ),
              action(
                'Reject',
                Icons.close,
                () => attempt(() async {
                  await showEntry(
                    'Reject delivery',
                    [Field.text('note', 'Reason', required: true)],
                    (v) async {
                      await shared!.resolveDelivery(d['id'], false, v['note']!);
                      return {'success': true};
                    },
                  );
                }),
              ),
            ]),
        ]),
    ],
  );

  Future<void> sendDelivery({bool damage = false}) async {
    if (products.isEmpty) {
      toast('No products are available.');
      return;
    }
    final source = isAgent ? db['member_id'] as String : 'store';
    final targets = <String, String>{
      if (isAgent) 'store': 'Main store',
      for (final a in l.rows(db['recipients'] ?? agents))
        if (a['id'] != source) a['id']: a['name'],
    };
    if (!damage && targets.isEmpty) {
      toast('Create a sales agent before sending stock.');
      return;
    }
    await showEntry(
      damage ? 'Send damage / loss to main store' : 'Send stock',
      [
        Field.select('product', 'Product', {
          for (final p in products) p['id']: p['name'],
        }, products.first['id']),
        Field.number('qty', 'Quantity', '1'),
        if (!isAgent) Field.select('from', 'Send from', locations, source),
        if (!damage) Field.select('to', 'Send to', targets, targets.keys.first),
        Field.text(
          'note',
          damage ? 'Damage / loss reason' : 'Delivery note (optional)',
          required: damage,
        ),
      ],
      (v) => store.post({
        'type': damage ? 'damage' : 'stockmove',
        'product': v['product'],
        'qty': int.tryParse(v['qty']!) ?? 0,
        'from': v['from'] ?? source,
        'location': source,
        'to': damage ? 'store' : v['to'],
        'note': v['note'],
      }),
      description: damage
          ? 'Only the owner or accountant can approve this report. These units are reserved while approval is pending.'
          : 'These units are reserved for delivery. They appear in the recipient’s stock only after acceptance.',
      submit: 'Send for acceptance',
    );
  }

  List<Widget> agentStock() => [
    note(
      'Only stock you have accepted is available for sale. Outgoing deliveries and damage/loss awaiting approval are reserved.',
    ),
    actions([
      action('Accept stock', Icons.move_to_inbox_outlined, deliveryInbox),
      action('Send stock', Icons.local_shipping_outlined, () => sendDelivery()),
      action(
        'Loss / damage',
        Icons.warning_amber,
        () => sendDelivery(damage: true),
      ),
    ]),
    const SizedBox(height: 16),
    TextField(
      decoration: const InputDecoration(
        labelText: 'Search products',
        prefixIcon: Icon(Icons.search),
      ),
      onChanged: (v) => updateView(() => stockQuery = v),
    ),
    const SizedBox(height: 16),
    for (final p in products.where(
      (p) =>
          p['name'].toString().toLowerCase().contains(stockQuery.toLowerCase()),
    ))
      panel([
        Row(
          children: [
            const IconWell(Icons.inventory_2_outlined, size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                p['name'],
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        pair(
          'Available stock',
          '${db['available']?[p['id']] ?? 0} units',
          strong: true,
        ),
        pair('Selling price', fmt(p['price'])),
      ]),
  ];

  Future<void> agentExpense() async {
    await showEntry(
      'Record expense',
      [
        Field.select('category', 'Category', {
          'Transport': 'Transport',
          'Lunch': 'Lunch',
          'Airtime': 'Airtime',
          'Other': 'Other',
        }, 'Transport'),
        Field.text(
          'expense_detail',
          'Specify expense',
          required: true,
          whenKey: 'category',
          whenValue: 'Other',
        ),
        Field.number('amount', 'Amount (MK)', '', money: true),
        Field.text('note', 'Note / Reference (Optional)'),
      ],
      (v) => store.post({
        'type': 'expense',
        'category': v['category'],
        'expense_detail': v['category'] == 'Other' ? v['expense_detail'] : '',
        'amount': l.money(v['amount']!),
        'note': v['note'],
        'account': 'agent:${db['member_id']}',
        'agent': db['member_id'],
      }),
      description:
          'Paid from your held cash. Available: ${fmt(db['held_balance'] ?? 0)}',
    );
  }

  List<Widget> agentMore() => [
    section('Your workspace'),
    action(
      'Reports',
      Icons.assessment_outlined,
      () => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => AgentReportsPage(store: store as SharedBusinessStore),
        ),
      ),
    ),
    action('Send Cash in Hand', Icons.send_outlined, sendCashPage),
    action(
      'My activity & receipts',
      Icons.receipt_long_outlined,
      () => openPage('My activity & receipts', journal),
    ),
    action('Record expense', Icons.payments_outlined, agentExpense),
    action('Stock notifications', Icons.notifications_outlined, deliveryInbox),
  ];
}
