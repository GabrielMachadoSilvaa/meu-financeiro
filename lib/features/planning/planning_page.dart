import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates/dates.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/finance_widgets.dart';
import '../../core/widgets/form_fields.dart';
import '../../core/widgets/month_navigator.dart';
import '../../data/db_errors.dart';
import '../../data/finance_store.dart';
import '../../domain/models/snapshot.dart';
import '../../domain/services/balances.dart';
import '../../domain/services/budget.dart';
import '../../domain/services/goals.dart';
import 'planning_forms.dart';

Color budgetColor(BuildContext context, BudgetLevel level) => switch (level) {
      BudgetLevel.exceeded => context.finance.negative,
      BudgetLevel.warning => context.finance.warning,
      BudgetLevel.ok => Theme.of(context).colorScheme.onSurface,
    };

/// Planejamento: orçamento mensal (planejado × realizado) e metas.
class PlanningPage extends ConsumerStatefulWidget {
  const PlanningPage({super.key});

  @override
  ConsumerState<PlanningPage> createState() => _PlanningPageState();
}

class _PlanningPageState extends ConsumerState<PlanningPage> {
  late DateTime _month = monthStart(ref.read(todayProvider));

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(financeStoreProvider);
    final today = ref.watch(todayProvider);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Planejamento'),
          bottom: const TabBar(tabs: [Tab(text: 'Orçamento'), Tab(text: 'Metas')]),
        ),
        body: store.when(
          loading: () => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
          error: (_, _) => Center(
            child: OutlinedButton(
              onPressed: () => ref.read(financeStoreProvider.notifier).reload(),
              child: const Text('Tentar novamente'),
            ),
          ),
          data: (s) => TabBarView(
            children: [
              _BudgetTab(
                snapshot: s,
                month: _month,
                currentMonth: monthStart(today),
                onMonth: (m) => setState(() => _month = m),
              ),
              _GoalsTab(snapshot: s, today: today),
            ],
          ),
        ),
      ),
    );
  }
}

class _BudgetTab extends ConsumerWidget {
  const _BudgetTab({required this.snapshot, required this.month, required this.currentMonth, required this.onMonth});

  final FinanceSnapshot snapshot;
  final DateTime month;
  final DateTime currentMonth;
  final ValueChanged<DateTime> onMonth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final pct = snapshot.settings.budgetAlertPercent;
    final lines = budgetLines(snapshot, month);
    final alerts = lines.where((l) => l.level(pct) != BudgetLevel.ok).toList();
    final previous = addMonths(month, -1, anchorDay: 1);
    final toCopy = budgetsToCopy(snapshot, from: previous, to: month, newId: FinanceStore.newId);

