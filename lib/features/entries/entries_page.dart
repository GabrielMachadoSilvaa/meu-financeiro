import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/category_icons.dart';
import '../../core/widgets/finance_widgets.dart';
import '../../core/widgets/form_fields.dart';
import '../../core/widgets/month_navigator.dart';
import '../../data/finance_store.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/ledger_entry.dart';
import '../../domain/models/snapshot.dart';
import 'entry_actions.dart';
import 'entry_form.dart';

enum _StatusFilter { all, paid, pending }

/// Remove acentos e caixa para a busca ("Água" encontra "agua").
String _norm(String s) {
  const from = 'áàâãäéèêëíìîïóòôõöúùûüçÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇ';
  const to = 'aaaaaeeeeiiiiooooouuuucAAAAAEEEEIIIIOOOOOUUUUC';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = from.indexOf(ch);
    b.write(i >= 0 ? to[i] : ch);
  }
  return b.toString().toLowerCase();
}

/// Lista de receitas ou despesas, com filtros e totais do período.
class EntriesPage extends ConsumerStatefulWidget {
  const EntriesPage({super.key, required this.kind});

  final CategoryKind kind;

  @override
  ConsumerState<EntriesPage> createState() => _EntriesPageState();
}

class _EntriesPageState extends ConsumerState<EntriesPage> {
  late DateTime _month = monthStart(ref.read(todayProvider));
  final _search = TextEditingController();
  String? _categoryId;

  /// `a:ID` para conta, `c:ID` para cartão.
  String? _source;
  _StatusFilter _status = _StatusFilter.all;

  bool get _income => widget.kind == CategoryKind.income;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<LedgerEntry> _filter(FinanceSnapshot s) {
    final from = _month;
    final to = monthEnd(_month);
    final q = _norm(_search.text.trim());
    return s.entries.where((e) {
      if (_income ? !e.countsAsIncome : !e.countsAsExpense) return false;
      final c = e.competenceOn;
      if (c.isBefore(from) || c.isAfter(to)) return false;
      if (_categoryId != null && e.categoryId != _categoryId) return false;
      if (_source != null) {
        final id = _source!.substring(2);
        if (_source!.startsWith('a:') && e.accountId != id) return false;
        if (_source!.startsWith('c:') && e.cardId != id) return false;
      }
      if (_status == _StatusFilter.paid && !e.isPaid) return false;
      if (_status == _StatusFilter.pending && !e.isPending) return false;
      if (q.isNotEmpty && !_norm(e.description).contains(q)) return false;
      return true;
    }).toList()
      ..sort((a, b) {
        final byComp = b.competenceOn.compareTo(a.competenceOn);
        return byComp != 0 ? byComp : b.occurredOn.compareTo(a.occurredOn);
      });
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(financeStoreProvider);
    final today = ref.watch(todayProvider);
    final wide = MediaQuery.sizeOf(context).width >= 720;
    final title = _income ? 'Receitas' : 'Despesas';
    final addLabel = _income ? 'Nova receita' : 'Nova despesa';
    void add() => showEntryForm(context, kind: widget.kind);

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (wide)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: FilledButton.icon(
                onPressed: add,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(addLabel),
              ),
            ),
        ],
      ),
      floatingActionButton: wide
          ? null
          : FloatingActionButton(tooltip: addLabel, onPressed: add, child: const Icon(Icons.add_rounded)),
      body: store.when(
        loading: () => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        error: (_, _) => Center(
          child: OutlinedButton(
            onPressed: () => ref.read(financeStoreProvider.notifier).reload(),
            child: const Text('Tentar novamente'),
          ),
        ),
        data: (s) {
          final items = _filter(s);
          final total = Money.sum(items.map((e) => e.amount));
          final pending = Money.sum(items.where((e) => e.isPending).map((e) => e.amount));
          final hasCard = items.any((e) => e.cardId != null);
          final theme = Theme.of(context);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
            children: [
              MonthNavigator(
                month: _month,
                currentMonth: monthStart(today),
                onChanged: (m) => setState(() => _month = m),
              ),
              const SizedBox(height: 8),
              _filters(s),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Wrap(
                    spacing: 32,
                    runSpacing: 12,
                    children: [
                      _SummaryValue(label: 'Total no período', value: total),
                      _SummaryValue(label: _income ? 'Recebido' : 'Pago', value: total - pending),
                      _SummaryValue(label: _income ? 'A receber' : 'A pagar', value: pending),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (items.isEmpty)
                Card(
                  child: EmptyHint(
                    text: s.categories.isEmpty
                        ? 'Nenhuma categoria cadastrada.'
                        : 'Nenhuma ${_income ? 'receita' : 'despesa'} encontrada neste período.',
                  ),
                )
              else
                Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < items.length; i++) ...[
                        if (i > 0) const Divider(),
                        _EntryTile(entry: items[i], snapshot: s, today: today),
                      ],
                    ],
                  ),
                ),
              if (hasCard)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Compras no cartão aparecem no mês da fatura em que entram.',
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _filters(FinanceSnapshot s) {
    final categories = s.categories.where((c) => c.kind == widget.kind).toList();
    final sources = <DropdownMenuItem<String?>>[
      const DropdownMenuItem(value: null, child: Text('Todas as contas')),
      for (final a in s.accounts) DropdownMenuItem(value: 'a:${a.id}', child: Text(a.name)),
      if (!_income)
        for (final c in s.cards) DropdownMenuItem(value: 'c:${c.id}', child: Text('Cartão ${c.name}')),
    ];
    const fieldWidth = 220.0;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: fieldWidth,
          child: TextField(
            controller: _search,
            decoration: const InputDecoration(
              isDense: true,
              hintText: 'Buscar descrição',
              prefixIcon: Icon(Icons.search_rounded, size: 18),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        SizedBox(
          width: fieldWidth,
          child: DropdownButtonFormField<String?>(
            initialValue: _categoryId,
            isExpanded: true,
            decoration: const InputDecoration(isDense: true),
            items: [
              const DropdownMenuItem(value: null, child: Text('Todas as categorias')),
              for (final c in categories)
                DropdownMenuItem(value: c.id, child: Text(c.name, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() => _categoryId = v),
          ),
        ),
        SizedBox(
          width: fieldWidth,
          child: DropdownButtonFormField<String?>(
            initialValue: _source,
            isExpanded: true,
            decoration: const InputDecoration(isDense: true),
            items: sources,
            onChanged: (v) => setState(() => _source = v),
          ),
        ),
        SegmentedButton<_StatusFilter>(
          showSelectedIcon: false,
          segments: [
            const ButtonSegment(value: _StatusFilter.all, label: Text('Todas')),
            ButtonSegment(value: _StatusFilter.paid, label: Text(_income ? 'Recebidas' : 'Pagas')),
            const ButtonSegment(value: _StatusFilter.pending, label: Text('Pendentes')),
          ],
          selected: {_status},
          onSelectionChanged: (v) => setState(() => _status = v.first),
        ),
      ],
    );
  }
}

class _SummaryValue extends StatelessWidget {
  const _SummaryValue({required this.label, required this.value});

  final String label;
  final Money value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 2),
        MoneyText(value, style: theme.textTheme.titleMedium),
      ],
    );
  }
}

