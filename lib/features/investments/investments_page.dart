import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/finance_widgets.dart';
import '../../data/finance_store.dart';
import '../../domain/services/dashboard.dart';
import '../../domain/services/investments.dart';
import '../../domain/services/patrimony.dart';
import '../dashboard/dashboard_charts.dart';
import 'investment_detail_page.dart';
import 'investment_forms.dart';

/// Carteira de investimentos: valor atual, resultado, distribuição e evolução.
class InvestmentsPage extends ConsumerWidget {
  const InvestmentsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(financeStoreProvider);
    final today = ref.watch(todayProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Investimentos')),
      body: store.when(
        loading: () => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        error: (_, _) => Center(
          child: OutlinedButton(
            onPressed: () => ref.read(financeStoreProvider.notifier).reload(),
            child: const Text('Tentar novamente'),
          ),
        ),
        data: (s) {
          final theme = Theme.of(context);
          final active = s.investments.where((i) => !i.isArchived).toList();
          final archived = s.investments.where((i) => i.isArchived).toList();
          final positions = InvestmentService.positions(active, s.entries, s.investmentValuations, asOf: today);
          final value = InvestmentService.totalValue(positions);
          final cost = InvestmentService.totalCost(positions);
          final profit = Money.sum(positions.map((p) => p.profit));
          final contributed = Money.sum(positions.map((p) => p.contributed));
          final withoutValue = positions.where((p) => !p.hasValuation && p.currentValue.isPositive).length;
          final alloc = InvestmentService.allocation(positions).entries.toList()
            ..sort((a, b) => b.value.compareTo(a.value));
          final series = [
            for (final n in PatrimonyService.monthly(
              s,
              fromMonth: addMonths(monthStart(today), -11, anchorDay: 1),
              toMonth: today,
              today: today,
            ))
              MonthValue(monthStart(n.date), n.investments),
          ];
          final wide = MediaQuery.sizeOf(context).width >= 1000;

          final charts = [
            SectionCard(
              title: 'Distribuição da carteira',
              child: alloc.isEmpty
                  ? const EmptyHint(height: 120, text: 'Sem posições com valor.')
                  : CategoryDonut(slices: [for (final a in alloc) CategorySlice(a.key.label, a.value)]),
            ),
            SectionCard(
              title: 'Evolução mensal',
              subtitle: 'Valor da carteira nos últimos 12 meses',
              child: MonthlyLineChart.hasData(series)
                  ? MonthlyLineChart(points: series)
                  : const EmptyHint(height: 120, text: 'Sem histórico ainda.'),
            ),
          ];

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Patrimônio investido', style: theme.textTheme.bodySmall),
                      const SizedBox(height: 6),
                      MoneyText(value, style: theme.textTheme.headlineMedium),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 28,
                        runSpacing: 10,
                        children: [
                          _Figure('Aplicado', MoneyText(cost)),
                          _Figure('Lucro/prejuízo', MoneyText(profit, colorize: true, showPlus: true)),
                          _Figure(
                            'Rentabilidade acumulada',
                            Text(
                              contributed.isZero ? '—' : formatPercent(profit.cents / contributed.cents * 100),
                              style: TextStyle(
                                fontFeatures: kTabularFigures,
                                color: profit.isNegative
                                    ? context.finance.negative
                                    : (profit.isPositive ? context.finance.positive : null),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (withoutValue > 0) ...[
                        const SizedBox(height: 12),
                        Text(
                          '$withoutValue investimento(s) sem valor de mercado informado: '
                          'aparecem pelo valor aplicado.',
                          style: theme.textTheme.bodySmall?.copyWith(color: context.finance.warning),
                        ),
                      ],
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () => showInvestmentForm(context),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Novo investimento'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (positions.isEmpty)
                const Card(child: EmptyHint(icon: Icons.show_chart_rounded, text: 'Nenhum investimento cadastrado.'))
              else
                Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < positions.length; i++) ...[
                        if (i > 0) const Divider(),
                        _PositionTile(position: positions[i]),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: 16),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [Expanded(child: charts[0]), const SizedBox(width: 16), Expanded(child: charts[1])],
                )
              else
                for (final c in charts) ...[c, const SizedBox(height: 16)],
              if (archived.isNotEmpty) ...[
                const SizedBox(height: 16),
                Card(
                  child: ExpansionTile(
                    shape: const Border(),
                    title: Text('Arquivados (${archived.length})', style: theme.textTheme.bodyMedium),
                    children: [
                      for (final inv in archived)
                        ListTile(
                          title: Text(inv.name),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(builder: (_) => InvestmentDetailPage(investmentId: inv.id)),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value);

  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        DefaultTextStyle.merge(style: theme.textTheme.titleSmall, child: value),
      ],
    );
  }
}

class _PositionTile extends StatelessWidget {
  const _PositionTile({required this.position});

  final InvestmentPosition position;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = position;
    final inv = p.investment;
    final ret = p.returnPercent;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: Icon(investmentTypeIcon(inv.type)),
      title: Text(inv.name, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [
          inv.type.label,
          if (inv.institution != null) inv.institution!,
          p.hasValuation ? 'valor de ${formatDateBr(p.lastValuationOn!)}' : 'sem valor informado',
        ].join(' · '),
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          MoneyText(p.currentValue, style: theme.textTheme.titleSmall),
          Text(
            ret == null ? '—' : '${ret >= 0 ? '+' : ''}${formatPercent(ret)}',
            style: theme.textTheme.bodySmall?.copyWith(
              fontFeatures: kTabularFigures,
              color: p.profit.isNegative
                  ? context.finance.negative
                  : (p.profit.isPositive ? context.finance.positive : theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => InvestmentDetailPage(investmentId: inv.id)),
      ),
    );
  }
}
