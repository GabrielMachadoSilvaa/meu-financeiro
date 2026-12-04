/// Modelo de relatório: o mesmo objeto alimenta a tela e as exportações
/// (PDF, Excel e CSV), então os números são sempre os mesmos nos quatro lugares.
library;

import 'package:meta/meta.dart';

import '../../core/dates/dates.dart';
import '../../core/money/money.dart';

/// Os relatórios da central, na ordem do menu.
enum ReportKind {
  monthlyIncome(
    'receitas-mensais',
    'Receitas mensais',
    'Receitas por mês de competência: recebidas, a receber e por categoria.',
  ),
  monthlyExpense(
    'despesas-mensais',
    'Despesas mensais',
    'Despesas por mês de competência, pagas e a pagar, com todos os lançamentos.',
  ),
  expenseByCategory(
    'despesas-por-categoria',
    'Despesas por categoria',
    'Quanto foi para cada categoria e o peso de cada uma no total.',
  ),
  cashFlow(
    'fluxo-de-caixa',
    'Fluxo de caixa',
    'O que entrou e saiu das contas, pela data de pagamento.',
  ),
  netWorth(
    'evolucao-patrimonial',
    'Evolução patrimonial',
    'Patrimônio líquido no fim de cada mês: contas, investimentos, bens e dívidas.',
  ),
  investments(
    'investimentos',
    'Investimentos',
    'Carteira na data final e os aportes, resgates e rendimentos do período.',
  ),
  cards(
    'cartoes-de-credito',
    'Cartões de crédito',
    'Faturas com vencimento no período, compras e limites.',
  ),
  pendingBills(
    'contas-pendentes',
    'Contas pendentes',
    'Contas a pagar e a receber em aberto no período, inclusive as atrasadas.',
  ),
  comparison(
    'comparativo-entre-periodos',
    'Comparativo entre períodos',
    'Receitas, despesas, caixa e categorias lado a lado com outro período.',
  );

  const ReportKind(this.slug, this.title, this.description);

  /// Usado no nome do arquivo exportado.
  final String slug;
  final String title;
  final String description;
}

/// Intervalo de datas do relatório (inclusive nas duas pontas).
@immutable
class ReportPeriod {
  ReportPeriod(DateTime from, DateTime to)
      : from = dateOf(from),
        to = dateOf(to) {
    if (this.to.isBefore(this.from)) {
      throw ArgumentError('A data final não pode ser anterior à inicial.');
    }
  }

  /// Um mês inteiro.
  factory ReportPeriod.month(DateTime month) => ReportPeriod(monthStart(month), monthEnd(month));

  final DateTime from;
  final DateTime to;

  /// Começa no dia 1 e termina no último dia do mês.
  bool get isWholeMonths => from == monthStart(from) && to == monthEnd(to);

  int get monthCount => (to.year - from.year) * 12 + to.month - from.month + 1;

  int get dayCount => daysBetween(from, to) + 1;

  /// Primeiro dia de cada mês que o período toca.
  List<DateTime> get months => [
        for (var i = 0; i < monthCount; i++) addMonths(monthStart(from), i, anchorDay: 1),
      ];

  bool contains(DateTime d) => !d.isBefore(from) && !d.isAfter(to);

  /// Parte do mês [month] que está dentro do período.
  (DateTime, DateTime) clipMonth(DateTime month) {
    final a = monthStart(month), b = monthEnd(month);
    return (a.isBefore(from) ? from : a, b.isAfter(to) ? to : b);
  }

  /// `01/12/2026 a 31/12/2026`.
  String get label => from == to ? formatDateBr(from) : '${formatDateBr(from)} a ${formatDateBr(to)}';

  /// Período de mesmo tamanho logo antes deste (meses inteiros quando possível).
  ReportPeriod previous() {
    if (isWholeMonths) {
      final n = monthCount;
      return ReportPeriod(
        addMonths(from, -n, anchorDay: 1),
        monthEnd(addMonths(monthStart(to), -n, anchorDay: 1)),
      );
    }
    return ReportPeriod(
      from.subtract(Duration(days: dayCount)),
      from.subtract(const Duration(days: 1)),
    );
  }

  /// Mesmas datas, um ano antes (29/02 vira 28/02).
  ReportPeriod sameLastYear() => ReportPeriod(
        clampedDate(from.year - 1, from.month, from.day),
        to == monthEnd(to) ? monthEnd(DateTime.utc(to.year - 1, to.month)) : clampedDate(to.year - 1, to.month, to.day),
      );

  /// Trecho do nome do arquivo: `2026-12`, `2026` ou `2026-10-01_a_2026-12-15`.
  String get fileSlug {
    if (isWholeMonths && monthCount == 1) return toDbDate(from).substring(0, 7);
    if (isWholeMonths && from.month == 1 && to.month == 12 && from.year == to.year) return '${from.year}';
    return '${toDbDate(from)}_a_${toDbDate(to)}';
  }

