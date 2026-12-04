import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates/clock.dart';
import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/finance_widgets.dart';
import '../../data/finance_store.dart';
import '../../domain/models/snapshot.dart';
import '../../domain/services/budget.dart';
import '../../domain/services/card_billing.dart';
import '../../domain/services/dashboard.dart';
import '../planning/planning_page.dart' show budgetColor;
import '../../domain/services/goals.dart';
import '../../domain/services/totals.dart';
import 'dashboard_charts.dart';

/// Mês exibido no dashboard (começa no mês atual de Brasília).
final dashboardMonthProvider = NotifierProvider<DashboardMonth, DateTime>(DashboardMonth.new);

class DashboardMonth extends Notifier<DateTime> {
  @override
  DateTime build() => monthStart(SaoPauloClock.today());

  void previous() => state = addMonths(state, -1, anchorDay: 1);
  void next() => state = addMonths(state, 1, anchorDay: 1);
  void reset() => state = monthStart(SaoPauloClock.today());
}

class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(financeStoreProvider);
    final month = ref.watch(dashboardMonthProvider);
    final today = ref.watch(todayProvider);
    Future<void> reload() => ref.read(financeStoreProvider.notifier).reload();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
        actions: [
          IconButton(
            tooltip: 'Atualizar dados',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: store.isLoading ? null : reload,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: store.when(
        loading: () => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        error: (error, _) => _LoadError(onRetry: reload),
        data: (snapshot) {
          final summary = DashboardService.build(snapshot, month: month, today: today);
          return RefreshIndicator(
            onRefresh: reload,
            child: _DashboardBody(snapshot: snapshot, summary: summary, today: today),
          );
        },
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_rounded, color: Theme.of(context).colorScheme.onSurfaceVariant),
              const SizedBox(height: 12),
              const Text('Não foi possível carregar seus dados.', textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text(
                'Verifique a conexão com a internet.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              OutlinedButton(onPressed: onRetry, child: const Text('Tentar novamente')),
            ],
          ),
        ),
      );
}

class _DashboardBody extends StatelessWidget {
  const _DashboardBody({required this.snapshot, required this.summary, required this.today});

  final FinanceSnapshot snapshot;
  final DashboardSummary summary;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final width = c.maxWidth;
      final pad = width < 600 ? 16.0 : 24.0;
      final twoColumns = width >= 1000;
      const gap = 16.0;

      final s = summary;
      final sections = <Widget>[
        SectionCard(
          title: 'Receitas × despesas',
          subtitle: 'Últimos 6 meses, por competência',
          child: IncomeExpenseChart.hasData(s.incomeVsExpense)
              ? IncomeExpenseChart(data: s.incomeVsExpense)
              : const EmptyHint(text: 'Sem receitas ou despesas nos últimos 6 meses.'),
        ),
        SectionCard(
          title: 'Despesas por categoria',
          subtitle: formatMonthYear(s.month),
          child: s.expensesByCategory.isEmpty
              ? const EmptyHint(text: 'Nenhuma despesa neste mês.', icon: Icons.donut_large_rounded)
              : CategoryDonut(slices: s.expensesByCategory),
        ),
        SectionCard(
          title: 'Evolução do patrimônio',
          subtitle: 'Patrimônio líquido nos últimos 12 meses',
          child: MonthlyLineChart.hasData(_netWorthPoints(s))
              ? MonthlyLineChart(points: _netWorthPoints(s))
              : const EmptyHint(text: 'O patrimônio aparece aqui conforme você cadastra contas, bens e dívidas.'),
        ),
        SectionCard(
          title: 'Fluxo de caixa mensal',
          subtitle: 'Entradas − saídas nas contas (sem transferências)',
          child: MonthlyLineChart.hasData(s.cashFlowSeries)
              ? CashFlowChart(points: s.cashFlowSeries)
              : const EmptyHint(text: 'Sem movimentações efetivadas nos últimos 6 meses.'),
        ),
        SectionCard(
          title: 'Evolução dos investimentos',
          subtitle: 'Valor da carteira nos últimos 12 meses',
          child: MonthlyLineChart.hasData(s.investmentSeries)
              ? MonthlyLineChart(points: s.investmentSeries)
              : const EmptyHint(text: 'Nenhum investimento cadastrado.', icon: Icons.show_chart_rounded),
        ),
        _BillsSection(summary: s, reminderDays: snapshot.settings.billReminderDays),
        _BudgetSection(snapshot: snapshot, month: s.month),
        _CardsSection(summary: s, today: today),
        _GoalsSection(goals: s.goals),
      ];

      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(pad, 4, pad, 32),
        children: [
          const _MonthSelector(),
          const SizedBox(height: 16),
          if (snapshot.hasNoFinancialData) ...[
            const _WelcomeNote(),
            const SizedBox(height: gap),
          ],
          _KpiGrid(summary: s, snapshot: snapshot, width: width - pad * 2),
          const SizedBox(height: gap),
          if (twoColumns)
            for (var i = 0; i < sections.length; i += 2) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: sections[i]),
                  const SizedBox(width: gap),
                  Expanded(child: i + 1 < sections.length ? sections[i + 1] : const SizedBox.shrink()),
                ],
              ),
              const SizedBox(height: gap),
            ]
          else
            for (final section in sections) ...[section, const SizedBox(height: gap)],
        ],
      );
    });
  }

  static List<MonthValue> _netWorthPoints(DashboardSummary s) =>
      [for (final n in s.netWorthSeries) MonthValue(monthStart(n.date), n.netWorth)];
}

