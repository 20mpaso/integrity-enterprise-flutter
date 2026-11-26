import 'ledger.dart' as l;

typedef ReportRow = Map<String, dynamic>;
String reportDay(DateTime time) => time
    .toUtc()
    .add(const Duration(hours: 2))
    .toIso8601String()
    .substring(0, 10);
String reportDate(String? time) =>
    time == null ? '' : reportDay(DateTime.parse(time));
String reportMoney(int n) {
  final fixed = (n.abs() / 100).toStringAsFixed(2).split('.');
  final whole = fixed[0].replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]},',
  );
  return '${n < 0 ? '-' : ''}MK $whole${fixed[1] == '00' ? '' : '.${fixed[1]}'}';
}

class AgentReport {
  final String agent, period, start, end;
  final List<ReportRow> stock, sales, expenses, sent;
  final int salesTotal, expenseTotal, sentTotal, cash, openingCash;
  AgentReport({
    required this.agent,
    required this.period,
    required this.start,
    required this.end,
    required this.stock,
    required this.sales,
    required this.expenses,
    required this.sent,
    required this.salesTotal,
    required this.expenseTotal,
    required this.sentTotal,
    required this.cash,
    required this.openingCash,
  });
  int get openingUnits => stock.fold(0, (a, x) => a + (x['opening'] as int));
  int get closingUnits => stock.fold(0, (a, x) => a + (x['closing'] as int));
  static AgentReport build(ReportRow db, DateTime selected, String period) {
    final dates = reportRange(selected, period),
        start = dates[0],
        end = dates[1];
    bool within(String date) =>
        date.compareTo(start) >= 0 && date.compareTo(end) <= 0;
    final member = db['member_id'];
    final agent =
        l
            .rows(db['agents'] ?? [])
            .where((x) => x['id'] == member)
            .firstOrNull?['name'] ??
        'Sales agent';
    final stock = <String, ReportRow>{},
        sales = <String, ReportRow>{},
        expenses = <String, ReportRow>{};
    String productName(String id) =>
        l
            .rows(db['products'] ?? [])
            .where((x) => x['id'] == id)
            .firstOrNull?['name'] ??
        'Product';
    for (final row in l.rows(db['report_stock'] ?? [])) {
      final date = reportDate(row['at']);
      if (date.compareTo(end) > 0) continue;
      final id = row['product'] as String;
      final s = stock.putIfAbsent(
        id,
        () => {
          'product': id,
          'name': productName(id),
          'opening': 0,
          'received': 0,
          'outgoing': 0,
          'closing': 0,
        },
      );
      final delta = row['delta'] as int;
      s['closing'] += delta;
      if (date.compareTo(start) < 0) {
        s['opening'] += delta;
      } else if (delta > 0) {
        s['received'] += delta;
      } else {
        s['outgoing'] -= delta;
      }
    }
    final sent = <ReportRow>[];
    for (final e in l.rows(db['events'] ?? [])) {
      if (e['pending'] == true) continue;
      final occurrences = <({String date, int sign})>[
        (date: e['date'] ?? '', sign: 1),
      ];
      if (e['voided'] == true) {
        if (e['voidedAt'] == null) continue;
        occurrences.add((date: reportDate(e['voidedAt']), sign: -1));
      }
      for (final occurrence in occurrences) {
        if (!within(occurrence.date)) continue;
        final type = e['type'], sign = occurrence.sign;
        if ((type == 'sale' && e['location'] == member) ||
            (type == 'refund' && e['agent'] == member)) {
          final direction = type == 'refund' ? -sign : sign;
          for (final line in l.rows(e['lines'] ?? [])) {
            final id = line['product'] as String;
            final row = sales.putIfAbsent(
              id,
              () => {
                'name': line['name'] ?? productName(id),
                'qty': 0,
                'gross': 0,
                'discount': 0,
                'total': 0,
              },
            );
            row['qty'] += (line['qty'] as int) * direction;
            row['gross'] +=
                (line['qty'] as int) * (line['price'] as int) * direction;
            row['discount'] += (line['discount'] ?? 0) * direction;
            row['total'] +=
                ((line['qty'] as int) * (line['price'] as int) -
                    (line['discount'] ?? 0)) *
                direction;
          }
        } else if (type == 'expense' && e['agent'] == member) {
          final name =
              e['category'] == 'Other' &&
                  '${e['expense_detail'] ?? ''}'.isNotEmpty
              ? 'Other · ${e['expense_detail']}'
              : '${e['category']}';
          expenses.putIfAbsent(
            name,
            () => {'name': name, 'total': 0},
          )['total'] += (e['amount'] as int) * sign;
        } else if ((type == 'transfer' || type == 'cash_sent') &&
            e['from'] == 'agent:$member') {
          sent.add({
            'name': '${occurrence.date}${sign < 0 ? ' · reversal' : ''}',
            'total': (e['amount'] as int) * sign,
          });
        }
      }
    }
    var cash = 0, openingCash = 0;
    final openingDate = '${db['report_cash_opening_date'] ?? ''}';
    if (openingDate.isNotEmpty && openingDate.compareTo(end) <= 0)
      cash = db['report_cash_opening'] ?? 0;
    if (openingDate.isNotEmpty && openingDate.compareTo(start) < 0)
      openingCash = db['report_cash_opening'] ?? 0;
    for (final row in l.rows(db['report_cash'] ?? [])) {
      final date = reportDate(row['at']), amount = row['delta'] as int;
      if (date.compareTo(end) <= 0) cash += amount;
      if (date.compareTo(start) < 0) openingCash += amount;
    }
    List<ReportRow> ordered(Map<String, ReportRow> rows) =>
        rows.values.toList()
          ..sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
    int total(Iterable<ReportRow> rows) =>
        rows.fold(0, (a, x) => a + (x['total'] as int));
    return AgentReport(
      agent: agent,
      period: period,
      start: start,
      end: end,
      stock: ordered(stock),
      sales: ordered(sales),
      expenses: ordered(expenses),
      sent: sent,
      salesTotal: total(sales.values),
      expenseTotal: total(expenses.values),
      sentTotal: total(sent),
      cash: cash,
      openingCash: openingCash,
    );
  }

