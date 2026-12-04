import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/dates/dates.dart';
import '../../domain/models/report.dart';

/// Fontes embutidas no PDF (Inter, a mesma do app), para os acentos e o "R$"
/// saírem certos em qualquer leitor.
class PdfFonts {
  const PdfFonts({required this.regular, required this.bold});
  final pw.Font regular;
  final pw.Font bold;
}

const _ink = PdfColor.fromInt(0xFF171717);
const _muted = PdfColor.fromInt(0xFF737373);
const _rule = PdfColor.fromInt(0xFFE5E5E5);
const _headerFill = PdfColor.fromInt(0xFFF2F2F2);
const _zebra = PdfColor.fromInt(0xFFFAFAFA);
const _negative = PdfColor.fromInt(0xFFB91C1C);

/// Relatório em PDF (A4): título, período, indicadores, gráfico de barras,
/// todas as tabelas (com cabeçalho repetido em cada página) e observações.
/// Tabelas com mais de 6 colunas deixam a página na horizontal.
Future<Uint8List> reportToPdf(Report r, {required PdfFonts fonts}) async {
  final maxColumns = r.sections.fold<int>(0, (m, s) => math.max(m, s.columns.length));
  final landscape = maxColumns > 6;
  final format = landscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4;
  const margin = 36.0;
  final width = format.width - 2 * margin;

  final doc = pw.Document(
    title: '${r.title} — ${r.period.label}',
    author: 'Meu Financeiro',
    creator: 'Meu Financeiro',
    subject: r.kind.description,
  );

  doc.addPage(pw.MultiPage(
    theme: pw.ThemeData.withFont(base: fonts.regular, bold: fonts.bold),
    pageFormat: format,
    // Um ano de lançamentos diários passa fácil das 20 páginas padrão.
    maxPages: 1000,
    margin: const pw.EdgeInsets.fromLTRB(margin, margin, margin, 28),
    footer: (ctx) => pw.Container(
      margin: const pw.EdgeInsets.only(top: 12),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('Meu Financeiro · ${r.title} · ${r.period.label}', style: const pw.TextStyle(fontSize: 7, color: _muted)),
          pw.Text('Página ${ctx.pageNumber} de ${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 7, color: _muted)),
        ],
      ),
    ),
    build: (ctx) => [
      ..._heading(r),
      if (r.facts.isNotEmpty) _facts(r.facts, width, landscape),
      if (r.bars.isNotEmpty) ..._bars(r.barsTitle ?? '', r.bars),
      for (final s in r.sections) ..._section(s),
      if (r.notes.isNotEmpty) ..._notes(r.notes),
    ],
  ));
  return doc.save();
}

List<pw.Widget> _heading(Report r) => [
      pw.Text('MEU FINANCEIRO', style: const pw.TextStyle(fontSize: 8, color: _muted, letterSpacing: 1.4)),
      pw.SizedBox(height: 4),
      pw.Text(r.title, style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: _ink)),
      pw.SizedBox(height: 3),
      pw.Text(
        'Período: ${r.period.label}${r.comparedTo == null ? '' : ' · comparado com ${r.comparedTo!.label}'}',
        style: const pw.TextStyle(fontSize: 10, color: _ink),
      ),
      pw.Text('Gerado em ${formatDateBr(r.generatedOn)}', style: const pw.TextStyle(fontSize: 8, color: _muted)),
      pw.SizedBox(height: 14),
    ];

