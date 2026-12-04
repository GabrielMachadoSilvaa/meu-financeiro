import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../../domain/models/report.dart';

/// Relatório em planilha do Excel (.xlsx, Office Open XML).
///
/// Uma aba "Resumo" (período, indicadores e observações) e uma aba por tabela.
/// As células são **números de verdade**: valores com formato `R$ #.##0,00`,
/// datas com `dd/mm/aaaa` e percentuais com `0,0%` — dá para somar, filtrar e
/// fazer gráficos no próprio Excel. O texto vai como texto literal (nunca é
/// interpretado como fórmula).
Uint8List reportToXlsx(Report r) {
  final sheets = <_Sheet>[_summarySheet(r)];
  final usedNames = {'resumo'};
  for (final s in r.sections) {
    sheets.add(_sectionSheet(r, s, _uniqueName(s.title, usedNames)));
  }

  final archive = Archive()
    ..addFile(ArchiveFile.string('[Content_Types].xml', _contentTypes(sheets.length)))
    ..addFile(ArchiveFile.string('_rels/.rels', _rootRels))
    ..addFile(ArchiveFile.string('docProps/core.xml', _coreProps(r)))
    ..addFile(ArchiveFile.string('xl/workbook.xml', _workbook(sheets)))
    ..addFile(ArchiveFile.string('xl/_rels/workbook.xml.rels', _workbookRels(sheets.length)))
    ..addFile(ArchiveFile.string('xl/styles.xml', _styles));
  for (var i = 0; i < sheets.length; i++) {
    archive.addFile(ArchiveFile.string('xl/worksheets/sheet${i + 1}.xml', sheets[i].toXml(selected: i == 0)));
  }
  return ZipEncoder().encodeBytes(archive);
}

// ── Estilos (índices em cellXfs) ──────────────────────────────────────────────

const _sText = 0, _sMoney = 2, _sDate = 4, _sPercent = 6, _sCount = 8; // +1 = negrito
const _sTitle = 10, _sHeader = 11, _sHeaderRight = 12, _sMuted = 13;

/// Tipo da célula pelo valor e pela coluna. Número só é percentual em coluna de
/// percentual: no JavaScript (Web) 3 e 3.0 são o mesmo número, então o tipo do
/// valor em tempo de execução não distingue contagem de percentual.
ColumnType _kindOf(Object value, ColumnType? column) => switch (value) {
      Money _ => ColumnType.money,
      DateTime _ => ColumnType.date,
      num _ => column == ColumnType.percent ? ColumnType.percent : ColumnType.count,
      _ => ColumnType.text,
    };

int _styleFor(ColumnType kind, {bool bold = false}) =>
    switch (kind) {
      ColumnType.money => _sMoney,
      ColumnType.date => _sDate,
      ColumnType.percent => _sPercent,
      ColumnType.count => _sCount,
      ColumnType.text => _sText,
    } +
    (bold ? 1 : 0);

class _Cell {
  const _Cell(this.value, this.style, [this.kind = ColumnType.text]);
  final Object value;
  final int style;
  final ColumnType kind;
}

class _Sheet {
  _Sheet(this.name);

  final String name;
  final List<List<_Cell?>> rows = [];

  /// Linhas de cabeçalho congeladas no topo (0 = nenhuma).
  int frozenRows = 0;

  /// Linhas que contam para a largura das colunas (as de dados).
  final Set<int> measured = {};

  void add(List<_Cell?> cells, {bool measure = true}) {
    if (measure) measured.add(rows.length);
    rows.add(cells);
  }

  void blank() => rows.add(const []);

  String toXml({required bool selected}) {
    final widths = <int, int>{};
    for (final i in measured) {
      final row = rows[i];
      for (var c = 0; c < row.length; c++) {
        final cell = row[c];
        if (cell == null) continue;
        widths[c] = math.max(widths[c] ?? 0, _displayLength(cell));
      }
    }
    final b = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n')
      ..write('<worksheet xmlns="$_main" xmlns:r="$_rel">')
      ..write('<sheetViews><sheetView workbookViewId="0"${selected ? ' tabSelected="1"' : ''}>');
    if (frozenRows > 0) {
      b.write('<pane ySplit="$frozenRows" topLeftCell="A${frozenRows + 1}" activePane="bottomLeft" state="frozen"/>'
          '<selection pane="bottomLeft" activeCell="A${frozenRows + 1}" sqref="A${frozenRows + 1}"/>');
    }
    b.write('</sheetView></sheetViews><sheetFormatPr defaultRowHeight="15"/>');
    if (widths.isNotEmpty) {
      b.write('<cols>');
      for (final c in widths.keys.toList()..sort()) {
        final w = (widths[c]! + 3).clamp(10, 60);
        b.write('<col min="${c + 1}" max="${c + 1}" width="$w" customWidth="1"/>');
      }
      b.write('</cols>');
    }
    b.write('<sheetData>');
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      if (row.every((c) => c == null)) continue;
      b.write('<row r="${i + 1}">');
      for (var c = 0; c < row.length; c++) {
        final cell = row[c];
        if (cell != null) b.write(_cellXml('${_column(c)}${i + 1}', cell));
      }
      b.write('</row>');
    }
    b.write('</sheetData>'
        '<pageMargins left="0.7" right="0.7" top="0.75" bottom="0.75" header="0.3" footer="0.3"/>'
        '</worksheet>');
    return b.toString();
  }
}