  List<({String title, List<List<String>> rows})> sections(String note) => [
    (
      title: 'OPENING STOCK',
      rows: [
        ['Product', 'Units'],
        ...stock.map((x) => ['${x['name']}', '${x['opening']}']),
        ['TOTAL', '$openingUnits'],
      ],
    ),
    (
      title: 'PRODUCT SALES',
      rows: [
        ['Product / net quantity', 'Net amount'],
        ...sales.map(
          (x) => [
            '${x['name']} · ${x['qty']} units${x['discount'] == 0 ? '' : '\nDiscount: ${reportMoney(x['discount'])}'}',
            reportMoney(x['total']),
          ],
        ),
        ['TOTAL SALES', reportMoney(salesTotal)],
      ],
    ),
    (
      title: 'EXPENSES',
      rows: [
        ['Category', 'Amount'],
        ...expenses.map((x) => ['${x['name']}', reportMoney(x['total'])]),
        ['TOTAL EXPENSES', reportMoney(expenseTotal)],
      ],
    ),
    (
      title: 'SENT MONEY',
      rows: [
        ['Date', 'Amount'],
        ...sent.map((x) => ['${x['name']}', reportMoney(x['total'])]),
        ['TOTAL SENT', reportMoney(sentTotal)],
      ],
    ),
    (
      title: 'CASH IN HAND',
      rows: [
        ['Opening cash', reportMoney(openingCash)],
        ['Closing cash in hand', reportMoney(cash)],
      ],
    ),
    (
      title: 'CLOSING STOCK',
      rows: [
        ['Product', 'Units'],
        ...stock.map(
          (x) => [
            '${x['name']}\nReceived: ${x['received']} · Outgoing: ${x['outgoing']}',
            '${x['closing']}',
          ],
        ),
        ['TOTAL', '$closingUnits'],
      ],
    ),
    (
      title: 'NOTE',
      rows: [
        [note.isEmpty ? '—' : note, ''],
      ],
    ),
  ];
}

