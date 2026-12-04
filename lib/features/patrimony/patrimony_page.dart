import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/finance_widgets.dart';
import '../../data/finance_store.dart';
import '../../domain/models/entities.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/snapshot.dart';
import '../../domain/services/dashboard.dart';
import '../../domain/services/patrimony.dart';
import '../dashboard/dashboard_charts.dart';
import 'patrimony_forms.dart';

/// Patrimônio: composição (ativos − passivos), evolução e bens/dívidas.
class PatrimonyPage extends ConsumerWidget {
  const PatrimonyPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(financeStoreProvider);
    final today = ref.watch(todayProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Patrimônio')),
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
          final nw = PatrimonyService.at(s, today);
          final series = [
            for (final n in PatrimonyService.monthly(
              s,
              fromMonth: addMonths(monthStart(today), -11, anchorDay: 1),
              toMonth: today,
              today: today,
            ))
              MonthValue(monthStart(n.date), n.netWorth),
          ];
          final assets = s.patrimonyItems.where((i) => i.nature == PatrimonyNature.asset && !i.isArchived).toList();
          final debts = s.patrimonyItems.where((i) => i.nature == PatrimonyNature.liability && !i.isArchived).toList();
          final archived = s.patrimonyItems.where((i) => i.isArchived).toList();

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Patrimônio líquido', style: theme.textTheme.bodySmall),
                      const SizedBox(height: 6),
                      MoneyText(nw.netWorth, style: theme.textTheme.headlineMedium),
                      Text(
                        'Ativos ${nw.assets.format()} − passivos ${nw.liabilities.format()}',
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: () => showPatrimonyItemForm(context, nature: PatrimonyNature.asset),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('Novo bem'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => showPatrimonyItemForm(context, nature: PatrimonyNature.liability),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('Nova dívida'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SectionCard(
                title: 'Composição',
                subtitle: 'Calculada a partir de contas, investimentos, cartões, bens e dívidas',
                child: Column(
                  children: [
                    _Line('Contas bancárias', nw.accounts),
                    _Line('Investimentos', nw.investments),
                    _Line('Bens', nw.otherAssets),
                    const Divider(),
                    _Line('Dívida dos cartões', -nw.cardDebt),
                    _Line('Financiamentos e outras dívidas', -nw.otherLiabilities),
                    const Divider(),
                    _Line('Patrimônio líquido', nw.netWorth, strong: true),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SectionCard(
                title: 'Evolução patrimonial',
                subtitle: 'Patrimônio líquido no fim de cada mês',
                child: MonthlyLineChart.hasData(series)
                    ? MonthlyLineChart(points: series)
                    : const EmptyHint(height: 120, text: 'Sem histórico ainda.'),
              ),
              const SizedBox(height: 16),
              _ItemsSection(title: 'Bens', items: assets, snapshot: s, today: today, empty: 'Nenhum bem cadastrado.'),
              const SizedBox(height: 16),
              _ItemsSection(
                title: 'Dívidas e obrigações',
                items: debts,
                snapshot: s,
                today: today,
                empty: 'Nenhuma dívida cadastrada.',
              ),
              if (archived.isNotEmpty) ...[
                const SizedBox(height: 16),
                _ItemsSection(title: 'Arquivados', items: archived, snapshot: s, today: today, empty: ''),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.strong = false});

  final String label;
  final Money value;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = strong ? theme.textTheme.titleSmall : theme.textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          MoneyText(value, style: style?.copyWith(color: value.isNegative ? context.finance.negative : null)),
        ],
      ),
    );
  }
}

class _ItemsSection extends StatelessWidget {
  const _ItemsSection({
    required this.title,
    required this.items,
    required this.snapshot,
    required this.today,
    required this.empty,
  });

  final String title;
  final List<PatrimonyItem> items;
  final FinanceSnapshot snapshot;
  final DateTime today;
  final String empty;

  @override
  Widget build(BuildContext context) => SectionCard(
        title: title,
        child: items.isEmpty
            ? EmptyHint(height: 90, text: empty)
            : Column(
                children: [
                  for (final item in items)
                    _ItemTile(
                      item: item,
                      value: PatrimonyService.itemValueAt(item.id, snapshot.patrimonyValuations, today),
                      lastOn: snapshot.patrimonyValuations
                          .where((v) => v.itemId == item.id && !v.valuedOn.isAfter(today))
                          .map((v) => v.valuedOn)
                          .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a),
                    ),
                ],
              ),
      );
}

class _ItemTile extends StatelessWidget {
  const _ItemTile({required this.item, required this.value, required this.lastOn});

  final PatrimonyItem item;
  final Money value;
  final DateTime? lastOn;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(patrimonyTypeIcon(item.type)),
      title: Text(item.name, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [item.type.label, lastOn == null ? 'sem valor' : 'valor de ${formatDateBr(lastOn!)}'].join(' · '),
        overflow: TextOverflow.ellipsis,
      ),
      trailing: MoneyText(
        item.nature == PatrimonyNature.liability ? -value : value,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: item.nature == PatrimonyNature.liability ? context.finance.negative : null,
        ),
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => PatrimonyItemPage(itemId: item.id)),
      ),
    );
  }
}

/// Histórico de valores de um bem ou dívida.
class PatrimonyItemPage extends ConsumerWidget {
  const PatrimonyItemPage({super.key, required this.itemId});

  final String itemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(financeStoreProvider).value;
    final today = ref.watch(todayProvider);
    final item = s?.patrimonyItems.where((i) => i.id == itemId).firstOrNull;
    if (s != null && item == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) Navigator.of(context).maybePop();
      });
    }
    if (s == null || item == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator(strokeWidth: 2)));
    }
    final theme = Theme.of(context);
    final vals = s.patrimonyValuations.where((v) => v.itemId == item.id).toList()
      ..sort((a, b) => b.valuedOn.compareTo(a.valuedOn));
    final current = PatrimonyService.itemValueAt(item.id, s.patrimonyValuations, today);
    return Scaffold(
      appBar: AppBar(
        title: Text(item.name),
        actions: [
          IconButton(
            tooltip: 'Editar',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => showPatrimonyItemForm(context, nature: item.nature, item: item),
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
                  Text(valueLabel(item.nature), style: theme.textTheme.bodySmall),
                  const SizedBox(height: 6),
                  MoneyText(current, style: theme.textTheme.headlineMedium),
                  Text(
                    [item.type.label, if (item.institution != null) item.institution!].join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => showPatrimonyValueForm(context, item: item),
                    icon: const Icon(Icons.edit_note_rounded, size: 18),
                    label: const Text('Atualizar valor'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'Histórico de valores',
            child: vals.isEmpty
                ? const EmptyHint(height: 90, text: 'Nenhum valor registrado.')
                : Column(
                    children: [
                      for (final v in vals)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(formatDateBr(v.valuedOn)),
                          subtitle: v.notes == null ? null : Text(v.notes!, overflow: TextOverflow.ellipsis),
                          trailing: MoneyText(v.value, style: theme.textTheme.bodyMedium),
                          onTap: () => showPatrimonyValueForm(context, item: item, valuation: v),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
