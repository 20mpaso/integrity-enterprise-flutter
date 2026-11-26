import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'agent_report.dart';

class ReportDesign {
  static Future<List<Uint8List>> render(
    AgentReport report, {
    String note = '',
    String business = 'Integrity Enterprise',
    List<({String title, List<List<String>> rows})>? sections,
    String? title,
    String? subject,
  }) async {
    const green = Color(0xFF103D30),
        lime = Color(0xFFB7DF78),
        ink = Color(0xFF172C25);
    TextPainter painter(
      String s,
      double size,
      double width, {
      bool bold = false,
      Color color = ink,
    }) => TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontFamily: 'Manrope',
          fontSize: size,
          fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
          color: color,
          height: 1.3,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: width);
    final pages = <List<({String title, List<String>? cells, double height})>>[
      [],
    ];
    var used = 0.0;
    for (final section in (sections ?? report.sections(note))) {
      const heading = 64.0;
      if (used + heading + 90 > 1930) {
        pages.add([]);
        used = 0;
      }
      pages.last.add((title: section.title, cells: null, height: heading));
      used += heading;
      for (final cells in section.rows) {
        final h = math.max(
          58.0,
          math.max(
                painter(cells[0], 24, 625).height,
                painter(cells[1], 24, 295).height,
              ) +
              24,
        );
        if (used + h > 1930) {
          pages.add([
            (
              title: '${section.title} · CONTINUED',
              cells: null,
              height: heading,
            ),
          ]);
          used = heading;
        }
        pages.last.add((title: section.title, cells: cells, height: h));
        used += h;
      }
    }
    final results = <Uint8List>[];
    for (var i = 0; i < pages.length; i++) {
      final height = math.max(
        1100.0,
        275 + pages[i].fold<double>(0, (n, row) => n + row.height) + 160,
      );
      final recorder = ui.PictureRecorder(), c = Canvas(recorder);
      c.drawRect(
        Rect.fromLTWH(0, 0, 1080, height),
        Paint()..color = const Color(0xFFF5F7F1),
      );
      c.drawRect(const Rect.fromLTWH(0, 0, 1080, 244), Paint()..color = green);
      c.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(44, 35, 120, 110),
          const Radius.circular(18),
        ),
        Paint()..color = const Color(0xFFFFFFFF),
      );
      painter(
        'IE',
        72,
        110,
        bold: true,
        color: green,
      ).paint(c, const Offset(60, 41));
      painter(
        business.toUpperCase(),
        24,
        820,
        bold: true,
        color: lime,
      ).paint(c, const Offset(190, 42));
      painter(
        title ?? '${report.period.toUpperCase()} AGENT REPORT',
        39,
        820,
        bold: true,
        color: const Color(0xFFFFFFFF),
      ).paint(c, const Offset(190, 88));
      painter(
        subject ?? report.agent,
        27,
        950,
        bold: true,
        color: const Color(0xFFFFFFFF),
      ).paint(c, const Offset(46, 162));
      painter(
        '${report.start}${report.start == report.end ? '' : ' to ${report.end}'}  •  Malawi time (CAT)',
        20,
        950,
        color: const Color(0xFFD8E7D9),
      ).paint(c, const Offset(46, 202));
      var y = 275.0;
      for (final row in pages[i]) {
        if (row.cells == null) {
          c.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(38, y, 1004, row.height - 8),
              const Radius.circular(10),
            ),
            Paint()..color = green,
          );
          painter(
            row.title,
            23,
            940,
            bold: true,
            color: const Color(0xFFFFFFFF),
          ).paint(c, Offset(56, y + 12));
        } else {
          final cells = row.cells!,
              bold =
                  cells[0].startsWith('TOTAL') ||
                  cells[0] == 'Closing cash in hand';
          c.drawRect(
            Rect.fromLTWH(38, y, 1004, row.height),
            Paint()
              ..color = bold
                  ? const Color(0xFFE3EED4)
                  : const Color(0xFFFFFFFF),
          );
          painter(cells[0], 24, 625, bold: bold).paint(c, Offset(56, y + 12));
          final value = painter(cells[1], 24, 295, bold: bold);
          value.paint(c, Offset(1022 - value.width, y + 12));
          c.drawLine(
            Offset(38, y + row.height),
            Offset(1042, y + row.height),
            Paint()..color = const Color(0xFFDCE5D7),
          );
        }
        y += row.height;
      }
      painter(
        'Confirmed records • Sales include refunds and corrections.\nStock received during the period is excluded from opening stock.',
        18,
        980,
        color: const Color(0xFF53675B),
      ).paint(c, Offset(46, height - 120));
      painter(
        'INTEGRITY ENTERPRISE   |   ${i + 1} / ${pages.length}',
        18,
        980,
        bold: true,
        color: green,
      ).paint(c, Offset(46, height - 50));
      final picture = recorder.endRecording(),
          image = await picture.toImage(1080, height.ceil());
      results.add(
        (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
            .asUint8List(),
      );
      image.dispose();
      picture.dispose();
    }
    return results;
  }
}
