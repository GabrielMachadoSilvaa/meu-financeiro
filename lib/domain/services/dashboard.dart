import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../models/entities.dart';
import '../models/enums.dart';
import '../models/snapshot.dart';
import 'balances.dart';
import 'card_billing.dart';
import 'goals.dart';
import 'investments.dart';
import 'patrimony.dart';
import 'totals.dart';

/// Situação de um cartão no dashboard.
class CardOverview {
  const CardOverview({
    required this.card,
    required this.bill,
    required this.billDueOn,
    required this.billStatus,
    required this.used,
    required this.available,
  });

  final CreditCard card;

  /// Valor a pagar agora (faturas fechadas em aberto, ou a fatura aberta).
  final Money bill;
  final DateTime billDueOn;
  final InvoiceStatus billStatus;
  final Money used;
  final Money available;
}

/// Uma fatia de "despesas por categoria".
class CategorySlice {
  const CategorySlice(this.label, this.amount, {this.categoryId});
  final String label;
  final Money amount;
  final String? categoryId;
}

/// Valor de uma série mensal.
class MonthValue {
  const MonthValue(this.month, this.value);
  final DateTime month;
  final Money value;
}

/// Tudo o que o dashboard mostra, calculado a partir dos lançamentos.
class DashboardSummary {
  const DashboardSummary({
    required this.month,
    required this.asOf,
    required this.totalAvailable,
    required this.current,
    required this.previous,
    required this.netWorth,
    required this.investedValue,
    required this.investedCost,
    required this.investmentsWithoutValuation,
    required this.cards,
    required this.bills,
    required this.laterBillsCount,
    required this.goals,
    required this.incomeVsExpense,
    required this.netWorthSeries,
    required this.expensesByCategory,
    required this.investmentSeries,
    required this.cashFlowSeries,
  });

  /// Mês exibido (primeiro dia).
  final DateTime month;

  /// Data de corte dos saldos (fim do mês exibido, ou hoje no mês corrente).
  final DateTime asOf;
  final Money totalAvailable;
  final PeriodTotals current;
  final PeriodTotals previous;
  final NetWorth netWorth;
  final Money investedValue;
  final Money investedCost;

  /// Quantos investimentos ainda não têm valor de mercado informado.
  final int investmentsWithoutValuation;
  final List<CardOverview> cards;

  /// Contas atrasadas, vencendo hoje ou nos próximos dias.
  final List<BillView> bills;

  /// Quantas contas pendentes vencem depois do período de lembrete.
  final int laterBillsCount;
  final List<GoalProgress> goals;
  final List<MonthlyTotals> incomeVsExpense;
  final List<NetWorth> netWorthSeries;
  final List<CategorySlice> expensesByCategory;
  final List<MonthValue> investmentSeries;
  final List<MonthValue> cashFlowSeries;

  Money get cardBillsTotal => Money.sum(cards.map((c) => c.bill));
  double? get incomeChange => percentChange(previous.income, current.income);
  double? get expenseChange => percentChange(previous.expense, current.expense);
}

class DashboardService {
  const DashboardService._();

  /// Monta o resumo do mês [month] com base em [today] (fuso de Brasília).
  static DashboardSummary build(
    FinanceSnapshot s, {
    required DateTime month,
    required DateTime today,
    int maxCategories = 5,
  }) {
    final m = monthStart(month);
    final end = monthEnd(m);
    final asOf = end.isAfter(today) ? today : end;

    final balances = BalanceService.balances(s.accounts, s.entries, asOf: asOf);
    final positions = InvestmentService.positions(
      s.investments,
      s.entries,
      s.investmentValuations,
      asOf: asOf,
    );

    // Cartões ativos: fatura a pagar agora e limite.
    final cards = <CardOverview>[];
    for (final card in s.cards.where((c) => !c.isArchived)) {
      final unpaid = CardService.unpaidClosedInvoices(card, s.entries, today);
      final ref = unpaid.isNotEmpty ? unpaid.first : CardService.openInvoice(card, s.entries, today);
      cards.add(CardOverview(
        card: card,
        bill: CardService.currentBill(card, s.entries, today),
        billDueOn: ref.dueOn,
        billStatus: ref.statusOn(today),
        used: CardService.usedLimit(card.id, s.entries),
        available: CardService.availableLimit(card, s.entries),
      ));
    }

    final allBills = pendingBills(
      s.entries,
      today: today,
      reminderDays: s.settings.billReminderDays,
    );
    final soon = allBills.where((b) => b.state != BillState.upcoming).toList();

    final goals = [
      for (final g in s.goals.where((g) => !g.isArchived))
        GoalService.progress(
          g,
          contributions: s.goalContributions,
          accountBalances: balances,
          today: today,
        ),
    ];

    // Despesas por categoria no mês: as maiores e o restante agrupado.
    final byCategory = totalsByCategory(s.entries, kind: CategoryKind.expense, from: m, to: end).entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final slices = <CategorySlice>[];
    var others = 0;
    for (var i = 0; i < byCategory.length; i++) {
      final e = byCategory[i];
      if (i < maxCategories) {
        slices.add(CategorySlice(s.category(e.key)?.name ?? 'Sem categoria', e.value, categoryId: e.key));
      } else {
        others += e.value.cents;
      }
    }
    if (others > 0) slices.add(CategorySlice('Outras', Money(others)));

    final from12 = addMonths(m, -11, anchorDay: 1);
    final netWorthSeries = PatrimonyService.monthly(s, fromMonth: from12, toMonth: m, today: today);
    final investmentSeries = [
      for (final nw in netWorthSeries) MonthValue(monthStart(nw.date), nw.investments),
    ];

    final from6 = addMonths(m, -5, anchorDay: 1);
    final cashFlowSeries = <MonthValue>[];
    for (var x = from6; !x.isAfter(m); x = addMonths(x, 1, anchorDay: 1)) {
      cashFlowSeries.add(MonthValue(x, CashFlow.of(s.entries, from: x, to: monthEnd(x)).net));
    }

    return DashboardSummary(
      month: m,
      asOf: asOf,
      totalAvailable: BalanceService.totalAvailable(s.accounts, balances),
      current: PeriodTotals.ofMonth(s.entries, m),
      previous: PeriodTotals.ofMonth(s.entries, addMonths(m, -1, anchorDay: 1)),
      netWorth: netWorthSeries.last,
      investedValue: InvestmentService.totalValue(positions),
      investedCost: InvestmentService.totalCost(positions),
      investmentsWithoutValuation:
          positions.where((p) => !p.hasValuation && p.currentValue.isPositive).length,
      cards: cards,
      bills: soon,
      laterBillsCount: allBills.length - soon.length,
      goals: goals,
      incomeVsExpense: monthlySeries(s.entries, fromMonth: from6, toMonth: m),
      netWorthSeries: netWorthSeries,
      expensesByCategory: slices,
      investmentSeries: investmentSeries,
      cashFlowSeries: cashFlowSeries,
    );
  }
}
