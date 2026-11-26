import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr/qr.dart';

import 'ledger.dart' as l;

/// The same PNG bytes are displayed, printed and handed to WhatsApp.
class ReceiptDesign {
  static const width = 1055;
  static const dark = Color(0xff00550d), light = Color(0xffe3f0d5);
  static final _cache = <String, Future<List<Uint8List>>>{};
  static String qrPayload(l.Row e) => 'IE|${e['id']}|${e['receipt']}';
  static String money(dynamic value) {
    final cents = (value as num).round();
    final parts = (cents / 100).toStringAsFixed(2).split('.');
    final whole = parts[0].replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
      (m) => '${m[1]},',
    );
    return 'K$whole${parts[1] == '00' ? '' : '.${parts[1]}'}';
  }

  static String savedTime(l.Row e) {
    final parsed = DateTime.tryParse('${e['recorded_at'] ?? e['at'] ?? ''}');
    if (parsed == null) return '${e['date'] ?? ''}';
    final d = parsed.toUtc().add(const Duration(hours: 2));
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year}\n${two(d.hour)}:${two(d.minute)}:${two(d.second)} CAT';
  }

  static String payment(l.Row e) => switch (e['account']) {
    'bank' => 'BANK',
    'airtel' => 'AIRTEL MONEY',
    'mpamba' => 'MPAMBA',
    _ => 'CASH',
  };
  static Future<List<Uint8List>> render(l.Row event) {
    final e = l.copy(event), key = jsonEncode(e);
    if (_cache.length >= 4 && !_cache.containsKey(key))
      _cache.remove(_cache.keys.first);
    return _cache.putIfAbsent(
      key,
      () => _render(e).catchError((Object error, StackTrace stack) {
        _cache.remove(key);
        Error.throwWithStackTrace(error, stack);
      }),
    );
  }

  static TextPainter textPainter(
    String value,
    double size,
    double max, {
    bool bold = false,
    Color color = Colors.black,
    TextAlign align = TextAlign.left,
  }) => TextPainter(
    text: TextSpan(
      text: value,
      style: TextStyle(
        fontFamily: 'Roboto',
        fontSize: size,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        color: color,
        height: 1.15,
      ),
    ),
    textDirection: TextDirection.ltr,
    textAlign: align,
  )..layout(minWidth: max, maxWidth: max);
  static Future<List<Uint8List>> _render(l.Row e) async {
    final data = await rootBundle.load('assets/receipt-reference.png');
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final reference = (await codec.getNextFrame()).image;
    codec.dispose();
    final lines = l.rows(e['lines']);
    final groups = <List<l.Row>>[];
    // Bounded pages keep long receipts readable and Android memory use predictable.
    var group = <l.Row>[];
    double used = 0;
    for (final line in lines) {
      final h = math.max(
        65.0,
        textPainter('${line['name']}', 29, 380).height +
            26 +
            (line['discount'] != 0 ? 26 : 0),
      );
      if (group.isNotEmpty && (used + h > 500 || group.length == 6)) {
        groups.add(group);
        group = [];
        used = 0;
      }
      group.add(line);
      used += h;
    }
    if (group.isNotEmpty) groups.add(group);
    if (groups.isEmpty) groups.add([]);
    final output = <Uint8List>[];
    for (var page = 0; page < groups.length; page++) {
      final recorder = ui.PictureRecorder();
      // Use one dedicated recorder per page.
      final c = Canvas(recorder);
      void text(
        String v,
        double x,
        double y,
        double w, {
        double size = 30,
        bool bold = false,
        Color color = Colors.black,
        TextAlign align = TextAlign.left,
      }) {
        if (RegExp(r'^K[0-9]').hasMatch(v) || v.startsWith('IE-')) {
          while (size > 9 &&
              textPainter(v, size, w, bold: bold).height > size * 1.3) {
            size -= 1;
          }
        }
        textPainter(
          v,
          size,
          w,
          bold: bold,
          color: color,
          align: align,
        ).paint(c, Offset(x, y));
      }

      void box(
        Rect r,
        Color color, {
        double radius = 0,
        bool gradient = false,
      }) {
        final p = Paint()..color = color;
        if (gradient)
          p.shader = ui.Gradient.linear(r.topLeft, r.bottomRight, [
            const Color(0xff007116),
            const Color(0xff003b0a),
          ]);
        c.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(radius)), p);
      }

      void slice(Rect src, Rect dst) {
        c.drawImageRect(
          reference,
          src,
          dst,
          Paint()..filterQuality = FilterQuality.high,
        );
      }

      double rowHeight(l.Row x) => math.max(
        65.0,
        textPainter('${x['name']}', 29, 380).height +
            26 +
            (x['discount'] != 0 ? 26 : 0),
      );
      final rowsHeight = groups[page].fold<double>(
        0,
        (a, x) => a + rowHeight(x),
      );
      final customer = '${e['customer'] ?? ''}';
      final detail = [
        if ('${e['meeting_place'] ?? ''}'.isNotEmpty) '${e['meeting_place']}',
        if ('${e['phone'] ?? ''}'.isNotEmpty)
          formatReceiptPhone('${e['phone']}'),
        if ('${e['transaction_location_name'] ?? ''}'.isNotEmpty)
          '${e['transaction_location_name']}',
      ].join(', ');
      final customerHeight = math.max(
        110.0,
        textPainter(
              customer,
              30,
              725,
              bold: true,
              align: TextAlign.center,
            ).height +
            textPainter(detail, 27, 725, align: TextAlign.center).height +
            52,
      );
      final tableTop = 530 + customerHeight + 14;
      final totalTop = tableTop + 65 + rowsHeight;
      final notes = '${e['note'] ?? ''}'.trim();
      final noteHeight = notes.isEmpty
          ? 0.0
          : textPainter('Note: $notes', 25, 940).height + 20;
      final paymentTop = totalTop + 85;
      final policyTop = paymentTop + 100 + noteHeight;
      final footerTop = policyTop + 84;
      final height = (footerTop + 355).ceil();
      c.drawRect(
        Rect.fromLTWH(0, 0, 1055, height.toDouble()),
        Paint()..color = Colors.white,
      );
      slice(
        const Rect.fromLTWH(0, 0, 1055, 382),
        const Rect.fromLTWH(0, 0, 1055, 382),
      );
      box(
        const Rect.fromLTWH(21, 396, 1013, 102),
        const Color(0xffe9eee6),
        radius: 25,
      );
      slice(
        const Rect.fromLTWH(89, 401, 78, 78),
        const Rect.fromLTWH(89, 406, 78, 78),
      );
      slice(
        const Rect.fromLTWH(579, 401, 78, 78),
        const Rect.fromLTWH(579, 406, 78, 78),
      );
      text('Date & time:', 201, 403, 310, size: 28, bold: true);
      text(savedTime(e), 201, 437, 315, size: 25);
      c.drawLine(
        const Offset(524, 405),
        const Offset(524, 488),
        Paint()
          ..color = dark
          ..strokeWidth = 1.5,
      );
      text('Receipt No:', 704, 407, 302, size: 30, bold: true);
      text('${e['receipt']}', 704, 448, 302, size: 28);
      box(Rect.fromLTWH(155, 520, 745, customerHeight), light, radius: 24);
      box(
        const Rect.fromLTWH(340, 505, 375, 41),
        const Color(0xff278b00),
        radius: 12,
      );
      text(
        'Customer Details',
        350,
        507,
        355,
        size: 29,
        bold: true,
        color: Colors.white,
        align: TextAlign.center,
      );
      text(
        customer,
        165,
        552,
        725,
        size: 30,
        bold: true,
        align: TextAlign.center,
      );
      final customerTextHeight = customer.isEmpty
          ? 10.0
          : textPainter(
              customer,
              30,
              725,
              bold: true,
              align: TextAlign.center,
            ).height;
      text(
        detail,
        165,
        554 + customerTextHeight + 6,
        725,
        size: 27,
        align: TextAlign.center,
      );
      final bounds = [30.0, 465.0, 690.0, 817.0, 1028.0];
      box(
        Rect.fromLTWH(30, tableTop, 998, 65),
        dark,
        radius: 10,
        gradient: true,
      );
      for (var i = 0; i < 4; i++)
        text(
          ['Item & Description', 'Unit Price', 'Qty', 'Amount'][i],
          bounds[i] + 15,
          tableTop + 17,
          bounds[i + 1] - bounds[i] - 30,
          size: 28,
          bold: true,
          color: Colors.white,
          align: i == 0 ? TextAlign.left : TextAlign.center,
        );
      var y = tableTop + 65;
      for (final line in groups[page]) {
        final h = rowHeight(line);
        box(Rect.fromLTWH(30, y, 998, h), Colors.white);
        c.drawRect(
          Rect.fromLTWH(30, y, 998, h),
          Paint()
            ..color = dark
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1,
        );
        text('${line['name']}', 55, y + 13, 380, size: 29);
        if (line['discount'] != 0)
          text(
            'Discount: ${money(line['discount'])}',
            55,
            y + h - 29,
            380,
            size: 22,
            color: dark,
          );
        text(
          money(line['price']),
          475,
          y + 16,
          200,
          size: 28,
          align: TextAlign.center,
        );
        text(
          '${line['qty']}',
          700,
          y + 16,
          105,
          size: 28,
          align: TextAlign.center,
        );
        text(
          money(line['total']),
          825,
          y + 16,
          195,
          size: 28,
          align: TextAlign.center,
        );
        y += h;
      }
      for (final x in bounds.skip(1).take(3))
        c.drawLine(
          Offset(x, tableTop),
          Offset(x, y),
          Paint()
            ..color = dark
            ..strokeWidth = 1.4,
        );
      box(
        Rect.fromLTWH(560, totalTop, 258, 65),
        dark,
        radius: 10,
        gradient: true,
      );
      box(Rect.fromLTWH(818, totalTop, 210, 65), light, radius: 10);
      text(
        'Total',
        575,
        totalTop + 13,
        228,
        size: 37,
        bold: true,
        color: Colors.white,
        align: TextAlign.center,
      );
      text(
        money(e['total']),
        825,
        totalTop + 14,
        195,
        size: 34,
        bold: true,
        align: TextAlign.center,
      );
      slice(
        const Rect.fromLTWH(47, 966, 95, 94),
        Rect.fromLTWH(47, paymentTop, 95, 94),
      );
      text(
        'PAYMENT METHOD:',
        165,
        paymentTop + 10,
        820,
        size: 27,
        bold: true,
        color: dark,
      );
      text(
        payment(e),
        165,
        paymentTop + 42,
        820,
        size: 39,
        bold: true,
        color: dark,
      );
      if (notes.isNotEmpty)
        text('Note: $notes', 45, paymentTop + 100, 940, size: 25);
      // Preserve the exact policy banner and footer artwork from the supplied design.
      slice(
        const Rect.fromLTWH(30, 1065, 998, 72),
        Rect.fromLTWH(30, policyTop, 998, 72),
      );
      // Use the supplied footer, clearing only its demonstration QR area.
      slice(
        const Rect.fromLTWH(0, 1137, 1055, 354),
        Rect.fromLTWH(0, footerTop, 1055, 354),
      );
      final qr = QrImage(
        QrCode.fromData(
          data: qrPayload(e),
          errorCorrectLevel: QrErrorCorrectLevel.H,
        ),
      );
      const qrSize = 220.0;
      final module = qrSize / (qr.moduleCount + 8);
      box(Rect.fromLTWH(36, footerTop, qrSize, qrSize), Colors.white);
      for (var r = 0; r < qr.moduleCount; r++)
        for (var col = 0; col < qr.moduleCount; col++)
          if (qr.isDark(r, col))
            c.drawRect(
              Rect.fromLTWH(
                36 + (col + 4) * module,
                footerTop + (r + 4) * module,
                module + .02,
                module + .02,
              ),
              Paint()
                ..color = Colors.black
                ..isAntiAlias = false,
            );
      if (groups.length > 1)
        text(
          'Page ${page + 1} of ${groups.length}',
          300,
          footerTop + 8,
          700,
          size: 25,
          color: dark,
        );
      if (e['pending'] == true || e['refunded'] == true) {
        box(
          Rect.fromLTWH(300, footerTop + 42, 670, 58),
          const Color(0xffffefce),
          radius: 8,
        );
        text(
          e['pending'] == true ? 'PENDING — NOT YET CONFIRMED' : 'REFUNDED',
          315,
          footerTop + 53,
          640,
          size: 26,
          bold: true,
          color: dark,
        );
      }
      final picture = recorder.endRecording();
      final image = await picture.toImage(width, height);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      output.add(png!.buffer.asUint8List());
    }
    reference.dispose();
    return output;
  }
}