    Future<void> copy() async {
      try {
        await ref.read(financeStoreProvider.notifier).saveBudgets(toCopy);
        if (context.mounted) showMessage(context, '${toCopy.length} orçamento(s) copiado(s) de ${formatMonthYear(previous)}.');
      } catch (e) {
        if (context.mounted) showMessage(context, dbErrorMessage(e));
      }
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        MonthNavigator(month: month, currentMonth: currentMonth, onChanged: onMonth),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: () => showBudgetForm(context, month: month),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Definir limite'),
            ),
            OutlinedButton.icon(
              onPressed: toCopy.isEmpty ? null : copy,
              icon: const Icon(Icons.copy_all_outlined, size: 18),
              label: Text('Copiar de ${formatMonthShort(previous)}'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (alerts.isNotEmpty)
          Card(
            color: context.finance.warning.withValues(alpha: 0.08),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.warning_amber_rounded, color: context.finance.warning),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      alerts
                          .map((l) => '${l.label}: ${formatPercent(l.fraction * 100, decimals: 0)} do limite'
                              '${l.level(pct) == BudgetLevel.exceeded ? ' (ultrapassado)' : ''}')
                          .join('\n'),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (alerts.isNotEmpty) const SizedBox(height: 12),
        if (lines.isEmpty)
          const Card(
            child: EmptyHint(
              icon: Icons.flag_outlined,
              text: 'Nenhum limite neste mês.\nDefina um total e/ou limites por categoria.',
            ),
          )
        else
          Card(
            child: Column(
              children: [
                for (var i = 0; i < lines.length; i++) ...[
                  if (i > 0) const Divider(),
                  _BudgetRow(line: lines[i], alertPercent: pct, month: month),
                ],
              ],
            ),
          ),
        const SizedBox(height: 8),
        Text(
          'Alerta a partir de $pct% do limite (ajuste em Configurações).',
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _BudgetRow extends StatelessWidget {
  const _BudgetRow({required this.line, required this.alertPercent, required this.month});

  final BudgetLine line;
  final int alertPercent;
  final DateTime month;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final level = line.level(alertPercent);
    final color = budgetColor(context, level);
    return InkWell(
      onTap: () => showBudgetForm(context, month: month, budget: line.budget),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    line.label,
                    overflow: TextOverflow.ellipsis,
                    style: line.isTotal ? theme.textTheme.titleSmall : theme.textTheme.bodyMedium,
                  ),
                ),
                Text(
                  formatPercent(line.fraction * 100, decimals: 0),
                  style: theme.textTheme.bodyMedium?.copyWith(color: color, fontFeatures: kTabularFigures),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: line.fraction.clamp(0, 1).toDouble(),
                minHeight: 6,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                color: color,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Gasto ${line.spent.format()} de ${line.limit.format()} · '
              '${line.remaining.isNegative ? 'passou ${(-line.remaining).format()}' : 'resta ${line.remaining.format()}'}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: level == BudgetLevel.ok ? theme.colorScheme.onSurfaceVariant : color,
                fontFeatures: kTabularFigures,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GoalsTab extends StatelessWidget {
  const _GoalsTab({required this.snapshot, required this.today});

  final FinanceSnapshot snapshot;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final balances = BalanceService.balances(snapshot.accounts, snapshot.entries, asOf: today);
    final goals = snapshot.goals.where((g) => !g.isArchived).toList();
    final archived = snapshot.goals.where((g) => g.isArchived).toList();
    GoalProgress progressOf(g) =>
        GoalService.progress(g, contributions: snapshot.goalContributions, accountBalances: balances, today: today);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: () => showGoalForm(context),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Nova meta'),
          ),
        ),
        const SizedBox(height: 12),
        if (goals.isEmpty)
          const Card(child: EmptyHint(icon: Icons.savings_outlined, text: 'Nenhuma meta cadastrada.'))
        else
          for (final g in goals) ...[
            Builder(builder: (context) {
              final p = progressOf(g);
              final contributions = snapshot.goalContributions.where((c) => c.goalId == g.id).toList()
                ..sort((a, b) => b.contributedOn.compareTo(a.contributedOn));
              final linked = g.accountId == null ? null : snapshot.account(g.accountId);
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(g.name, style: theme.textTheme.titleSmall),
                                Text(
                                  [
                                    g.kind.label,
                                    if (g.targetOn != null) 'até ${formatDateBr(g.targetOn!)}',
                                    if (linked != null) 'saldo de ${linked.name}',
                                  ].join(' · '),
                                  style: muted,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Editar meta',
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            onPressed: () => showGoalForm(context, goal: g),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: p.fraction,
                          minHeight: 8,
                          backgroundColor: theme.colorScheme.surfaceContainerHighest,
                          color: p.isCompleted ? context.finance.positive : theme.colorScheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        [
                          '${p.current.format()} de ${p.target.format()} (${formatPercent(p.fraction * 100, decimals: 0)})',
                          if (p.isCompleted) 'concluída',
                          if (!p.isCompleted && p.monthlyNeeded != null)
                            'guardar ${p.monthlyNeeded!.format()}/mês por ${p.monthsLeft} ${p.monthsLeft == 1 ? 'mês' : 'meses'}',
                          if (!p.isCompleted && p.monthlyNeeded == null) 'faltam ${p.remaining.format()}',
                        ].join(' · '),
                        style: muted?.copyWith(fontFeatures: kTabularFigures),
                      ),
                      if (linked == null) ...[
                        const SizedBox(height: 10),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: OutlinedButton.icon(
                            onPressed: () => showContributionForm(context, goal: g),
                            icon: const Icon(Icons.savings_outlined, size: 18),
                            label: const Text('Guardar / retirar'),
                          ),
                        ),
                        for (final c in contributions.take(5))
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(formatDateBr(c.contributedOn)),
                            subtitle: c.notes == null ? null : Text(c.notes!, overflow: TextOverflow.ellipsis),
                            trailing: MoneyText(c.amount, colorize: true, showPlus: true),
                            onTap: () => showContributionForm(context, goal: g, contribution: c),
                          ),
                      ],
                    ],
                  ),
                ),
              );
            }),
            const SizedBox(height: 12),
          ],
        if (archived.isNotEmpty)
          Card(
            child: ExpansionTile(
              shape: const Border(),
              title: Text('Arquivadas (${archived.length})', style: theme.textTheme.bodyMedium),
              children: [
                for (final g in archived)
                  ListTile(title: Text(g.name), onTap: () => showGoalForm(context, goal: g)),
              ],
            ),
          ),
      ],
    );
  }
}
