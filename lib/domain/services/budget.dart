import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../models/entities.dart';
import '../models/enums.dart';
import '../models/snapshot.dart';
import 'totals.dart';

enum BudgetLevel {
  ok('Dentro do limite'),
  warning('Perto do limite'),
  exceeded('Limite ultrapassado');

  const BudgetLevel(this.label);
  final String label;
}

/// Nível do orçamento: alerta a partir de [alertPercent]% do limite.
BudgetLevel budgetLevel(double fraction, int alertPercent) => fraction >= 1
    ? BudgetLevel.exceeded
    : fraction >= alertPercent / 100
        ? BudgetLevel.warning
        : BudgetLevel.ok;

/// Planejado × realizado de um orçamento no mês (despesas por competência).
class BudgetLine {
  const BudgetLine({required this.budget, required this.label, required this.spent});

  final Budget budget;
  final String label;
  final Money spent;

  Money get limit => budget.limit;
  Money get remaining => limit - spent;
  bool get isTotal => budget.categoryId == null;
  double get fraction => limit.isZero ? 0 : spent.cents / limit.cents;
  BudgetLevel level(int alertPercent) => budgetLevel(fraction, alertPercent);
}

/// Orçamentos do mês com o gasto realizado; o total do mês vem primeiro.
List<BudgetLine> budgetLines(FinanceSnapshot s, DateTime month) {
  final m = monthStart(month);
  final byCategory = totalsByCategory(s.entries, kind: CategoryKind.expense, from: m, to: monthEnd(m));
  final total = PeriodTotals.ofMonth(s.entries, m).expense;
  final lines = [
    for (final b in s.budgets.where((b) => b.month == m))
      BudgetLine(
        budget: b,
        label: b.categoryId == null ? 'Orçamento total do mês' : (s.category(b.categoryId)?.name ?? 'Categoria'),
        spent: b.categoryId == null ? total : (byCategory[b.categoryId] ?? Money.zero),
      ),
  ];
  lines.sort((a, b) {
    if (a.isTotal != b.isTotal) return a.isTotal ? -1 : 1;
    return b.fraction.compareTo(a.fraction);
  });
  return lines;
}

/// Orçamentos de [from] que ainda não existem em [to] (para copiar mês a mês).
List<Budget> budgetsToCopy(FinanceSnapshot s, {required DateTime from, required DateTime to, required String Function() newId}) {
  final f = monthStart(from), t = monthStart(to);
  final existing = {for (final b in s.budgets.where((b) => b.month == t)) b.categoryId};
  return [
    for (final b in s.budgets.where((b) => b.month == f && !existing.contains(b.categoryId)))
      Budget(id: newId(), month: t, categoryId: b.categoryId, limit: b.limit),
  ];
}

/// Linhas que pedem alerta (perto ou acima do limite).
List<BudgetLine> budgetAlerts(FinanceSnapshot s, DateTime month) {
  final pct = s.settings.budgetAlertPercent;
  return budgetLines(s, month).where((l) => l.level(pct) != BudgetLevel.ok).toList();
}