class _MonthSelector extends ConsumerWidget {
  const _MonthSelector();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(dashboardMonthProvider);
    final notifier = ref.read(dashboardMonthProvider.notifier);
    final isCurrent = month == monthStart(SaoPauloClock.today());
    final label = formatMonthYear(month);
    return Row(
      children: [
        IconButton(
          tooltip: 'Mês anterior',
          icon: const Icon(Icons.chevron_left_rounded),
          onPressed: notifier.previous,
        ),
        Flexible(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Text(
              '${label[0].toUpperCase()}${label.substring(1)}',
              key: ValueKey(month),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Próximo mês',
          icon: const Icon(Icons.chevron_right_rounded),
          onPressed: notifier.next,
        ),
        if (!isCurrent)
          TextButton(onPressed: notifier.reset, child: const Text('Mês atual')),
      ],
    );
  }
}

class _WelcomeNote extends StatelessWidget {
  const _WelcomeNote();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded, size: 20, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Seu painel está pronto e já lê os dados do banco. Os indicadores e gráficos '
                'são preenchidos automaticamente conforme você cadastrar contas, cartões e '
                'lançamentos (telas de cadastro na Fase 4).',
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _KpiGrid extends StatelessWidget {
  const _KpiGrid({required this.summary, required this.snapshot, required this.width});

  final DashboardSummary summary;
  final FinanceSnapshot snapshot;
  final double width;

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final activeAccounts = snapshot.accounts.where((a) => !a.isArchived).length;
    final nextCardDue = s.cards.isEmpty
        ? null
        : s.cards.map((c) => c.billDueOn).reduce((a, b) => a.isBefore(b) ? a : b);

    final tiles = <Widget>[
      KpiTile(
        label: 'Saldo disponível',
        icon: Icons.account_balance_wallet_outlined,
        value: s.totalAvailable,
        footer: Text(activeAccounts == 0
            ? 'Nenhuma conta cadastrada'
            : '$activeAccounts ${activeAccounts == 1 ? 'conta ativa' : 'contas ativas'}'),
      ),
      KpiTile(
        label: 'Receitas do mês',
        icon: Icons.south_west_rounded,
        value: s.current.income,
        footer: _Lines([
          DeltaChip(percent: s.incomeChange),
          if (s.current.incomePending.isPositive) Text('${s.current.incomePending.format()} a receber'),
        ]),
      ),
      KpiTile(
        label: 'Despesas do mês',
        icon: Icons.north_east_rounded,
        value: s.current.expense,
        footer: _Lines([
          DeltaChip(percent: s.expenseChange, goodWhenUp: false),
          if (s.current.expensePending.isPositive) Text('${s.current.expensePending.format()} a pagar'),
        ]),
      ),
      KpiTile(
        label: 'Resultado do mês',
        icon: Icons.balance_rounded,
        value: s.current.result,
        colorize: true,
        footer: const Text('Receitas − despesas'),
      ),
      KpiTile(
        label: 'Patrimônio líquido',
        icon: Icons.account_balance_outlined,
        value: s.netWorth.netWorth,
        footer: Text('Ativos ${s.netWorth.assets.formatCompact()} · Passivos ${s.netWorth.liabilities.formatCompact()}'),
      ),
      KpiTile(
        label: 'Total investido',
        icon: Icons.show_chart_rounded,
        value: s.investedValue,
        footer: Text(s.investmentsWithoutValuation > 0
            ? '${s.investmentsWithoutValuation} sem valor de mercado informado'
            : s.investedCost.isPositive
                ? 'Aplicado: ${s.investedCost.format()}'
                : 'Nenhum investimento'),
      ),
      KpiTile(
        label: 'Faturas dos cartões',
        icon: Icons.credit_card_outlined,
        value: s.cardBillsTotal,
        footer: Text(nextCardDue == null
            ? 'Nenhum cartão'
            : '${s.cards.length} ${s.cards.length == 1 ? 'cartão' : 'cartões'} · vence ${formatDateBr(nextCardDue).substring(0, 5)}'),
      ),
    ];

    final columns = width >= 1100 ? 4 : (width >= 340 ? 2 : 1);
    const spacing = 12.0;
    final tileWidth = (width - spacing * (columns - 1)) / columns;
    return Wrap(
      spacing: spacing,
      runSpacing: spacing,
      children: [for (final t in tiles) SizedBox(width: tileWidth, child: t)],
    );
  }
}

