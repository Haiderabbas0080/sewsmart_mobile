// ─── Report PDF ───────────────────────────────────────────────────────────────
// The Export PDF button of Reports: the figures of the chosen range as an A4
// document, made in the browser with the pdf package. Text is plain ASCII
// (Rs., -), because the built-in PDF font has no other letters.

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/models/admin_models.dart';
import '../../core/utils/formatting.dart';

const _primary = PdfColor.fromInt(0xFF3B4FCC);
const _text = PdfColor.fromInt(0xFF1E2139);
const _muted = PdfColor.fromInt(0xFF6B7280);
const _line = PdfColor.fromInt(0xFFE5E7EB);
const _headerFill = PdfColor.fromInt(0xFFEEF2FF);

// "+8.2%", or "no earlier data" when there is nothing to compare with.
String _change(double? change) => change == null ? 'no earlier data' : percentLabel(change);

Future<Uint8List> buildReportPdf(
  AdminReport report, {
  required String rangeLabel,
  required String preparedBy,
}) {
  final stats = report.stats;
  final doc = pw.Document(
    title: 'SewSmart report - $rangeLabel',
    author: preparedBy,
    creator: 'SewSmart Admin Panel',
  );

  final heading = pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: _text);
  const cell = pw.TextStyle(fontSize: 9, color: _text);
  final headerCell = pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: _primary);

  pw.Widget section(String title) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 18, bottom: 6),
        child: pw.Text(title, style: heading),
      );

  pw.Widget table(List<String> headers, List<List<String>> rows, {Set<int> rightAligned = const {}}) {
    if (rows.isEmpty) {
      return pw.Text('No data for this range.', style: const pw.TextStyle(fontSize: 9, color: _muted));
    }
    return pw.TableHelper.fromTextArray(
      headers: headers,
      data: rows,
      headerStyle: headerCell,
      cellStyle: cell,
      headerDecoration: const pw.BoxDecoration(color: _headerFill),
      headerAlignment: pw.Alignment.centerLeft,
      cellAlignment: pw.Alignment.centerLeft,
      headerAlignments: {for (final i in rightAligned) i: pw.Alignment.centerRight},
      cellAlignments: {for (final i in rightAligned) i: pw.Alignment.centerRight},
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      border: pw.TableBorder.all(color: _line, width: 0.5),
    );
  }

  final statusTotal = report.orderStatusDistribution.values.fold<int>(0, (a, b) => a + b);
  String share(int count) => statusTotal == 0 ? '0%' : '${(count * 100 / statusTotal).toStringAsFixed(1)}%';
  final categoryTotal = report.revenueByCategory.fold<double>(0, (a, b) => a + b.amount);

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      footer: (context) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('SewSmart Admin Panel', style: const pw.TextStyle(fontSize: 8, color: _muted)),
          pw.Text('Page ${context.pageNumber} of ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 8, color: _muted)),
        ],
      ),
      build: (context) => [
        // Title
        pw.Container(
          padding: const pw.EdgeInsets.all(14),
          decoration: pw.BoxDecoration(color: _primary, borderRadius: pw.BorderRadius.circular(6)),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('SewSmart',
                      style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
                  pw.Text('Reports & Analytics', style: const pw.TextStyle(fontSize: 11, color: PdfColors.white)),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(rangeLabel,
                      style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfColors.white)),
                  pw.Text('Prepared ${dayTimeLabel(DateTime.now())} by $preparedBy',
                      style: const pw.TextStyle(fontSize: 8, color: PdfColors.white)),
                ],
              ),
            ],
          ),
        ),

        section('Summary'),
        table(
          ['Figure', 'Value', 'Change'],
          [
            ['Orders placed in the range', countLabel(stats.totalOrders), _change(stats.ordersChange)],
            ['Revenue in the range (completed payments)', fullRs(stats.totalRevenue), _change(stats.revenueChange)],
            ['Accounts that joined in the range', countLabel(stats.newUsers), ''],
            ['Tailors that joined in the range', countLabel(stats.newTailors), ''],
            ['All customer and tailor accounts', countLabel(stats.totalUsers), ''],
            ['All tailors', countLabel(stats.registeredTailors), ''],
            ['Active orders now', countLabel(stats.activeOrders), ''],
            ['Open disputes now', countLabel(stats.openDisputes), ''],
            ['Average tailor rating', stats.averageTailorRating.toStringAsFixed(1), ''],
          ],
          rightAligned: {1, 2},
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 4),
          child: pw.Text(
            'Change compares the range so far with the same stretch of the period before it.',
            style: const pw.TextStyle(fontSize: 8, color: _muted),
          ),
        ),

        section('Revenue of the last six months'),
        table(
          ['Month', 'Revenue'],
          [for (final m in report.monthlyRevenue) [m.month, fullRs(m.revenue)]],
          rightAligned: {1},
        ),

        section('Revenue by category'),
        table(
          ['Category', 'Revenue', 'Share'],
          [
            for (final c in report.revenueByCategory)
              [
                c.category,
                fullRs(c.amount),
                categoryTotal == 0 ? '0%' : '${(c.amount * 100 / categoryTotal).toStringAsFixed(1)}%',
              ],
          ],
          rightAligned: {1, 2},
        ),

        section('Top tailors'),
        table(
          ['#', 'Tailor', 'City', 'Orders', 'Rating', 'Revenue', 'Completion'],
          [
            for (var i = 0; i < report.topTailors.length; i++)
              [
                '${i + 1}',
                report.topTailors[i].name,
                report.topTailors[i].city,
                countLabel(report.topTailors[i].orders),
                report.topTailors[i].rating.toStringAsFixed(1),
                fullRs(report.topTailors[i].revenue),
                '${report.topTailors[i].completionRate.toStringAsFixed(1)}%',
              ],
          ],
          rightAligned: {3, 4, 5, 6},
        ),

        section('Orders by status'),
        table(
          ['Status', 'Orders', 'Share'],
          [
            for (final entry in report.orderStatusDistribution.entries)
              [entry.key, countLabel(entry.value), share(entry.value)],
          ],
          rightAligned: {1, 2},
        ),
      ],
    ),
  );
  return doc.save();
}
