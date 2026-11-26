import 'dart:convert';

typedef Row = Map<String, dynamic>;
Row copy(Row r) => jsonDecode(jsonEncode(r)) as Row;
List<Row> rows(dynamic x) => (x as List).cast<Row>();
int sum(Iterable<dynamic> xs, int Function(dynamic) f) =>
    xs.fold(0, (a, x) => a + f(x));
void check(bool ok, String message) {
  if (!ok) throw FormatException(message);
}

void integer(dynamic n, [int min = 0]) => check(
  n is int && n >= min && n <= 1000000000000,
  'Enter a valid whole quantity or non-negative amount.',
);
int money(String text) {
  final s = text.trim();
  check(
    RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(s),
    'Enter an amount with at most two decimal places.',
  );
  final p = s.split('.');
  final n =
      int.parse(p[0]) * 100 +
      (p.length == 2 ? int.parse(p[1].padRight(2, '0')) : 0);
  integer(n);
  return n;
}

String day([DateTime? now]) => (now ?? DateTime.now())
    .toUtc()
    .add(const Duration(hours: 2))
    .toIso8601String()
    .substring(0, 10);
String previous(String d) =>
    DateTime.parse('${d}T12:00:00Z')
        .subtract(const Duration(days: 1))
        .toIso8601String()
        .substring(0, 10);
const accounts = ['cash', 'bank', 'airtel', 'mpamba'];
const labels = {
  'cash': 'Cash',
  'bank': 'Bank',
  'airtel': 'AirtelMoney',
  'mpamba': 'Mpamba',
};
const typeNames = {
  'capital': 'Capital / opening money',
  'withdrawal': 'Owner withdrawal',
  'opening': 'Existing stock',
  'purchase': 'Merchandise purchase',
  'sale': 'Sale',
  'refund': 'Sales refund',
  'expense': 'Operating expense',
  'transfer': 'Money transfer',
  'cash_sent': 'Cash sent for receipt',
  'cash_received': 'Cash received',
  'stockmove': 'Stock movement',
  'damage': 'Damaged / lost stock',
  'delivery_sent': 'Stock sent · awaiting acceptance',
  'damage_sent': 'Damage/loss · awaiting approval',
  'delivery_rejected': 'Delivery rejected',
};
Row initial() => {
  'version': 1,
  'seq': 0,
  'settings': {
    'name': 'Integrity Enterprise',
    'phone': '',
    'address': '',
    'footer': 'Thank you for choosing Integrity Enterprise.',
  },
  'products': <Row>[],
  'agents': <Row>[],
  'events': <Row>[],
};
List<String> accountIds(Row db) => [
  ...accounts,
  ...rows(db['agents']).map((a) => 'agent:${a['id']}'),
];
String accountName(Row db, String id) {
  if (id == 'in_transit') return 'Cash awaiting receipt';
  if (labels.containsKey(id)) return labels[id]!;
  for (final a in rows(db['agents'])) {
    if (id == 'agent:${a['id']}') return '${a['name']} · held money';
  }
  return id;
}

String locationName(Row db, String id) {
  if (id == 'store') return 'Main store';
  for (final a in rows(db['agents'])) {
    if (a['id'] == id) return a['name'];
  }
  return id;
}

class Snapshot {
  final balances = <String, int>{};
  final stock = <String, Map<String, int>>{};
  final value = <String, int>{};
  int revenue = 0,
      cogs = 0,
      expenses = 0,
      damage = 0,
      purchases = 0,
      qtySold = 0;
  int get units =>
      sum(stock.values, (m) => sum((m as Map).values, (n) => n as int));
  int get inventory => sum(value.values, (n) => n as int);
  int get gross => revenue - cogs;
  int get net => gross - expenses - damage;
  int quantity(String p) => sum(stock[p]!.values, (n) => n as int);
  int allocate(String p, int q) {
    final total = quantity(p);
    return q == total ? value[p]! : (value[p]! * q / total).round();
  }

  Row metrics() => {
    'revenue': revenue,
    'cogs': cogs,
    'expenses': expenses,
    'damage': damage,
    'purchases': purchases,
    'qtySold': qtySold,
    'gross': gross,
    'net': net,
  };
}

