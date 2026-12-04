import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meu_financeiro/core/dates/dates.dart';
import 'package:meu_financeiro/core/money/money.dart';
import 'package:meu_financeiro/data/export/report_csv.dart';
import 'package:meu_financeiro/data/export/report_pdf.dart';
import 'package:meu_financeiro/data/export/report_xlsx.dart';
import 'package:meu_financeiro/domain/models/report.dart';
import 'package:meu_financeiro/domain/models/snapshot.dart';
import 'package:meu_financeiro/domain/services/reports.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:xml/xml.dart';

import '../domain/helpers.dart';
import '../domain/report_scenario.dart';

final december = ReportPeriod.month(date(2026, 12, 1));
final threeMonths = ReportPeriod(date(2026, 11, 1), date(2027, 1, 31));

Report build(ReportKind kind, [ReportPeriod? p]) =>
    ReportService.build(kind, scenario(), p ?? december, today: today);

PdfFonts loadFonts() => PdfFonts(
      regular: pw.Font.ttf(File('assets/fonts/Inter-400.ttf').readAsBytesSync().buffer.asByteData()),
      bold: pw.Font.ttf(File('assets/fonts/Inter-600.ttf').readAsBytesSync().buffer.asByteData()),
    );

/// Para abrir e conferir os arquivos: `MF_EXPORT_DIR=<pasta> flutter test test/data`.
void dump(String name, List<int> bytes) {
  final dir = Platform.environment['MF_EXPORT_DIR'];
  if (dir != null) File('$dir/$name').writeAsBytesSync(bytes);
}

/// Relatório sintético para testar escapes.
Report tricky() => Report(
      kind: ReportKind.monthlyExpense,
      period: december,
      generatedOn: today,
      facts: const [ReportFact('Total', Money(-1050))],
      sections: [
        ReportSection(
          title: 'Limites hoje (03/12/2026)',
          columns: const [
            ReportColumn('Descrição'),
            ReportColumn('Valor', ColumnType.money),
            ReportColumn('%', ColumnType.percent),
            ReportColumn('Data', ColumnType.date),
          ],
          rows: [
            ['Mercado; feira "do bairro"', const Money(-1050), 12.5, date(2026, 12, 2)],
            ['=SOMA(A1:A9)', const Money(5), null, null],
            ['<b>Tom & Jerry</b>', const Money(123456789), 100.0, date(1999, 1, 1)],
          ],
        ),
      ],
    );

String _part(Archive zip, String name) => utf8.decode(zip.findFile(name)!.content);

XmlElement _cell(XmlDocument sheet, String ref) =>
    sheet.findAllElements('c').firstWhere((c) => c.getAttribute('r') == ref);