class ReceiptArtwork extends StatefulWidget {
  final l.Row event;
  const ReceiptArtwork({super.key, required this.event});
  @override
  State<ReceiptArtwork> createState() => _ReceiptArtworkState();
}

class _ReceiptArtworkState extends State<ReceiptArtwork> {
  late Future<List<Uint8List>> pages;
  @override
  void initState() {
    super.initState();
    pages = ReceiptDesign.render(widget.event);
  }

  @override
  void didUpdateWidget(ReceiptArtwork old) {
    super.didUpdateWidget(old);
    if (jsonEncode(old.event) != jsonEncode(widget.event))
      pages = ReceiptDesign.render(widget.event);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Uint8List>>(
    future: pages,
    builder: (context, snapshot) {
      if (snapshot.hasError)
        return const Padding(
          padding: EdgeInsets.all(20),
          child: Text('Receipt could not be rendered. Reopen it to retry.'),
        );
      if (!snapshot.hasData)
        return const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('Preparing receipt…'),
          ),
        );
      return Column(
        children: [
          for (final page in snapshot.data!)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 4,
                child: Image.memory(
                  page,
                  gaplessPlayback: true,
                  semanticLabel:
                      'Payment receipt ${widget.event['receipt']}, ${ReceiptDesign.savedTime(widget.event)}',
                ),
              ),
            ),
        ],
      );
    },
  );
}

String formatReceiptPhone(String value) {
  final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.length == 12 && digits.startsWith('265'))
    return '+265 ${digits.substring(3, 6)} ${digits.substring(6, 9)} ${digits.substring(9)}';
  return digits.isEmpty ? '' : '+$digits';
}