Snapshot calculate(Row db, [String until = '9999-99-99']) {
  final s = Snapshot();
  if (db['role'] == 'sales_agent') {
    final member = db['member_id'];
    s.balances['agent:$member'] = db['held_balance'] ?? 0;
    s.balances['cash'] = db['held_balance'] ?? 0;
    for (final p in rows(db['products'])) {
      final q = (db['available']?[p['id']] ?? 0) as int;
      s.stock[p['id']] = {member as String: q};
      s.value[p['id']] = q * (p['price'] as int);
    }
    for (final e in rows(db['events'])) {
      if (e['voided'] == true || (e['date'] as String).compareTo(until) > 0)
        continue;
      if (e['type'] == 'expense') s.expenses += e['amount'] as int;
      if (e['type'] == 'sale' || e['type'] == 'refund') {
        final direction = e['type'] == 'sale' ? 1 : -1;
        s.revenue += direction * (e['total'] as int);
        s.qtySold += direction * sum(rows(e['lines']), (x) => x['qty'] as int);
      }
    }
    return s;
  }
  for (final a in accountIds(db)) {
    s.balances[a] = 0;
  }
  for (final p in rows(db['products'])) {
    s.stock[p['id']] = {
      'store': 0,
      for (final a in rows(db['agents'])) a['id'] as String: 0,
    };
    s.value[p['id']] = 0;
  }
  for (final e in rows(db['events']).where(
    (e) => e['voided'] != true && (e['date'] as String).compareTo(until) <= 0,
  )) {
    applyEvent(s, e);
  }
  return s;
}

void applyEvent(Snapshot s, Row e) {
  void bal(String a, int n) => s.balances[a] = (s.balances[a] ?? 0) + n;
  void stock(String p, String l, int n) =>
      s.stock[p]![l] = (s.stock[p]![l] ?? 0) + n;
  switch (e['type']) {
    case 'capital':
      bal(e['account'], e['amount']);
      break;
    case 'withdrawal':
      bal(e['account'], -(e['amount'] as int));
      break;
    case 'opening':
    case 'purchase':
      stock(e['product'], 'store', e['qty']);
      s.value[e['product']] = s.value[e['product']]! + (e['total'] as int);
      if (e['type'] == 'purchase') {
        bal(e['account'], -(e['total'] as int));
        s.purchases += e['total'] as int;
      }
      break;
    case 'sale':
    case 'refund':
      final sign = e['type'] == 'sale' ? 1 : -1;
      for (final x in rows(e['lines'])) {
        stock(x['product'], e['location'], -sign * (x['qty'] as int));
        s.value[x['product']] =
            s.value[x['product']]! - sign * (x['cost'] as int);
      }
      bal(e['account'], sign * (e['total'] as int));
      s.revenue += sign * (e['total'] as int);
      s.cogs += sign * sum(e['lines'], (x) => x['cost'] as int);
      s.qtySold += sign * sum(e['lines'], (x) => x['qty'] as int);
      break;
    case 'expense':
      bal(e['account'], -(e['amount'] as int));
      s.expenses += e['amount'] as int;
      break;
    case 'cash_sent':
    case 'cash_received':
    case 'transfer':
      bal(e['from'], -(e['amount'] as int));
      bal(e['to'], e['amount']);
      break;
    case 'stockmove':
      stock(e['product'], e['from'], -(e['qty'] as int));
      stock(e['product'], e['to'], e['qty']);
      break;
    case 'damage':
      stock(e['product'], e['location'], -(e['qty'] as int));
      s.value[e['product']] = s.value[e['product']]! - (e['cost'] as int);
      s.damage += e['cost'] as int;
      break;
  }
}

