import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/finance_widgets.dart';
import '../../data/finance_store.dart';
import '../../domain/models/enums.dart';
import '../../domain/services/investments.dart';
import 'investment_forms.dart';

/// Posição de um investimento, movimentações e valores informados.
class InvestmentDetailPage extends ConsumerWidget {
  const InvestmentDetailPage({super.key, required this.investmentId});

  final String investmentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(financeStoreProvider).value;
    final today = ref.watch(todayProvider);
    final inv = s?.investments.where((i) => i.id == investmentId).firstOrNull;
    if (s != null && inv == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) Navigator.of(context).maybePop();
      });
    }
    if (s == null || inv == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator(strokeWidth: 2)));
    }

    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final p = InvestmentService.position(inv, s.entries, s.investmentValuations, asOf: today);
    final moves = s.entries.where((e) => e.investmentId == inv.id).toList()
      ..sort((a, b) => b.occurredOn.compareTo(a.occurredOn));
    final vals = s.investmentValuations.where((v) => v.investmentId == inv.id).toList()
      ..sort((a, b) => b.valuedOn.compareTo(a.valuedOn));
    final ret = p.returnPercent;

    Widget figure(String label, Widget value) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [Text(label, style: muted), DefaultTextStyle.merge(style: theme.textTheme.titleSmall, child: value)],
        );

    return Scaffold(
      appBar: AppBar(
        title: Text(inv.name),
        actions: [
          IconButton(
            tooltip: 'Editar investimento',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => showInvestmentForm(context, investment: inv),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Valor atual', style: theme.textTheme.bodySmall),
                  const SizedBox(height: 4),
                  MoneyText(p.currentValue, style: theme.textTheme.headlineMedium),
                  Text(
                    p.hasValuation
                        ? 'Informado em ${formatDateBr(p.lastValuationOn!)}, ajustado pelas movimentações posteriores.'
                        : 'Sem valor de mercado informado: mostrando o valor aplicado.',
                    style: p.hasValuation ? muted : muted?.copyWith(color: context.finance.warning),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 28,
                    runSpacing: 12,
                    children: [
                      figure('Aplicado na posição', MoneyText(p.costBasis)),
                      figure('Total aportado', MoneyText(p.contributed)),
                      figure('Resgatado', MoneyText(p.redeemed)),
                      figure('Rendimentos recebidos', MoneyText(p.totalYields)),
                      figure('Lucro/prejuízo', MoneyText(p.profit, colorize: true, showPlus: true)),
                      figure(
                        'Rentabilidade acumulada',
                        Text(ret == null ? '—' : formatPercent(ret), style: const TextStyle(fontFeatures: kTabularFigures)),
                      ),
                      if (p.quantity != null) figure('Quantidade', Text(formatDecimalBr(p.quantity!))),
                      if (p.averagePrice != null)
                        figure('Preço médio', MoneyText(Money.fromDecimal(p.averagePrice!))),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () => showMovementForm(context, investment: inv, kind: EntryKind.investContribution),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Aporte'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => showMovementForm(context, investment: inv, kind: EntryKind.investRedemption),
                        icon: const Icon(Icons.remove_rounded, size: 18),
                        label: const Text('Resgate'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => showMovementForm(context, investment: inv, kind: EntryKind.investYield),
                        icon: const Icon(Icons.trending_up_rounded, size: 18),
                        label: const Text('Rendimento'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => showValuationForm(context, investment: inv, quantity: p.quantity),
                        icon: const Icon(Icons.edit_note_rounded, size: 18),
                        label: const Text('Atualizar valor'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'Movimentações',
            child: moves.isEmpty
                ? const EmptyHint(height: 90, text: 'Nenhum aporte, resgate ou rendimento.')
                : Column(
                    children: [
                      for (final m in moves)
                        _Row(
                          title: m.kind.label +
                              (m.quantity == null ? '' : ' · ${formatDecimalBr(m.quantity!)} un.'),
                          subtitle: '${formatDateBr(m.occurredOn)} · '
                              '${m.accountId == null ? 'sem conta' : (s.account(m.accountId)?.name ?? '')}',
                          amount: m.kind == EntryKind.investRedemption ? -m.amount : m.amount,
                          onTap: () => showMovementForm(context, investment: inv, kind: m.kind, movement: m),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'Valores de mercado informados',
            child: vals.isEmpty
                ? const EmptyHint(height: 90, text: 'Nenhum valor informado ainda.')
                : Column(
                    children: [
                      for (final v in vals)
                        _Row(
                          title: formatDateBr(v.valuedOn),
                          subtitle: v.notes ?? 'valor total da posição',
                          amount: v.marketValue,
                          plain: true,
                          onTap: () => showValuationForm(context, investment: inv, valuation: v, quantity: p.quantity),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.title, required this.subtitle, required this.amount, this.onTap, this.plain = false});

  final String title;
  final String subtitle;
  final Money amount;
  final VoidCallback? onTap;

  /// Sem sinal/cor (valores informados).
  final bool plain;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
                  Text(
                    subtitle,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            MoneyText(amount, showPlus: !plain, style: theme.textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}