pw.Widget _facts(List<ReportFact> facts, double width, bool landscape) {
  final perRow = landscape ? math.min(facts.length, 6) : (facts.length <= 4 ? facts.length : 3);
  const gap = 8.0;
  final boxWidth = (width - gap * (perRow - 1)) / perRow;
  return pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 14),
    child: pw.Wrap(
      spacing: gap,
      runSpacing: gap,
      children: [
        for (final f in facts)
          pw.Container(
            width: boxWidth,
            padding: const pw.EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: _rule, width: 0.8),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(f.label, style: const pw.TextStyle(fontSize: 7.5, color: _muted), maxLines: 2),
                pw.SizedBox(height: 3),
                pw.Text(
                  formatReportValue(f.value, f.type),
                  style: pw.TextStyle(fontSize: 11.5, fontWeight: pw.FontWeight.bold, color: _ink),
                  maxLines: 2,
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

List<pw.Widget> _bars(String title, List<ReportBar> bars) {
  final shown = bars.take(14).toList();
  final max = shown.fold<int>(0, (m, b) => math.max(m, b.value.cents.abs()));
  return [
    _title(title),
    for (final b in shown)
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 1.5),
        child: pw.Row(
          children: [
            pw.SizedBox(
              width: 120,
              child: pw.Text(b.label, style: const pw.TextStyle(fontSize: 8), maxLines: 1),
            ),
            pw.Expanded(child: _bar(b.value.cents, max)),
            pw.SizedBox(
              width: 90,
              child: pw.Text(
                b.value.format(),
                textAlign: pw.TextAlign.right,
                style: pw.TextStyle(fontSize: 8, color: b.value.isNegative ? _negative : _ink),
              ),
            ),
          ],
        ),
      ),
    pw.SizedBox(height: 14),
  ];
}

pw.Widget _bar(int cents, int max) {
  if (cents == 0 || max == 0) return pw.SizedBox(height: 8);
  final filled = math.max(1, (cents.abs() / max * 1000).round());
  return pw.Row(children: [
    pw.Expanded(
      flex: filled,
      child: pw.Container(height: 8, color: cents < 0 ? _negative : _ink),
    ),
    if (filled < 1000) pw.Expanded(flex: 1000 - filled, child: pw.SizedBox(height: 8)),
  ]);
}

pw.Widget _title(String text) => pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 6),
      child: pw.Text(text, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: _ink)),
    );

List<pw.Widget> _section(ReportSection s) {
  if (s.rows.isEmpty) {
    return [
      _title(s.title),
      pw.Text(s.emptyText, style: const pw.TextStyle(fontSize: 9, color: _muted)),
      pw.SizedBox(height: 16),
    ];
  }
  final cols = s.columns;
  final fontSize = cols.length > 8 ? 6.5 : (cols.length > 6 ? 7.5 : 8.5);
  final data = [
    for (final row in [...s.rows, ?s.total])
      [for (var i = 0; i < cols.length; i++) formatReportValue(row[i], cols[i].type)],
  ];
  final totalRow = s.total == null ? -1 : data.length; // rowNum: cabeçalho = 0, dados a partir de 1

  // Largura de cada coluna proporcional ao maior texto dela.
  final widths = <int, pw.TableColumnWidth>{};
  for (var i = 0; i < cols.length; i++) {
    var longest = cols[i].label.length * 0.85;
    for (final row in data) {
      longest = math.max(longest, row[i].length.toDouble());
    }
    widths[i] = pw.FlexColumnWidth(longest.clamp(5, cols[i].isNumeric ? 16 : 34).toDouble());
  }
  final align = {
    for (var i = 0; i < cols.length; i++) i: cols[i].isNumeric ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
  };

  return [
    _title(s.title),
    pw.TableHelper.fromTextArray(
      headers: [for (final c in cols) c.label],
      data: data,
      border: null,
      columnWidths: widths,
      cellAlignments: align,
      headerAlignments: align,
      headerStyle: pw.TextStyle(fontSize: fontSize, fontWeight: pw.FontWeight.bold, color: _ink),
      headerDecoration: const pw.BoxDecoration(color: _headerFill),
      cellStyle: pw.TextStyle(fontSize: fontSize, color: _ink),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      headerPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _rule, width: 0.5))),
      oddRowDecoration: const pw.BoxDecoration(
        color: _zebra,
        border: pw.Border(bottom: pw.BorderSide(color: _rule, width: 0.5)),
      ),
      textStyleBuilder: (index, data, rowNum) => rowNum == totalRow
          ? pw.TextStyle(fontSize: fontSize, fontWeight: pw.FontWeight.bold, color: _ink)
          : null,
      cellDecoration: (index, data, rowNum) => rowNum == totalRow
          ? const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: _ink, width: 0.8)))
          : const pw.BoxDecoration(),
    ),
    pw.SizedBox(height: 16),
  ];
}

List<pw.Widget> _notes(List<String> notes) => [
      _title('Observações'),
      for (final n in notes)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 3),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('•  ', style: const pw.TextStyle(fontSize: 8, color: _muted)),
              pw.Expanded(child: pw.Text(n, style: const pw.TextStyle(fontSize: 8, color: _muted))),
            ],
          ),
        ),
    ];