List<String> reportRange(DateTime selected, String period) {
  var first = DateTime.utc(selected.year, selected.month, selected.day),
      last = DateTime.utc(selected.year, selected.month, selected.day);
  if (period == 'Weekly') {
    first = first.subtract(Duration(days: first.weekday - 1));
    last = first.add(const Duration(days: 6));
  }
  if (period == 'Monthly') {
    first = DateTime.utc(selected.year, selected.month);
    last = DateTime.utc(selected.year, selected.month + 1, 0);
  }
  if (period == 'Yearly') {
    first = DateTime.utc(selected.year);
    last = DateTime.utc(selected.year, 12, 31);
  }
  return [
    first.toIso8601String().substring(0, 10),
    last.toIso8601String().substring(0, 10),
  ];
}

ReportRow reportForAgent(ReportRow db, String member) {
  final account = l
      .rows(db['report_accounts'] ?? [])
      .where((x) => x['code'] == 'agent:$member')
      .firstOrNull;
  return {
    ...db,
    'member_id': member,
    'report_stock': l
        .rows(db['report_stock'] ?? [])
        .where((x) => x['member'] == member)
        .toList(),
    'report_cash': l
        .rows(db['report_cash'] ?? [])
        .where((x) => x['account'] == 'agent:$member')
        .toList(),
    'report_cash_opening': account?['opening'] ?? 0,
    'report_cash_opening_date': account?['date'] ?? '',
  };
}

String reportAgentNote(ReportRow db, String member, String start, String end) =>
    l
        .rows(db['events'] ?? [])
        .where(
          (x) =>
              x['pending'] != true &&
              (x['agent'] == member ||
                  x['location'] == member ||
                  x['from'] == 'agent:$member') &&
              '${x['date']}'.compareTo(start) >= 0 &&
              '${x['date']}'.compareTo(end) <= 0 &&
              '${x['note'] ?? ''}'.trim().isNotEmpty,
        )
        .map((x) => '${x['date']}: ${x['note']}')
        .join('\n');

class ManagerStockReport {
  final List<ReportRow> stock, damage;
  ManagerStockReport(this.stock, this.damage);
  int get opening => stock.fold(0, (v, r) => v + (r['opening'] as int));
  int get closing => stock.fold(0, (v, r) => v + (r['closing'] as int));
  int get value => stock.fold(0, (v, r) => v + (r['value'] as int));
  int get damagedUnits => damage.fold(0, (v, r) => v + (r['qty'] as int));
  int get damageCost => damage.fold(0, (v, r) => v + (r['cost'] as int));
  static ManagerStockReport build(ReportRow db, String start, String end) {
    String name(String id) =>
        l
            .rows(db['products'])
            .where((p) => p['id'] == id)
            .firstOrNull?['name'] ??
        'Product';
    final stock = <String, ReportRow>{}, damage = <String, ReportRow>{};
    for (final x in l.rows(db['report_stock'] ?? [])) {
      final date = reportDate(x['at']);
      if (date.compareTo(end) > 0) continue;
      final id = x['product'] as String;
      final row = stock.putIfAbsent(
        id,
        () => {'name': name(id), 'opening': 0, 'closing': 0, 'value': 0},
      );
      row['closing'] += x['delta'];
      row['value'] += x['cost'] ?? 0;
      if (date.compareTo(start) < 0) row['opening'] += x['delta'];
    }
    for (final e in l.rows(db['events'])) {
      if (e['type'] != 'damage' || e['pending'] == true) continue;
      final occurrences = [
        (date: '${e['date']}', sign: 1),
        if (e['voided'] == true && e['voidedAt'] != null)
          (date: reportDate(e['voidedAt']), sign: -1),
      ];
      if (e['voided'] == true && e['voidedAt'] == null) continue;
      for (final o in occurrences) {
        if (o.date.compareTo(start) < 0 || o.date.compareTo(end) > 0) continue;
        final row = damage.putIfAbsent(
          e['product'],
          () => {'name': name(e['product']), 'qty': 0, 'cost': 0},
        );
        row['qty'] += (e['qty'] as int) * o.sign;
        row['cost'] += (e['cost'] as int) * o.sign;
      }
    }
    return ManagerStockReport(
      stock.values.toList()
        ..sort((a, b) => '${a['name']}'.compareTo('${b['name']}')),
      damage.values.toList()
        ..sort((a, b) => '${a['name']}'.compareTo('${b['name']}')),
    );
  }
}
