import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../models/enums.dart';
import '../models/ledger_entry.dart';

/// Totais de receitas e despesas de um período, por competência.
///
/// Receitas = `income` + rendimentos de investimentos.
/// Despesas = `expense` (inclui compras no cartão, no mês da fatura).
/// Transferências, aportes, resgates e pagamentos de fatura **não** entram.
class PeriodTotals {
  const PeriodTotals({
    required this.income,
    required this.incomePending,
    required this.expense,
    required this.expensePending,
  });

  /// Total de receitas (efetivadas + pendentes).
  final Money income;

  /// Parte das receitas ainda a receber.
  final Money incomePending;

  /// Total de despesas (efetivadas + pendentes).
  final Money expense;

  /// Parte das despesas ainda a pagar.
  final Money expensePending;

  Money get result => income - expense;

  static const empty = PeriodTotals(
    income: Money.zero,
    incomePending: Money.zero,
    expense: Money.zero,
    expensePending: Money.zero,
  );

  static PeriodTotals of(Iterable<LedgerEntry> entries, {required DateTime from, required DateTime to}) {
    var inc = 0, incP = 0, exp = 0, expP = 0;
    for (final e in entries) {
      final c = e.competenceOn;
      if (c.isBefore(from) || c.isAfter(to)) continue;
      final v = e.amount.cents;
      if (e.countsAsIncome) {
        inc += v;
        if (e.isPending) incP += v;
      } else if (e.countsAsExpense) {
        exp += v;
        if (e.isPending) expP += v;
      }
    }
    return PeriodTotals(
      income: Money(inc),
      incomePending: Money(incP),
      expense: Money(exp),
      expensePending: Money(expP),
    );
  }

  static PeriodTotals ofMonth(Iterable<LedgerEntry> entries, DateTime month) =>
      of(entries, from: monthStart(month), to: monthEnd(month));
}

/// Variação percentual entre dois valores (null quando a base é zero).
double? percentChange(Money previous, Money current) {
  if (previous.isZero) return null;
  return (current.cents - previous.cents) / previous.cents.abs() * 100;
}

/// Ponto de uma série mensal.
class MonthlyTotals {
  const MonthlyTotals(this.month, this.totals);
  final DateTime month;
  final PeriodTotals totals;
}

/// Receitas × despesas mês a mês, de [fromMonth] a [toMonth] (inclusive).
List<MonthlyTotals> monthlySeries(
  Iterable<LedgerEntry> entries, {
  required DateTime fromMonth,
  required DateTime toMonth,
}) {
  final start = monthStart(fromMonth);
  final end = monthStart(toMonth);
  final buckets = <DateTime, List<LedgerEntry>>{};
  for (final e in entries) {
    final m = monthStart(e.competenceOn);
    if (m.isBefore(start) || m.isAfter(end)) continue;
    (buckets[m] ??= []).add(e);
  }
  final result = <MonthlyTotals>[];
  for (var m = start; !m.isAfter(end); m = addMonths(m, 1, anchorDay: 1)) {
    result.add(MonthlyTotals(m, PeriodTotals.ofMonth(buckets[m] ?? const [], m)));
  }
  return result;
}

/// Soma por categoria no período (por competência).
///
/// Para receitas, rendimentos de investimentos (sem categoria) ficam na chave `null`.
Map<String?, Money> totalsByCategory(
  Iterable<LedgerEntry> entries, {
  required CategoryKind kind,
  required DateTime from,
  required DateTime to,
}) {
  final cents = <String?, int>{};
  for (final e in entries) {
    final c = e.competenceOn;
    if (c.isBefore(from) || c.isAfter(to)) continue;
    final matches = kind == CategoryKind.income ? e.countsAsIncome : e.countsAsExpense;
    if (!matches) continue;
    cents[e.categoryId] = (cents[e.categoryId] ?? 0) + e.amount.cents;
  }
  return cents.map((k, v) => MapEntry(k, Money(v)));
}

/// Fluxo de caixa efetivo (por data de pagamento) nas contas.
class CashFlow {
  const CashFlow({
    required this.operatingIn,
    required this.operatingOut,
    required this.cardPayments,
    required this.investedOut,
    required this.investedIn,
  });

  /// Receitas recebidas em conta (inclui rendimentos creditados em conta).
  final Money operatingIn;

  /// Despesas pagas diretamente em conta.
  final Money operatingOut;

  /// Pagamentos de fatura de cartão.
  final Money cardPayments;

  /// Aportes que saíram de contas.
  final Money investedOut;

  /// Resgates que voltaram para contas.
  final Money investedIn;

  Money get totalIn => operatingIn + investedIn;
  Money get totalOut => operatingOut + cardPayments + investedOut;
  Money get net => totalIn - totalOut;

  static CashFlow of(Iterable<LedgerEntry> entries, {required DateTime from, required DateTime to}) {
    var opIn = 0, opOut = 0, cards = 0, invOut = 0, invIn = 0;
    for (final e in entries) {
      if (!e.isPaid || e.accountId == null) continue;
      final d = e.paidOn!;
      if (d.isBefore(from) || d.isAfter(to)) continue;
      final v = e.amount.cents;
      switch (e.kind) {
        case EntryKind.income:
        case EntryKind.investYield:
          opIn += v;
        case EntryKind.expense:
          if (e.cardId == null) opOut += v;
        case EntryKind.cardPayment:
          cards += v;
        case EntryKind.investContribution:
          invOut += v;
        case EntryKind.investRedemption:
          invIn += v;
        case EntryKind.transfer:
          break; // entre contas próprias: não altera o caixa total
      }
    }
    return CashFlow(
      operatingIn: Money(opIn),
      operatingOut: Money(opOut),
      cardPayments: Money(cards),
      investedOut: Money(invOut),
      investedIn: Money(invIn),
    );
  }
}

/// Situação de uma conta a pagar/receber.
enum BillState {
  overdue('Atrasada'),
  dueToday('Vence hoje'),
  dueSoon('Próxima do vencimento'),
  upcoming('A vencer');

  const BillState(this.label);
  final String label;
}

class BillView {
  const BillView(this.entry, this.state, this.daysUntilDue);
  final LedgerEntry entry;
  final BillState state;

  /// Negativo quando atrasada.
  final int daysUntilDue;
  DateTime get dueOn => entry.dueOn ?? entry.occurredOn;
}

/// Receitas/despesas pendentes, classificadas pelo vencimento.
List<BillView> pendingBills(
  Iterable<LedgerEntry> entries, {
  required DateTime today,
  required int reminderDays,
  EntryKind? kind,
}) {
  final result = <BillView>[];
  for (final e in entries) {
    if (!e.isPending) continue;
    if (kind != null && e.kind != kind) continue;
    final due = e.dueOn ?? e.occurredOn;
    final days = daysBetween(today, due);
    final state = days < 0
        ? BillState.overdue
        : days == 0
            ? BillState.dueToday
            : days <= reminderDays
                ? BillState.dueSoon
                : BillState.upcoming;
    result.add(BillView(e, state, days));
  }
  result.sort((a, b) => a.dueOn.compareTo(b.dueOn));
  return result;
}