_Cell? _value(Object? v, {ColumnType? type, bool bold = false}) {
  if (v == null) return null;
  final kind = _kindOf(v, type);
  return _Cell(v, _styleFor(kind, bold: bold), kind);
}
_Cell _text(String s, [int style = _sText]) => _Cell(s, style);

_Sheet _summarySheet(Report r) {
  final s = _Sheet('Resumo')
    ..add([_text(r.title, _sTitle)], measure: false)
    ..add([_text('Período'), _text(r.period.label)]);
  if (r.comparedTo != null) s.add([_text('Comparado com'), _text(r.comparedTo!.label)]);
  s
    ..add([_text('Gerado em'), _value(r.generatedOn)])
    ..add([_text('Gerado por', _sMuted), _text('Meu Financeiro', _sMuted)]);
  if (r.facts.isNotEmpty) {
    s
      ..blank()
      ..add([_text('Resumo', _sHeader), _text('Valor', _sHeaderRight)]);
    for (final f in r.facts) {
      s.add([_text(f.label), _value(f.value, type: f.type) ?? _text('—')]);
    }
  }
  if (r.sections.isNotEmpty) {
    s
      ..blank()
      ..add([_text('Tabelas (uma por aba)', _sHeader), _text('Linhas', _sHeaderRight)]);
    for (final sec in r.sections) {
      s.add([_text(sec.title), _value(sec.rows.length, type: ColumnType.count)]);
    }
  }
  if (r.notes.isNotEmpty) {
    s
      ..blank()
      ..add([_text('Observações', _sHeader)], measure: false);
    for (final n in r.notes) {
      s.add([_text(n, _sMuted)], measure: false);
    }
  }
  return s;
}

_Sheet _sectionSheet(Report r, ReportSection sec, String name) {
  final s = _Sheet(name)
    ..add([_text('${r.title} — ${sec.title}', _sTitle)], measure: false)
    ..add([_text('Período: ${r.period.label}', _sMuted)], measure: false)
    ..blank()
    ..add([
      for (final c in sec.columns) _text(c.label, c.isNumeric ? _sHeaderRight : _sHeader),
    ])
    ..frozenRows = 4;
  if (sec.rows.isEmpty) s.add([_text(sec.emptyText, _sMuted)], measure: false);
  for (final row in sec.rows) {
    s.add([for (var i = 0; i < row.length; i++) _value(row[i], type: sec.columns[i].type)]);
  }
  final total = sec.total;
  if (total != null) {
    s.add([for (var i = 0; i < total.length; i++) _value(total[i], type: sec.columns[i].type, bold: true)]);
  }
  return s;
}

// ── Células ───────────────────────────────────────────────────────────────────

String _cellXml(String ref, _Cell cell) {
  final v = cell.value;
  String number(Object n) => '<c r="$ref" s="${cell.style}"><v>$n</v></c>';
  return switch (cell.kind) {
    ColumnType.money => number(_decimal(v as Money)),
    ColumnType.date => number(excelSerial(v as DateTime)),
    ColumnType.percent => number(((v as num) / 100).toStringAsFixed(6)),
    ColumnType.count => number((v as num).round()),
    ColumnType.text => '<c r="$ref" t="inlineStr" s="${cell.style}"><is><t xml:space="preserve">'
        '${_escape(v.toString())}</t></is></c>',
  };
}

/// Centavos → número decimal exato (`-1234.56`).
String _decimal(Money m) {
  final abs = m.cents.abs();
  return '${m.isNegative ? '-' : ''}${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
}

/// Data → número de série do Excel (dias desde 30/12/1899).
int excelSerial(DateTime d) => dateOf(d).difference(DateTime.utc(1899, 12, 30)).inDays;

int _displayLength(_Cell cell) => switch (cell.kind) {
      ColumnType.money => (cell.value as Money).format().length,
      ColumnType.date => 10,
      ColumnType.percent => 7,
      ColumnType.count => (cell.value as num).round().toString().length,
      ColumnType.text => cell.value.toString().length,
    };

/// 0 → A, 25 → Z, 26 → AA.
String _column(int index) {
  var n = index + 1;
  final out = StringBuffer();
  while (n > 0) {
    final r = (n - 1) % 26;
    out.write(String.fromCharCode(65 + r));
    n = (n - 1) ~/ 26;
  }
  return out.toString().split('').reversed.join();
}

final _invalidXml = RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]');

