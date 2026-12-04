import 'dart:convert';
import 'dart:typed_data';

import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../../domain/models/report.dart';

/// Relatório em CSV no padrão do Excel em português:
///  * separador `;` (a vírgula é o separador decimal);
///  * valores sem "R$" e sem ponto de milhar (`1234,56`), para virarem número;
///  * datas `DD/MM/AAAA`; quebras de linha CRLF;
///  * UTF-8 com BOM, para os acentos abrirem certos no Excel.
///
/// Cada tabela do relatório vira um bloco (título, cabeçalho, linhas, total),
/// separado do próximo por uma linha em branco.
Uint8List reportToCsv(Report r) {
  final out = StringBuffer();
  void line(List<String> cells) => out.write('${cells.map(_quote).join(';')}\r\n');

  line(['Meu Financeiro', r.title]);
  line(['Período', r.period.label]);
  if (r.comparedTo != null) line(['Comparado com', r.comparedTo!.label]);
  line(['Gerado em', formatDateBr(r.generatedOn)]);

  if (r.facts.isNotEmpty) {
    line(const []);
    line(['Resumo']);
    for (final f in r.facts) {
      line([_text(f.label), csvValue(f.value, f.type)]);
    }
  }

  for (final s in r.sections) {
    line(const []);
    line([_text(s.title)]);
    line([for (final c in s.columns) _text(c.label)]);
    if (s.rows.isEmpty) line([_text(s.emptyText)]);
    for (final row in [...s.rows, ?s.total]) {
      line([for (var i = 0; i < row.length; i++) csvValue(row[i], s.columns[i].type)]);
    }
  }

  if (r.notes.isNotEmpty) {
    line(const []);
    line(['Observações']);
    for (final n in r.notes) {
      line([_text(n)]);
    }
  }

  return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(out.toString())]);
}

/// Valor de uma célula no CSV.
String csvValue(Object? value, ColumnType type) => switch (value) {
      null => '',
      Money m => m.toInputString(), // 1234,56 / -10,00
      DateTime d => formatDateBr(d),
      // Pelo tipo da coluna: na Web 3 e 3.0 são o mesmo número.
      num v => type == ColumnType.percent ? v.toStringAsFixed(2).replaceAll('.', ',') : v.round().toString(),
      _ => _text(value.toString()),
    };

/// Texto livre: um início com = + - @ seria lido como fórmula pelo Excel
/// (injeção de fórmula), então ganha um apóstrofo na frente.
String _text(String s) => s.isNotEmpty && '=+-@\t\r'.contains(s[0]) ? "'$s" : s;

String _quote(String s) {
  if (s.contains(';') || s.contains('"') || s.contains('\n') || s.contains('\r')) {
    return '"${s.replaceAll('"', '""')}"';
  }
  return s;
}
