import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:integrity_flutter/ledger.dart';

Row setup() {
  final d = initial();
  d['products'] = [
    {'id': 'p1', 'name': 'Ultra 3', 'sku': 'U3', 'price': 5500000, 'low': 2},
    {'id': 'p2', 'name': 'W26', 'sku': 'W26', 'price': 3800000, 'low': 2},
  ];
  d['agents'] = [
    {'id': 'a1', 'name': 'Agent One', 'phone': ''},
  ];
  return d;
}

void main() {
  test('Exact money parser and Malawi dates', () {
    expect(money('123.45'), 12345);
    expect(money('0.01'), 1);
    expect(() => money('1.001'), throwsFormatException);
    expect(() => money('-5'), throwsFormatException);
    expect(day(DateTime.parse('2026-01-01T23:00:00Z')), '2026-01-02');
  });
  test('Opening balances do not count as profit', () {
    final d = setup();
    post(d, {'type': 'capital', 'account': 'cash', 'amount': 10000000});
    post(d, {
      'type': 'opening',
      'product': 'p1',
      'qty': 2,
      'unitCost': 3200000,
    });
    final s = calculate(d);
    expect(s.net, 0);
    expect(s.inventory, 6400000);
    expect(s.balances['cash'], 10000000);
  });
  test('Purchase, agent sale, discount, expense and hand-in reconcile', () {
    final d = setup();
    post(d, {'type': 'capital', 'account': 'cash', 'amount': 100000000});
    post(d, {
      'type': 'purchase',
      'product': 'p1',
      'qty': 2,
      'unitCost': 3200000,
      'account': 'cash',
    });
    post(d, {
      'type': 'stockmove',
      'product': 'p1',
      'from': 'store',
      'to': 'a1',
      'qty': 1,
    });
    post(d, {
      'type': 'sale',
      'location': 'a1',
      'account': 'agent:a1',
      'lines': [
        {'product': 'p1', 'qty': 1, 'price': 5500000, 'discount': 200000},
      ],
    });
    post(d, {
      'type': 'expense',
      'category': 'Transport',
      'account': 'agent:a1',
      'amount': 300000,
    });
    post(d, {
      'type': 'transfer',
      'from': 'agent:a1',
      'to': 'bank',
      'amount': 5000000,
    });
    final s = calculate(d);
    expect(s.balances['agent:a1'], 0);
    expect(s.balances['bank'], 5000000);
    expect(s.balances['cash'], 93600000);
    expect(s.net, 1800000);
    expect(s.inventory, 3200000);
    expect(validate(copy(d)), d);
  });
  test('Weighted costs exhaust exactly including agent stock', () {
    final d = setup();
    post(d, {'type': 'opening', 'product': 'p1', 'qty': 2, 'unitCost': 100});
    post(d, {'type': 'opening', 'product': 'p1', 'qty': 1, 'unitCost': 101});
    post(d, {
      'type': 'stockmove',
      'product': 'p1',
      'qty': 1,
      'from': 'store',
      'to': 'a1',
    });
    post(d, {
      'type': 'sale',
      'location': 'a1',
      'account': 'cash',
      'lines': [
        {'product': 'p1', 'qty': 1, 'price': 150, 'discount': 0},
      ],
    });
    post(d, {
      'type': 'sale',
      'location': 'store',
      'account': 'cash',
      'lines': [
        {'product': 'p1', 'qty': 2, 'price': 150, 'discount': 0},
      ],
    });
    final s = calculate(d);
    expect(s.inventory, 0);
    expect(s.cogs, 301);
    expect(s.net, 149);
  });
  test('Invalid operations never mutate ledger', () {
    final d = setup();
    post(d, {'type': 'opening', 'product': 'p1', 'qty': 1, 'unitCost': 100});
    for (final e in [
      {
        'type': 'sale',
        'location': 'store',
        'account': 'cash',
        'lines': [
          {'product': 'p1', 'qty': 2, 'price': 200, 'discount': 0},
        ],
      },
      {'type': 'expense', 'account': 'cash', 'amount': 1, 'category': 'Rent'},
      {
        'type': 'sale',
        'location': 'store',
        'account': 'cash',
        'lines': [
          {'product': 'p1', 'qty': 1, 'price': 200, 'discount': 201},
        ],
      },
      {
        'type': 'stockmove',
        'product': 'p1',
        'from': 'store',
        'to': 'a1',
        'qty': 1.5,
      },
      {
        'type': 'sale',
        'location': 'store',
        'account': 'agent:a1',
        'lines': [
          {'product': 'p1', 'qty': 1, 'price': 200, 'discount': 0},
        ],
      },
    ]) {
      final before = jsonEncode(d);
      expect(() => post(d, e), throwsFormatException);
      expect(jsonEncode(d), before);
    }
  });
  test('Refund returns original cost and retains receipt names', () {
    final d = setup();
    post(d, {'type': 'opening', 'product': 'p1', 'qty': 2, 'unitCost': 100});
    final sale = post(d, {
      'type': 'sale',
      'location': 'store',
      'account': 'cash',
      'lines': [
        {'product': 'p1', 'qty': 1, 'price': 200, 'discount': 20},
      ],
    });
    d['products'][0]['name'] = 'Renamed';
    d['settings']['name'] = 'Changed business';
    post(d, {
      'type': 'refund',
      'sale': sale['id'],
      'location': 'store',
      'account': 'cash',
      'note': 'Returned',
    });
    expect(calculate(d).net, 0);
    expect(calculate(d).inventory, 200);
    expect(sale['lines'][0]['name'], 'Ultra 3');
    expect(validate(copy(d)), d);
    expect(
      () => post(d, {
        'type': 'refund',
        'sale': sale['id'],
        'location': 'store',
        'account': 'cash',
        'note': 'Again',
      }),
      throwsFormatException,
    );
  });
  test('Damage, withdrawal and undo retain an audit trail', () {
    final d = setup();
    post(d, {'type': 'opening', 'product': 'p1', 'qty': 3, 'unitCost': 100});
    post(d, {
      'type': 'damage',
      'product': 'p1',
      'location': 'store',
      'qty': 1,
      'note': 'Broken',
    });
    expect(calculate(d).net, -100);
    voidLatest(d, 'Wrong quantity');
    expect(calculate(d).inventory, 300);
    expect(d['events'].last['voided'], true);
    expect(validate(copy(d)), d);
    post(d, {'type': 'capital', 'account': 'mpamba', 'amount': 1000});
    post(d, {'type': 'withdrawal', 'account': 'mpamba', 'amount': 200});
    expect(calculate(d).net, 0);
    expect(calculate(d).balances['mpamba'], 800);
  });
  test('Date filtering excludes other periods', () {
    final d = setup();
    post(d, {
      'type': 'opening',
      'product': 'p1',
      'qty': 2,
      'unitCost': 100,
    }, onDate: '2026-01-01');
    post(d, {
      'type': 'sale',
      'location': 'store',
      'account': 'cash',
      'lines': [
        {'product': 'p1', 'qty': 1, 'price': 200, 'discount': 0},
      ],
    }, onDate: '2026-01-02');
    post(d, {
      'type': 'expense',
      'account': 'cash',
      'amount': 30,
      'category': 'Lunch',
    }, onDate: '2026-01-03');
    final r = Period(d, '2026-01-02', '2026-01-02');
    expect(r.metrics['net'], 100);
    expect(r.opening.units, 2);
    expect(r.closing.units, 1);
    expect(Period(d, '2026-01-01', '2026-01-31').metrics['net'], 70);
    expect(validate(copy(d)), d);
  });
  test('Tampered totals and invalid dates are rejected', () {
    final d = setup();
    post(d, {'type': 'opening', 'product': 'p1', 'qty': 1, 'unitCost': 100});
    final sale = post(d, {
      'type': 'sale',
      'location': 'store',
      'account': 'cash',
      'lines': [
        {'product': 'p1', 'qty': 1, 'price': 200, 'discount': 0},
      ],
    });
    final bad = copy(d);
    bad['events'][0]['date'] = '2026-02-30';
    expect(() => validate(bad), throwsFormatException);
    sale['total'] = 1;
    expect(() => validate(d), throwsFormatException);
  });
  test('15 original JavaScript fixture states reconcile in Dart', () {
    final cases =
        jsonDecode(File('test/legacy_fixtures.json').readAsStringSync())
            as List;
    expect(cases.length, 15);
    for (final f in cases) {
      final d = validate(f['db']);
      final s = calculate(d);
      expect(s.metrics(), f['metrics'], reason: f['name']);
      expect(s.balances, f['balances']);
      expect(s.stock, f['stock']);
      expect(s.value, f['value']);
      expect(s.inventory, f['inventory']);
    }
  });
}