String _escape(String s) => s
    .replaceAll(_invalidXml, '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// Nome de aba válido: até 31 caracteres, sem `: \ / ? * [ ]`, único.
String _uniqueName(String title, Set<String> used) {
  var base = title.replaceAll(RegExp(r'[:\\/?*\[\]]'), '-').trim();
  if (base.isEmpty) base = 'Tabela';
  if (base.length > 31) base = base.substring(0, 31).trim();
  var name = base;
  for (var n = 2; used.contains(name.toLowerCase()); n++) {
    final suffix = ' ($n)';
    name = '${base.substring(0, math.min(base.length, 31 - suffix.length)).trim()}$suffix';
  }
  used.add(name.toLowerCase());
  return name;
}

// ── Partes fixas do pacote ────────────────────────────────────────────────────

const _main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const _rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const _pkgRel = 'http://schemas.openxmlformats.org/package/2006/relationships';
const _xmlHead = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';

String _contentTypes(int sheets) => '$_xmlHead'
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
    '<Default Extension="xml" ContentType="application/xml"/>'
    '<Override PartName="/xl/workbook.xml" '
    'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
    '<Override PartName="/xl/styles.xml" '
    'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
    '<Override PartName="/docProps/core.xml" '
    'ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>'
    '${[
      for (var i = 1; i <= sheets; i++)
        '<Override PartName="/xl/worksheets/sheet$i.xml" '
            'ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
    ].join()}'
    '</Types>';

const _rootRels = '$_xmlHead'
    '<Relationships xmlns="$_pkgRel">'
    '<Relationship Id="rId1" Type="$_rel/officeDocument" Target="xl/workbook.xml"/>'
    '<Relationship Id="rId2" '
    'Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" '
    'Target="docProps/core.xml"/>'
    '</Relationships>';

String _coreProps(Report r) => '$_xmlHead'
    '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
    'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" '
    'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">'
    '<dc:title>${_escape('${r.title} — ${r.period.label}')}</dc:title>'
    '<dc:creator>Meu Financeiro</dc:creator>'
    '<dcterms:created xsi:type="dcterms:W3CDTF">${toDbDate(r.generatedOn)}T00:00:00Z</dcterms:created>'
    '</cp:coreProperties>';

String _workbook(List<_Sheet> sheets) => '$_xmlHead'
    '<workbook xmlns="$_main" xmlns:r="$_rel">'
    '<bookViews><workbookView activeTab="0"/></bookViews><sheets>'
    '${[
      for (var i = 0; i < sheets.length; i++)
        '<sheet name="${_escape(sheets[i].name)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>',
    ].join()}'
    '</sheets></workbook>';

String _workbookRels(int sheets) => '$_xmlHead'
    '<Relationships xmlns="$_pkgRel">'
    '${[
      for (var i = 1; i <= sheets; i++)
        '<Relationship Id="rId$i" Type="$_rel/worksheet" Target="worksheets/sheet$i.xml"/>',
    ].join()}'
    '<Relationship Id="rId${sheets + 1}" Type="$_rel/styles" Target="styles.xml"/>'
    '</Relationships>';

/// Formatos: R$ com milhar (o Excel em pt-BR mostra `R$ 1.234,56`), data e 0,0%.
const _styles = '$_xmlHead'
    '<styleSheet xmlns="$_main">'
    '<numFmts count="3">'
    '<numFmt numFmtId="164" formatCode="&quot;R\$&quot;\\ #,##0.00;\\-&quot;R\$&quot;\\ #,##0.00"/>'
    '<numFmt numFmtId="165" formatCode="dd/mm/yyyy"/>'
    '<numFmt numFmtId="166" formatCode="0.0%"/>'
    '</numFmts>'
    '<fonts count="4">'
    '<font><sz val="11"/><name val="Calibri"/><family val="2"/></font>'
    '<font><b/><sz val="11"/><name val="Calibri"/><family val="2"/></font>'
    '<font><b/><sz val="14"/><name val="Calibri"/><family val="2"/></font>'
    '<font><sz val="10"/><color rgb="FF737373"/><name val="Calibri"/><family val="2"/></font>'
    '</fonts>'
    '<fills count="3">'
    '<fill><patternFill patternType="none"/></fill>'
    '<fill><patternFill patternType="gray125"/></fill>'
    '<fill><patternFill patternType="solid"><fgColor rgb="FFF2F2F2"/><bgColor indexed="64"/></patternFill></fill>'
    '</fills>'
    '<borders count="2">'
    '<border><left/><right/><top/><bottom/><diagonal/></border>'
    '<border><left/><right/><top/><bottom style="thin"><color rgb="FFA3A3A3"/></bottom><diagonal/></border>'
    '</borders>'
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
    '<cellXfs count="14">'
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
    '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
    '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
    '<xf numFmtId="164" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>'
    '<xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
    '<xf numFmtId="165" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>'
    '<xf numFmtId="166" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
    '<xf numFmtId="166" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>'
    '<xf numFmtId="3" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
    '<xf numFmtId="3" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>'
    '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
    '<xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1"/>'
    '<xf numFmtId="0" fontId="1" fillId="2" borderId="1" xfId="0" applyFont="1" applyFill="1" applyBorder="1" '
    'applyAlignment="1"><alignment horizontal="right"/></xf>'
    '<xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
    '</cellXfs>'
    '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
    '</styleSheet>';