Row post(Row db, Row input, {String? onDate, Snapshot? snapshot}) {
  final d = copy(input), s = snapshot ?? calculate(db), ids = accountIds(db);
  void ac(dynamic id) => check(ids.contains(id), 'Choose an account.');
  void loc(dynamic id) => check(
    id == 'store' || rows(db['agents']).any((a) => a['id'] == id),
    'Choose a stock location.',
  );
  void prod(dynamic id) => check(
    rows(db['products']).any((p) => p['id'] == id),
    'Choose a product.',
  );
  void enough(dynamic a, int v) {
    ac(a);
    check(
      s.balances[a]! >= v,
      'Insufficient funds in ${accountName(db, a)}. Add opening money or transfer funds first.',
    );
  }

  void enoughStock(dynamic p, dynamic locId, dynamic q) {
    prod(p);
    loc(locId);
    integer(q, 1);
    check(
      (s.stock[p]![locId] ?? 0) >= q,
      'Not enough stock at ${locationName(db, locId)}.',
    );
  }

  switch (d['type']) {
    case 'capital':
    case 'withdrawal':
      ac(d['account']);
      integer(d['amount'], 1);
      if (d['type'] == 'withdrawal') enough(d['account'], d['amount']);
      break;
    case 'opening':
    case 'purchase':
      prod(d['product']);
      integer(d['qty'], 1);
      integer(d['unitCost']);
      d['total'] = (d['qty'] as int) * (d['unitCost'] as int);
      integer(d['total']);
      if (d['type'] == 'purchase') enough(d['account'], d['total']);
      break;
    case 'sale':
      ac(d['account']);
      loc(d['location']);
      check(
        d['lines'] is List && (d['lines'] as List).isNotEmpty,
        'Add at least one product.',
      );
      final lines = rows(d['lines']);
      check(
        lines.map((x) => x['product']).toSet().length == lines.length,
        'Combine repeated products into one line.',
      );
      if ((d['account'] as String).startsWith('agent:'))
        check(
          d['account'] == 'agent:${d['location']}',
          'Held money must belong to the selling agent.',
        );
      for (final x in lines) {
        enoughStock(x['product'], d['location'], x['qty']);
        integer(x['price']);
        integer(x['discount']);
        final subtotal = (x['qty'] as int) * (x['price'] as int);
        integer(subtotal);
        check(
          x['discount'] <= subtotal,
          'Discount cannot exceed the line amount.',
        );
        x['cost'] = s.allocate(x['product'], x['qty']);
        x['name'] = rows(db['products'])
            .firstWhere((p) => p['id'] == x['product'])['name'];
        x['total'] = subtotal - (x['discount'] as int);
      }
      d['total'] = sum(lines, (x) => x['total'] as int);
      integer(d['total'], 1);
      d['receipt'] =
          'IE-${((db['seq'] as int) + 1).toString().padLeft(6, '0')}';
      d['business'] = copy(db['settings']);
      break;
    case 'refund':
      final found = rows(db['events']).where(
        (e) =>
            e['id'] == d['sale'] && e['type'] == 'sale' && e['voided'] != true,
      );
      check(found.isNotEmpty, 'Sale not found.');
      final sale = found.first;
      check(
        !rows(db['events']).any(
          (e) =>
              e['type'] == 'refund' &&
              e['sale'] == d['sale'] &&
              e['voided'] != true,
        ),
        'This sale has already been refunded.',
      );
      loc(d['location']);
      enough(d['account'], sale['total']);
      d['total'] = sale['total'];
      d['lines'] = jsonDecode(jsonEncode(sale['lines']));
      d['originalReceipt'] = sale['receipt'];
      d['agent'] = sale['location'];
      check(
        (d['note'] ?? '').toString().trim().isNotEmpty,
        'Enter the refund reason.',
      );
      break;
    case 'expense':
      ac(d['account']);
      integer(d['amount'], 1);
      enough(d['account'], d['amount']);
      check(
        (d['category'] ?? '').toString().trim().isNotEmpty,
        'Choose an expense category.',
      );
      check(
        d['agent'] == null ||
            d['agent'] == '' ||
            rows(db['agents']).any((a) => a['id'] == d['agent']),
        'Choose a valid agent.',
      );
      break;
    case 'transfer':
      integer(d['amount'], 1);
      ac(d['to']);
      check(d['from'] != d['to'], 'Choose different accounts.');
      enough(d['from'], d['amount']);
      break;
    case 'stockmove':
      loc(d['to']);
      check(d['from'] != d['to'], 'Choose different stock locations.');
      enoughStock(d['product'], d['from'], d['qty']);
      break;
    case 'damage':
      enoughStock(d['product'], d['location'], d['qty']);
      d['cost'] = s.allocate(d['product'], d['qty']);
      check(
        (d['note'] ?? '').toString().trim().isNotEmpty,
        'Enter a damage or loss reason.',
      );
      break;
    default:
      throw const FormatException('Unknown transaction.');
  }
  final date = onDate ?? day();
  check(
    rows(db['events']).isEmpty ||
        date.compareTo(rows(db['events']).last['date']) >= 0,
    'Your device date is earlier than the latest record. Correct the device date.',
  );
  d['id'] = 'e${(db['seq'] as int) + 1}';
  d['date'] = date;
  d['at'] = DateTime.now().toUtc().toIso8601String();
  db['seq'] = (db['seq'] as int) + 1;
  (db['events'] as List).add(d);
  return d;
}