class _Lines extends StatelessWidget {
  const _Lines(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: 2),
            children[i],
          ],
        ],
      );
}

class _BillsSection extends StatelessWidget {
  const _BillsSection({required this.summary, required this.reminderDays});

  final DashboardSummary summary;
  final int reminderDays;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bills = summary.bills;
    return SectionCard(
      title: 'Contas próximas do vencimento',
      subtitle: 'Atrasadas e as que vencem em até $reminderDays dias',
      child: bills.isEmpty
          ? EmptyHint(
              height: 120,
              icon: Icons.event_available_outlined,
              text: summary.laterBillsCount > 0
                  ? 'Nada vencendo agora. ${summary.laterBillsCount} a vencer depois.'
                  : 'Nenhuma conta pendente.',
            )
          : Column(
              children: [
                for (final b in bills.take(8))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(b.entry.description, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
                              Text(
                                '${formatDateBr(b.dueOn)} · ${_billLabel(b)}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: b.state == BillState.overdue
                                      ? context.finance.negative
                                      : theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        MoneyText(
                          b.entry.countsAsIncome ? b.entry.amount : -b.entry.amount,
                          colorize: true,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                if (bills.length > 8 || summary.laterBillsCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      [
                        if (bills.length > 8) '+${bills.length - 8} nesta lista',
                        if (summary.laterBillsCount > 0) '${summary.laterBillsCount} a vencer depois',
                      ].join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
    );
  }

  static String _billLabel(BillView b) => switch (b.state) {
        BillState.overdue => 'atrasada há ${-b.daysUntilDue} ${-b.daysUntilDue == 1 ? 'dia' : 'dias'}',
        BillState.dueToday => 'vence hoje',
        _ => 'vence em ${b.daysUntilDue} ${b.daysUntilDue == 1 ? 'dia' : 'dias'}',
      };
}

/// Planejado × realizado do mês, com os limites em alerta primeiro.
class _BudgetSection extends StatelessWidget {
  const _BudgetSection({required this.snapshot, required this.month});

  final FinanceSnapshot snapshot;
  final DateTime month;

  static const _maxLines = 5;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pct = snapshot.settings.budgetAlertPercent;
    final lines = budgetLines(snapshot, month);
    final alerts = lines.where((l) => l.level(pct) != BudgetLevel.ok).length;
    return SectionCard(
      title: 'Orçamento do mês',
      subtitle: lines.isEmpty
          ? 'Planejado × realizado'
          : alerts == 0
              ? 'Todos os limites sob controle'
              : '$alerts ${alerts == 1 ? 'limite' : 'limites'} em alerta (a partir de $pct%)',
      trailing: TextButton(
        onPressed: () => context.go('/planejamento'),
        child: const Text('Planejar'),
      ),
      child: lines.isEmpty
          ? const EmptyHint(height: 120, icon: Icons.flag_outlined, text: 'Nenhum limite definido para este mês.')
          : Column(
              children: [
                for (final l in lines.take(_maxLines))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                l.isTotal ? 'Total do mês' : l.label,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                            Text(
                              formatPercent(l.fraction * 100, decimals: 0),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: budgetColor(context, l.level(pct)),
                                fontFeatures: kTabularFigures,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: l.fraction.clamp(0, 1).toDouble(),
                            minHeight: 6,
                            backgroundColor: theme.colorScheme.surfaceContainerHighest,
                            color: budgetColor(context, l.level(pct)),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${l.spent.format()} de ${l.limit.format()}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (lines.length > _maxLines)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '+${lines.length - _maxLines} ${lines.length - _maxLines == 1 ? 'limite' : 'limites'} em Planejamento',
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _CardsSection extends StatelessWidget {
  const _CardsSection({required this.summary, required this.today});

  final DashboardSummary summary;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SectionCard(
      title: 'Cartões de crédito',
      subtitle: 'Fatura a pagar e limite utilizado',
      child: summary.cards.isEmpty
          ? const EmptyHint(height: 120, icon: Icons.credit_card_outlined, text: 'Nenhum cartão cadastrado.')
          : Column(
              children: [
                for (final c in summary.cards)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(c.card.name, style: theme.textTheme.bodyMedium)),
                            MoneyText(c.bill, style: theme.textTheme.bodyMedium),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Fatura ${c.billStatus.label.toLowerCase()} · vence ${formatDateBr(c.billDueOn)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: c.billStatus == InvoiceStatus.overdue
                                ? context.finance.negative
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: c.card.limit.isZero
                                ? 0
                                : (c.used.cents / c.card.limit.cents).clamp(0, 1).toDouble(),
                            minHeight: 6,
                            backgroundColor: theme.colorScheme.surfaceContainerHighest,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Usado ${(c.used.isNegative ? Money.zero : c.used).format()} de ${c.card.limit.format()} · '
                          'disponível ${c.available.format()}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

class _GoalsSection extends StatelessWidget {
  const _GoalsSection({required this.goals});

  final List<GoalProgress> goals;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SectionCard(
      title: 'Metas financeiras',
      subtitle: 'Andamento das metas ativas',
      child: goals.isEmpty
          ? const EmptyHint(height: 120, icon: Icons.flag_outlined, text: 'Nenhuma meta cadastrada.')
          : Column(
              children: [
                for (final g in goals)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(g.goal.name, style: theme.textTheme.bodyMedium)),
                            Text(
                              formatPercent(g.fraction * 100, decimals: 0),
                              style: theme.textTheme.bodyMedium?.copyWith(fontFeatures: kTabularFigures),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: g.fraction,
                            minHeight: 6,
                            backgroundColor: theme.colorScheme.surfaceContainerHighest,
                            color: g.isCompleted ? context.finance.positive : theme.colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            '${g.current.format()} de ${g.target.format()}',
                            if (g.monthlyNeeded != null && !g.isCompleted)
                              'guardar ${g.monthlyNeeded!.format()}/mês',
                            if (g.isCompleted) 'concluída',
                          ].join(' · '),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
