part of 'main.dart';

extension ManagerReports on _WorkspaceState {
  String? get selectedReportAgent => agents.any((x) => x['id'] == reportAgent)
      ? reportAgent
      : agents.firstOrNull?['id'];
  AgentReport? get selectedAgentReport => selectedReportAgent == null
      ? null
      : AgentReport.build(
          reportForAgent(db, selectedReportAgent!),
          selectedDate,
          reportPeriod,
        );
  String get selectedReportNote => selectedReportAgent == null
      ? ''
      : reportAgentNote(db, selectedReportAgent!, range()[0], range()[1]);
  List<Widget> managerReports() {
    final dates = range(), agent = selectedAgentReport;
    return [
      DropdownButtonFormField<String>(
        initialValue: reportPeriod,
        decoration: const InputDecoration(labelText: 'Report period'),
        items: [
          'Daily',
          'Weekly',
          'Monthly',
          'Yearly',
        ].map((x) => DropdownMenuItem(value: x, child: Text(x))).toList(),
        onChanged: (v) => updateView(() => reportPeriod = v!),
      ),
      const SizedBox(height: 12),
      actions([
        action('${dates[0]} — ${dates[1]}', Icons.calendar_today, () async {
          final d = await pickDate(selectedDate);
          if (d != null) updateView(() => selectedDate = d);
        }),
        action(
          'Print / PDF',
          Icons.print_outlined,
          () => attempt(() async {
            final pages = await ReportDesign.render(
              AgentReport.build(db, selectedDate, reportPeriod),
              business: db['settings']['name'],
              title: '${reportPeriod.toUpperCase()} BUSINESS REPORT',
              subject: 'Business summary',
              sections: managerSections(),
            );
            if (agent != null)
              pages.addAll(
                await ReportDesign.render(
                  agent,
                  business: db['settings']['name'],
                  note: selectedReportNote,
                ),
              );
            await DeviceFiles.printReceipt('Business report', pages);
          }),
        ),
        action('CSV', Icons.download_outlined, () => attempt(exportReport)),
      ]),
      ReportArtwork(
        report: AgentReport.build(db, selectedDate, reportPeriod),
        business: db['settings']['name'],
        title: '${reportPeriod.toUpperCase()} BUSINESS REPORT',
        subject: 'Business summary',
        sections: managerSections(),
      ),
      section('Agent summary'),
      if (agents.isEmpty)
        note('No sales agents have been created.')
      else ...[
        DropdownButtonFormField<String>(
          key: ValueKey(selectedReportAgent),
          initialValue: selectedReportAgent,
          decoration: const InputDecoration(labelText: 'Sales agent'),
          items: agents
              .map(
                (a) => DropdownMenuItem<String>(
                  value: a['id'],
                  child: Text(a['name']),
                ),
              )
              .toList(),
          onChanged: (v) => updateView(() => reportAgent = v),
        ),
        if (agent != null) ...[
          const SizedBox(height: 16),
          ReportArtwork(
            report: agent,
            business: db['settings']['name'],
            sections: agent.sections(selectedReportNote),
          ),
        ],
      ],
    ];
  }

  List<({String title, List<List<String>> rows})> managerSections() {
    final d = range(),
        r = l.Period(db, d[0], d[1]),
        m = r.metrics,
        stock = ManagerStockReport.build(db, d[0], d[1]);
    final cats = <String, int>{};
    for (final e in r.events.where((e) => e['type'] == 'expense')) {
      final name =
          e['category'] == 'Other' && '${e['expense_detail'] ?? ''}'.isNotEmpty
          ? 'Other · ${e['expense_detail']}'
          : '${e['category']}';
      cats[name] = (cats[name] ?? 0) + (e['amount'] as int);
    }
    return [
      (
        title: 'PROFIT & LOSS',
        rows: [
          for (final e in {
            'Net sales': 'revenue',
            'Cost of goods sold': 'cogs',
            'Gross profit': 'gross',
            'Operating expenses': 'expenses',
            'Stock losses': 'damage',
            'TOTAL NET PROFIT': 'net',
          }.entries)
            [e.key, fmt(m[e.value])],
          ['Paid merchandise purchases', fmt(m['purchases'])],
          ['Net units sold', '${m['qtySold']}'],
        ],
      ),
      (
        title: 'OPENING STOCK',
        rows: [
          ['Product', 'Units'],
          for (final x in stock.stock) ['${x['name']}', '${x['opening']}'],
          [
            'TOTAL',
            '${db['report_stock'] == null ? r.opening.units : stock.opening}',
          ],
        ],
      ),
      (
        title: 'DAMAGE SUMMARY',
        rows: [
          for (final x in stock.damage)
            ['${x['name']} · ${x['qty']} units', fmt(x['cost'])],
          ['TOTAL DAMAGED / LOST', '${stock.damagedUnits} units'],
          ['TOTAL STOCK LOSS', fmt(stock.damageCost)],
        ],
      ),
      (
        title: 'EXPENSES',
        rows: [
          ['Category', 'Amount'],
          for (final x in cats.entries) [x.key, fmt(x.value)],
          ['TOTAL EXPENSES', fmt(m['expenses'])],
        ],
      ),
      (
        title: 'CLOSING ACCOUNTS',
        rows: [
          for (final e in r.closing.balances.entries)
            [l.accountName(db, e.key), fmt(e.value)],
        ],
      ),
      (
        title: 'CLOSING STOCK',
        rows: [
          ['Product', 'Units'],
          for (final x in stock.stock) ['${x['name']}', '${x['closing']}'],
          [
            'TOTAL',
            '${db['report_stock'] == null ? r.closing.units : stock.closing}',
          ],
          [
            'Inventory value',
            fmt(db['report_stock'] == null ? r.closing.inventory : stock.value),
          ],
        ],
      ),
    ];
  }

  List<List<dynamic>> managerReportRows() {
    final d = range(),
        r = l.Period(db, d[0], d[1]),
        stock = ManagerStockReport.build(db, d[0], d[1]),
        agent = selectedAgentReport;
    return [
      [db['settings']['name'], '$reportPeriod: ${d[0]} to ${d[1]}'],
      ['Profit & loss', 'MWK'],
      for (final e in {
        'Net sales': 'revenue',
        'Cost of goods sold': 'cogs',
        'Gross profit': 'gross',
        'Operating expenses': 'expenses',
        'Stock losses': 'damage',
        'Net profit': 'net',
      }.entries)
        [e.key, r.metrics[e.value] / 100],
      [],
      ['Stock summary', 'Opening units', 'Closing units', 'Closing value MWK'],
      ...stock.stock.map(
        (x) => [x['name'], x['opening'], x['closing'], x['value'] / 100],
      ),
      [
        'TOTAL',
        db['report_stock'] == null ? r.opening.units : stock.opening,
        db['report_stock'] == null ? r.closing.units : stock.closing,
        (db['report_stock'] == null ? r.closing.inventory : stock.value) / 100,
      ],
      [],
      ['Damage summary', 'Units', 'Cost MWK'],
      ...stock.damage.map((x) => [x['name'], x['qty'], x['cost'] / 100]),
      ['TOTAL', stock.damagedUnits, stock.damageCost / 100],
      [],
      ['Closing accounts', 'Balance MWK'],
      ...r.closing.balances.entries.map(
        (e) => [l.accountName(db, e.key), e.value / 100],
      ),
      if (agent != null) ...[
        [],
        ['Agent summary', agent.agent],
        for (final block in agent.sections(selectedReportNote)) ...[
          [],
          [block.title],
          ...block.rows,
        ],
      ],
    ];
  }
}