class Period {
  final Snapshot opening, closing;
  final List<Row> events;
  Period(Row db, String from, String to)
    : opening = calculate(db, previous(from)),
      closing = calculate(db, to),
      events = rows(db['events'])
          .where(
            (e) =>
                e['voided'] != true &&
                (e['date'] as String).compareTo(from) >= 0 &&
                (e['date'] as String).compareTo(to) <= 0,
          )
          .toList();
  Row get metrics {
    final a = opening.metrics(), b = closing.metrics();
    return {for (final k in b.keys) k: (b[k] as int) - (a[k] as int)};
  }
}

void voidLatest(Row db, String reason) {
  check(reason.trim().isNotEmpty, 'Enter a reason.');
  final active = rows(db['events']).where((e) => e['voided'] != true);
  check(active.isNotEmpty, 'There are no entries to correct.');
  final e = active.last;
  check(
    !['cash_sent', 'cash_received'].contains(e['type']),
    'Cash submissions and receipts are permanent records.',
  );
  e['voided'] = true;
  e['voidReason'] = reason.trim();
  e['voidedAt'] = DateTime.now().toUtc().toIso8601String();
}

bool validDate(dynamic d) {
  if (d is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(d)) return false;
  final x = DateTime.tryParse(d);
  return x != null && x.toIso8601String().startsWith(d);
}