  @override
  bool operator ==(Object other) => other is ReportPeriod && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);

  @override
  String toString() => label;
}

/// Atalhos de período da central de relatórios.
enum PeriodPreset {
  thisMonth('Este mês'),
  lastMonth('Mês passado'),
  last3Months('Últimos 3 meses'),
  last6Months('Últimos 6 meses'),
  last12Months('Últimos 12 meses'),
  thisYear('Este ano'),
  lastYear('Ano passado'),
  custom('Personalizado');

  const PeriodPreset(this.label);
  final String label;

  /// Período do atalho em relação a [today] (null para o personalizado).
  ReportPeriod? resolve(DateTime today) {
    final m = monthStart(today);
    ReportPeriod lastN(int n) => ReportPeriod(addMonths(m, -(n - 1), anchorDay: 1), monthEnd(m));
    return switch (this) {
      thisMonth => ReportPeriod.month(m),
      lastMonth => ReportPeriod.month(addMonths(m, -1, anchorDay: 1)),
      last3Months => lastN(3),
      last6Months => lastN(6),
      last12Months => lastN(12),
      thisYear => ReportPeriod(date(today.year, 1, 1), date(today.year, 12, 31)),
      lastYear => ReportPeriod(date(today.year - 1, 1, 1), date(today.year - 1, 12, 31)),
      custom => null,
    };
  }
}

/// Com o que o comparativo compara o período escolhido.
enum ComparisonMode {
  previousPeriod('Período anterior'),
  lastYear('Mesmo período do ano anterior');

  const ComparisonMode(this.label);
  final String label;

  ReportPeriod apply(ReportPeriod p) => this == previousPeriod ? p.previous() : p.sameLastYear();
}

/// Tipo de uma coluna. Define o alinhamento na tela e o formato na exportação.
///
/// Valores esperados por tipo: text → String; date → DateTime; money → Money;
/// percent → double em pontos percentuais (12,5 = 12,5%); count → int.
/// `null` em qualquer coluna significa "sem valor" (— na tela, célula vazia no Excel).
enum ColumnType { text, date, money, percent, count }

@immutable
class ReportColumn {
  const ReportColumn(this.label, [this.type = ColumnType.text]);
  final String label;
  final ColumnType type;

  bool get isNumeric => type == ColumnType.money || type == ColumnType.percent || type == ColumnType.count;
}

/// Uma tabela do relatório.
@immutable
class ReportSection {
  const ReportSection({
    required this.title,
    required this.columns,
    required this.rows,
    this.total,
    this.emptyText = 'Nada no período.',
  });

  final String title;
  final List<ReportColumn> columns;
  final List<List<Object?>> rows;

  /// Linha de total (mesmas colunas), exibida em negrito.
  final List<Object?>? total;
  final String emptyText;
}

/// Indicador do resumo no topo do relatório.
@immutable
class ReportFact {
  const ReportFact(this.label, this.value, [this.type = ColumnType.money]);
  final String label;
  final Object? value;
  final ColumnType type;
}

/// Barra do gráfico simples do relatório.
@immutable
class ReportBar {
  const ReportBar(this.label, this.value);
  final String label;
  final Money value;
}

@immutable
class Report {
  const Report({
    required this.kind,
    required this.period,
    required this.generatedOn,
    this.comparedTo,
    this.facts = const [],
    this.barsTitle,
    this.bars = const [],
    this.sections = const [],
    this.notes = const [],
  });

  final ReportKind kind;
  final ReportPeriod period;

  /// Período de comparação (só no comparativo).
  final ReportPeriod? comparedTo;
  final DateTime generatedOn;
  final List<ReportFact> facts;
  final String? barsTitle;
  final List<ReportBar> bars;
  final List<ReportSection> sections;

  /// Regras usadas nos cálculos, mostradas no fim (tela e arquivos).
  final List<String> notes;

  String get title => kind.title;

  bool get hasRows => sections.any((s) => s.rows.isNotEmpty);

  /// `meu-financeiro_despesas-por-categoria_2026-12.pdf`.
  String fileName(String extension) => 'meu-financeiro_${kind.slug}_${period.fileSlug}.$extension';
}

/// `dez/2026`.
String monthLabel(DateTime month) => '${kMonthShortPt[month.month - 1]}/${month.year}';

/// `12,5%`.
String formatPercentBr(double value, {int decimals = 1}) =>
    '${value.toStringAsFixed(decimals).replaceAll('.', ',')}%';

/// Texto de uma célula para a tela e o PDF.
String formatReportValue(Object? value, ColumnType type) {
  if (value == null) return '—';
  return switch (value) {
    Money m => m.format(),
    DateTime d => formatDateBr(d),
    // Pelo tipo da coluna: na Web 3 e 3.0 são o mesmo número.
    num v => type == ColumnType.percent ? formatPercentBr(v.toDouble()) : v.round().toString(),
    _ => value.toString(),
  };
}