enum _Action { edit, settle, delete }

class _EntryTile extends ConsumerWidget {
  const _EntryTile({required this.entry, required this.snapshot, required this.today});

  final LedgerEntry entry;
  final FinanceSnapshot snapshot;
  final DateTime today;

  bool get _editable => entry.kind == EntryKind.income || entry.kind == EntryKind.expense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final e = entry;
    final category = snapshot.category(e.categoryId);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    final parts = <String>[
      category?.name ?? (e.kind == EntryKind.investYield ? 'Rendimento de investimento' : 'Sem categoria'),
      if (e.cardId != null)
        'Cartão ${snapshot.card(e.cardId)?.name ?? ''}'.trim()
      else if (e.accountId != null)
        snapshot.account(e.accountId)?.name ?? '',
    ];
    final String when;
    var overdue = false;
    if (e.cardId != null) {
      when = 'compra ${formatDateBr(e.occurredOn)} · fatura ${formatDateBr(e.invoiceDueOn!)}';
    } else if (e.isPending) {
      final due = e.dueOn ?? e.occurredOn;
      overdue = due.isBefore(today);
      when = '${overdue ? 'venceu' : 'vence'} ${formatDateBr(due)}';
    } else {
      when = formatDateBr(e.paidOn!);
    }

    return InkWell(
      onTap: () => _open(context),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(categoryIcon(category?.icon), size: 18, color: theme.colorScheme.onSurface),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(child: Text(e.description, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium)),
                      if (e.installmentNumber != null) ...[
                        const SizedBox(width: 6),
                        Text('${e.installmentNumber}/${e.installmentCount}', style: muted),
                      ],
                      if (e.recurrenceId != null) ...[
                        const SizedBox(width: 6),
                        Icon(Icons.repeat_rounded, size: 14, color: theme.colorScheme.onSurfaceVariant),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${parts.where((p) => p.isNotEmpty).join(' · ')} · $when',
                    overflow: TextOverflow.ellipsis,
                    style: overdue ? muted?.copyWith(color: context.finance.negative) : muted,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                MoneyText(
                  e.amount,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: e.countsAsIncome ? context.finance.positive : null,
                  ),
                ),
                if (e.isPending)
                  Text(e.kind == EntryKind.income ? 'a receber' : 'a pagar', style: muted),
              ],
            ),
            if (_editable)
              PopupMenuButton<_Action>(
                tooltip: 'Ações',
                icon: const Icon(Icons.more_vert_rounded, size: 18),
                onSelected: (a) => switch (a) {
                  _Action.edit => _open(context),
                  _Action.settle => settleEntryFlow(context, ref, e),
                  _Action.delete => deleteEntryFlow(context, ref, e),
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: _Action.edit, child: Text('Editar')),
                  if (e.isPending)
                    PopupMenuItem(
                      value: _Action.settle,
                      child: Text(e.kind == EntryKind.income ? 'Marcar como recebida' : 'Marcar como paga'),
                    ),
                  const PopupMenuItem(value: _Action.delete, child: Text('Excluir')),
                ],
              )
            else
              const SizedBox(width: 40),
          ],
        ),
      ),
    );
  }

  void _open(BuildContext context) {
    if (_editable) {
      showEntryForm(context, entry: entry);
    } else {
      showMessage(context, 'Rendimentos são editados no módulo de investimentos.');
    }
  }
}