Row validate(dynamic raw) {
  check(
    raw is Map<String, dynamic> &&
        raw['version'] == 1 &&
        raw['settings'] is Map &&
        raw['products'] is List &&
        raw['agents'] is List &&
        raw['events'] is List,
    'This is not an Integrity Enterprise v1 backup.',
  );
  final db = raw as Row;
  check(
    rows(db['products']).length <= 10000 &&
        rows(db['agents']).length <= 10000 &&
        rows(db['events']).length <= 100000,
    'Backup is too large.',
  );
  check(
    db['settings']['name'] is String &&
        (db['settings']['name'] as String).trim().isNotEmpty,
    'Business name is missing.',
  );
  for (final k in ['phone', 'address', 'footer']) {
    check(
      db['settings'][k] == null || db['settings'][k] is String,
      'Invalid business details.',
    );
  }
  final products = <String>{}, agents = <String>{};
  for (final p in rows(db['products'])) {
    check(
      p['id'] is String &&
          RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(p['id']) &&
          products.add(p['id']) &&
          p['name'] is String &&
          (p['name'] as String).trim().isNotEmpty,
      'Invalid product data.',
    );
    integer(p['price']);
    integer(p['low']);
  }
  for (final a in rows(db['agents'])) {
    check(
      a['id'] is String &&
          a['id'] != 'store' &&
          RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(a['id']) &&
          agents.add(a['id']) &&
          a['name'] is String &&
          (a['name'] as String).trim().isNotEmpty,
      'Invalid agent data.',
    );
  }
  integer(db['seq']);
  int lastId = 0;
  String last = '0000-00-00';
  final test = copy(db);
  test['events'] = <Row>[];
  test['seq'] = 0;
  final state = calculate(test);
  for (final e in rows(db['events'])) {
    check(
      e['id'] is String &&
          RegExp(r'^e\d+$').hasMatch(e['id']) &&
          validDate(e['date']) &&
          (e['date'] as String).compareTo(last) >= 0,
      'Invalid ledger order.',
    );
    final id = int.parse((e['id'] as String).substring(1));
    check(id > lastId && id <= db['seq'], 'Invalid ledger sequence.');
    lastId = id;
    last = e['date'];
    check(typeNames.containsKey(e['type']), 'Unknown ledger entry.');
    check(e['voided'] == null || e['voided'] is bool, 'Invalid entry status.');
    if (e['voided'] == true) {
      check(
        (e['voidReason'] ?? '').toString().trim().isNotEmpty,
        'Missing correction reason.',
      );
      (test['events'] as List).add(copy(e));
      continue;
    }
    test['seq'] = id - 1;
    final clone = post(test, e, onDate: e['date'], snapshot: state);
    for (final k in ['total', 'cost', 'receipt', 'originalReceipt', 'agent']) {
      if (clone.containsKey(k))
        check(clone[k] == e[k], 'Backup values do not reconcile.');
    }
    if (clone['lines'] != null) {
      final lines = rows(e['lines']);
      check(
        lines.length == rows(clone['lines']).length,
        'Invalid receipt lines.',
      );
      for (int i = 0; i < lines.length; i++) {
        final x = lines[i], c = clone['lines'][i];
        for (final k in [
          'product',
          'qty',
          'price',
          'discount',
          'cost',
          'total',
        ]) {
          check(x[k] == c[k], 'Backup line values do not reconcile.');
        }
        check(x['name'] is String, 'Invalid product snapshot.');
      }
    }
    if (e['type'] == 'sale' && e['business'] != null)
      check(
        e['business'] is Map && e['business']['name'] is String,
        'Invalid receipt business details.',
      );
    (test['events'] as List)[(test['events'] as List).length - 1] = copy(e);
    applyEvent(state, e);
  }
  check(
    state.balances.values.every((v) => v >= 0) &&
        state.stock.values.every((m) => m.values.every((v) => v >= 0)) &&
        state.value.values.every((v) => v >= 0),
    'Backup balances are invalid.',
  );
  return db;
}

Row agentSummary(Row db, String id, String from, String to) {
  final r = Period(db, from, to), ev = r.events;
  final sales = ev.where((e) => e['type'] == 'sale' && e['location'] == id),
      refunds = ev.where((e) => e['type'] == 'refund' && e['agent'] == id);
  int units(Snapshot s) =>
      sum(s.stock.values, (x) => (x as Map)[id] as int? ?? 0);
  return {
    'opening': units(r.opening),
    'closing': units(r.closing),
    'sales':
        sum(sales, (e) => e['total'] as int) -
        sum(refunds, (e) => e['total'] as int),
    'sold':
        sum(sales, (e) => sum(e['lines'], (x) => x['qty'] as int)) -
        sum(refunds, (e) => sum(e['lines'], (x) => x['qty'] as int)),
    'grossSold': sum(sales, (e) => sum(e['lines'], (x) => x['qty'] as int)),
    'customerReturns': sum(
      ev.where((e) => e['type'] == 'refund' && e['location'] == id),
      (e) => sum(e['lines'], (x) => x['qty'] as int),
    ),
    'issued': sum(
      ev.where((e) => e['type'] == 'stockmove' && e['to'] == id),
      (e) => e['qty'] as int,
    ),
    'returned': sum(
      ev.where((e) => e['type'] == 'stockmove' && e['from'] == id),
      (e) => e['qty'] as int,
    ),
    'damage': sum(
      ev.where((e) => e['type'] == 'damage' && e['location'] == id),
      (e) => e['qty'] as int,
    ),
    'handed': sum(
      ev.where((e) => e['type'] == 'transfer' && e['from'] == 'agent:$id'),
      (e) => e['amount'] as int,
    ),
    'expenses': sum(
      ev.where(
        (e) =>
            e['type'] == 'expense' &&
            (e['agent'] == id || e['account'] == 'agent:$id'),
      ),
      (e) => e['amount'] as int,
    ),
    'held': r.closing.balances['agent:$id'] ?? 0,
  };
}