void main() {
  group('CSV', () {
    test('padrão do Excel brasileiro: BOM, ponto e vírgula, vírgula decimal, CRLF', () {
      final r = build(ReportKind.monthlyExpense);
      final bytes = reportToCsv(r);
      dump(r.fileName('csv'), bytes);
      expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
      final text = utf8.decode(bytes.sublist(3));
      expect(text.replaceAll('\r\n', ''), isNot(contains('\n')), reason: 'só quebras CRLF');
      final lines = text.split('\r\n');
      expect(lines[0], 'Meu Financeiro;Despesas mensais');
      expect(lines[1], 'Período;01/12/2026 a 31/12/2026');
      expect(lines[2], 'Gerado em;03/12/2026');
      expect(lines, contains('Total de despesas;1700,00'));
      expect(lines, contains('Mês;Pago;A pagar;Total'));
      expect(lines, contains('dez/2026;500,00;1200,00;1700,00'));
      expect(lines, contains('10/11/2026;dez/2026;Fone (1/2);Lazer;Cartão C1;Paga;200,00'));
      expect(lines, contains('Total;;3 lançamentos;;;;1700,00'));
    });

    test('aspas, ponto e vírgula no texto, negativos, vazios e fórmula', () {
      final text = utf8.decode(reportToCsv(tricky()).sublist(3));
      expect(text, contains('Total;-10,50\r\n'));
      expect(text, contains('"Mercado; feira ""do bairro""";-10,50;12,50;02/12/2026\r\n'));
      expect(text, contains("'=SOMA(A1:A9);0,05;;\r\n"), reason: 'texto que começa com = não vira fórmula');
      expect(text, contains('<b>Tom & Jerry</b>;1234567,89;100,00;01/01/1999\r\n'));
    });

    test('todos os relatórios geram CSV com uma linha de cabeçalho por tabela', () {
      for (final kind in ReportKind.values) {
        final r = build(kind, threeMonths);
        final lines = utf8.decode(reportToCsv(r).sublist(3)).split('\r\n');
        for (final s in r.sections) {
          expect(lines, contains(s.columns.map((c) => c.label).join(';')), reason: '${r.title} › ${s.title}');
        }
      }
    });
  });

  group('Excel', () {
    test('pacote .xlsx válido, uma aba por tabela, números e datas de verdade', () {
      final r = build(ReportKind.monthlyExpense);
      final bytes = reportToXlsx(r);
      dump(r.fileName('xlsx'), bytes);
      expect(bytes.take(2), [0x50, 0x4B], reason: 'arquivo ZIP');
      final zip = ZipDecoder().decodeBytes(bytes);
      expect(zip.files.map((f) => f.name), containsAll([
        '[Content_Types].xml',
        '_rels/.rels',
        'docProps/core.xml',
        'xl/workbook.xml',
        'xl/_rels/workbook.xml.rels',
        'xl/styles.xml',
        'xl/worksheets/sheet1.xml',
        'xl/worksheets/sheet2.xml',
        'xl/worksheets/sheet3.xml',
      ]));
      for (final f in zip.files) {
        XmlDocument.parse(_part(zip, f.name)); // todo XML bem formado
      }
      final workbook = XmlDocument.parse(_part(zip, 'xl/workbook.xml'));
      expect(workbook.findAllElements('sheet').map((e) => e.getAttribute('name')), ['Resumo', 'Por mês', 'Lançamentos']);

      // Aba "Por mês": cabeçalho na linha 4, dezembro na 5, total na 6.
      final porMes = XmlDocument.parse(_part(zip, 'xl/worksheets/sheet2.xml'));
      expect(_cell(porMes, 'A4').innerText, 'Mês');
      expect(_cell(porMes, 'A5').getAttribute('t'), 'inlineStr');
      expect(_cell(porMes, 'B5').getAttribute('t'), isNull, reason: 'valor é número, não texto');
      expect(_cell(porMes, 'B5').innerText, '500.00');
      expect(_cell(porMes, 'D5').innerText, '1700.00');
      expect(_cell(porMes, 'D6').getAttribute('s'), '3', reason: 'total em negrito com formato R\$');
      expect(porMes.findAllElements('pane').single.getAttribute('state'), 'frozen');

      // Aba "Lançamentos": datas como número de série do Excel.
      final lanc = XmlDocument.parse(_part(zip, 'xl/worksheets/sheet3.xml'));
      expect(excelSerial(date(2026, 12, 2)), 46358);
      expect(_cell(lanc, 'A5').innerText, '46358');
      expect(_cell(lanc, 'A5').getAttribute('s'), '4');

      final styles = _part(zip, 'xl/styles.xml');
      expect(styles, contains('formatCode="&quot;R\$&quot;\\ #,##0.00;\\-&quot;R\$&quot;\\ #,##0.00"'));
      expect(styles, contains('formatCode="dd/mm/yyyy"'));
    });

    test('texto com < & " e fórmula fica literal; nome de aba sem barra', () {
      final zip = ZipDecoder().decodeBytes(reportToXlsx(tricky()));
      final workbook = XmlDocument.parse(_part(zip, 'xl/workbook.xml'));
      expect(workbook.findAllElements('sheet').map((e) => e.getAttribute('name')),
          ['Resumo', 'Limites hoje (03-12-2026)']);
      final sheet = XmlDocument.parse(_part(zip, 'xl/worksheets/sheet2.xml'));
      expect(sheet.findAllElements('f'), isEmpty, reason: 'nenhuma fórmula');
      expect(_cell(sheet, 'A6').innerText, '=SOMA(A1:A9)');
      expect(_cell(sheet, 'A7').innerText, '<b>Tom & Jerry</b>');
      expect(_cell(sheet, 'B5').innerText, '-10.50');
      expect(_cell(sheet, 'B7').innerText, '1234567.89');
      expect(_cell(sheet, 'C5').innerText, '0.125000');
      expect(sheet.findAllElements('c').where((c) => c.getAttribute('r') == 'C6'), isEmpty, reason: 'vazio = sem célula');
    });

    test('todos os relatórios geram planilhas válidas', () {
      for (final kind in ReportKind.values) {
        final r = build(kind, threeMonths);
        final zip = ZipDecoder().decodeBytes(reportToXlsx(r));
        final names = XmlDocument.parse(_part(zip, 'xl/workbook.xml'))
            .findAllElements('sheet')
            .map((e) => e.getAttribute('name')!)
            .toList();
        expect(names.length, r.sections.length + 1, reason: r.title);
        expect(names.toSet().length, names.length, reason: 'nomes de aba únicos em ${r.title}');
        expect(names.every((n) => n.length <= 31), isTrue);
        for (final f in zip.files) {
          XmlDocument.parse(_part(zip, f.name));
        }
        dump(r.fileName('xlsx'), reportToXlsx(r));
      }
    });
  });

  test('formato pelo tipo da coluna, não do número (na Web 3 e 3.0 são iguais)', () {
    // Simula o que o JavaScript entrega: contagem como 3.0 e percentual como 100 inteiro.
    final r = Report(
      kind: ReportKind.expenseByCategory,
      period: december,
      generatedOn: today,
      facts: const [ReportFact('Categorias', 3.0, ColumnType.count)],
      sections: const [
        ReportSection(
          title: 'Por categoria',
          columns: [
            ReportColumn('Categoria'),
            ReportColumn('Lançamentos', ColumnType.count),
            ReportColumn('% do total', ColumnType.percent),
          ],
          rows: [
            ['Moradia', 3.0, 100],
          ],
        ),
      ],
    );
    expect(formatReportValue(3.0, ColumnType.count), '3');
    expect(formatReportValue(100, ColumnType.percent), '100,0%');

    final csv = utf8.decode(reportToCsv(r).sublist(3));
    expect(csv, contains('Categorias;3\r\n'));
    expect(csv, contains('Moradia;3;100,00\r\n'));

    final zip = ZipDecoder().decodeBytes(reportToXlsx(r));
    final sheet = XmlDocument.parse(_part(zip, 'xl/worksheets/sheet2.xml'));
    expect((_cell(sheet, 'B5').innerText, _cell(sheet, 'B5').getAttribute('s')), ('3', '8'), reason: 'contagem');
    expect((_cell(sheet, 'C5').innerText, _cell(sheet, 'C5').getAttribute('s')), ('1.000000', '6'), reason: 'percentual');
    final resumo = XmlDocument.parse(_part(zip, 'xl/worksheets/sheet1.xml'));
    final categorias = resumo.findAllElements('c').firstWhere((c) => c.innerText == 'Categorias');
    final valor = _cell(resumo, categorias.getAttribute('r')!.replaceFirst('A', 'B'));
    expect((valor.innerText, valor.getAttribute('s')), ('3', '8'));
  });

  group('PDF', () {
    final fonts = loadFonts();

    test('todos os relatórios geram PDF', () async {
      for (final kind in ReportKind.values) {
        final r = build(kind, threeMonths);
        final bytes = await reportToPdf(r, fonts: fonts);
        expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-', reason: r.title);
        expect(bytes.length, greaterThan(5000));
        dump(r.fileName('pdf'), bytes);
      }
    });

    test('relatório longo quebra em várias páginas sem estourar o limite', () async {
      final entries = [
        for (var i = 0; i < 600; i++) expense('${10 + i},00', date(2026, 12, 1 + i % 31), category: 'ali'),
      ];
      final r = ReportService.build(
        ReportKind.monthlyExpense,
        FinanceSnapshot(accounts: [account('A')], entries: entries),
        december,
        today: today,
      );
      final bytes = await reportToPdf(r, fonts: fonts);
      dump('relatorio-longo.pdf', bytes);
      final pages = RegExp(r'/Type\s*/Page[^s]').allMatches(latin1.decode(bytes)).length;
      expect(pages, greaterThan(10));
    });
  });
}
