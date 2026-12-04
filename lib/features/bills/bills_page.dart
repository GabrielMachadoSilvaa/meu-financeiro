import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/finance_widgets.dart';
import '../../core/widgets/form_fields.dart';
import '../../data/db_errors.dart';
import '../../data/finance_store.dart';
import '../../domain/models/entities.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/snapshot.dart';
import '../../domain/services/bills.dart';
import '../../domain/services/totals.dart';
import '../cards/card_detail_page.dart';
import '../cards/card_payment_form.dart';
import '../entries/entry_actions.dart';
import '../entries/entry_form.dart';
import 'recurrence_form.dart';

/// Contas a pagar e a receber, faturas a pagar e regras recorrentes.
class BillsPage extends ConsumerWidget {
  const BillsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(financeStoreProvider);
    final today = ref.watch(todayProvider);
    final wide = MediaQuery.sizeOf(context).width >= 720;

    void newPayable() => showEntryForm(context, kind: CategoryKind.expense, presetPending: true);
    void newReceivable() => showEntryForm(context, kind: CategoryKind.income, presetPending: true);

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Contas a pagar e a receber'),
          actions: [
            if (wide) ...[
              OutlinedButton.icon(
                onPressed: newReceivable,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('A receber'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: newPayable,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('A pagar'),
              ),
              const SizedBox(width: 16),
            ],
          ],
          bottom: const TabBar(tabs: [Tab(text: 'A pagar'), Tab(text: 'A receber'), Tab(text: 'Recorrências')]),
        ),
        floatingActionButton: wide
            ? null
            : FloatingActionButton(
                tooltip: 'Nova conta',
                onPressed: () async {
                  final choice = await choiceDialog<bool>(
                    context,
                    title: 'Nova conta',
                    options: const [(true, 'Conta a pagar'), (false, 'Conta a receber')],
                  );
                  if (choice == true) newPayable();
                  if (choice == false) newReceivable();
                },
                child: const Icon(Icons.add_rounded),
              ),
        body: store.when(
          loading: () => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
          error: (_, _) => Center(
            child: OutlinedButton(
              onPressed: () => ref.read(financeStoreProvider.notifier).reload(),
              child: const Text('Tentar novamente'),
            ),
          ),
          data: (s) {
            final days = s.settings.billReminderDays;
            return TabBarView(
              children: [
                _CommitmentList(
                  items: payables(s, today: today, reminderDays: days),
                  snapshot: s,
                  reminderDays: days,
                  emptyText: 'Nenhuma conta a pagar pendente.',
                ),
                _CommitmentList(
                  items: receivables(s, today: today, reminderDays: days),
                  snapshot: s,
                  reminderDays: days,
                  emptyText: 'Nenhuma conta a receber pendente.',
                ),
                _RecurrenceList(snapshot: s, today: today),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CommitmentList extends StatelessWidget {
  const _CommitmentList({
    required this.items,
    required this.snapshot,
    required this.reminderDays,
    required this.emptyText,
  });

  final List<Commitment> items;
  final FinanceSnapshot snapshot;
  final int reminderDays;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Money total(bool Function(Commitment) test) => Money.sum(items.where(test).map((c) => c.amount));
    final groups = <(String, List<Commitment>)>[
      ('Atrasadas', items.where((c) => c.state == BillState.overdue).toList()),
      ('Vencem hoje', items.where((c) => c.state == BillState.dueToday).toList()),
      ('Próximos $reminderDays dias', items.where((c) => c.state == BillState.dueSoon).toList()),
      ('Depois', items.where((c) => c.state == BillState.upcoming).toList()),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 32,
              runSpacing: 12,
              children: [
                _Total('Atrasado', total((c) => c.state == BillState.overdue), danger: true),
                _Total('Até $reminderDays dias', total((c) => c.state == BillState.dueToday || c.state == BillState.dueSoon)),
                _Total('Total pendente', total((_) => true)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (items.isEmpty) Card(child: EmptyHint(icon: Icons.event_available_outlined, text: emptyText)),
        for (final (title, list) in groups)
          if (list.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 12, 4, 6),
              child: Text(
                '$title (${list.length})',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: title == 'Atrasadas' ? context.finance.negative : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            Card(
              child: Column(
                children: [
                  for (var i = 0; i < list.length; i++) ...[
                    if (i > 0) const Divider(),
                    _CommitmentTile(item: list[i], snapshot: snapshot),
                  ],
                ],
              ),
            ),
          ],
      ],
    );
  }
}

class _Total extends StatelessWidget {
  const _Total(this.label, this.value, {this.danger = false});

  final String label;
  final Money value;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        MoneyText(
          value,
          style: theme.textTheme.titleMedium?.copyWith(
            color: danger && value.isPositive ? context.finance.negative : null,
          ),
        ),
      ],
    );
  }
}

class _CommitmentTile extends ConsumerWidget {
  const _CommitmentTile({required this.item, required this.snapshot});

  final Commitment item;
  final FinanceSnapshot snapshot;

  String get _when => switch (item.state) {
        BillState.overdue =>
          'venceu ${formatDateBr(item.dueOn)} (${-item.daysUntilDue} ${-item.daysUntilDue == 1 ? 'dia' : 'dias'})',
        BillState.dueToday => 'vence hoje',
        _ => 'vence ${formatDateBr(item.dueOn)}',
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final e = item.entry;
    final title = item.isInvoice ? 'Fatura ${item.card!.name}' : e!.description;
    final detail = item.isInvoice
        ? 'cartão de crédito'
        : [
            snapshot.category(e!.categoryId)?.name,
            if (e.accountId != null) snapshot.account(e.accountId)?.name,
            if (e.installmentNumber != null) 'parcela ${e.installmentNumber}/${e.installmentCount}',
            if (e.recurrenceId != null) 'recorrente',
          ].whereType<String>().join(' · ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: [
          Icon(
            item.isInvoice ? Icons.credit_card_outlined : (item.isIncome ? Icons.south_west_rounded : Icons.north_east_rounded),
            size: 20,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
                Text(
                  '$_when · $detail',
                  overflow: TextOverflow.ellipsis,
                  style: item.state == BillState.overdue ? muted?.copyWith(color: context.finance.negative) : muted,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              MoneyText(item.amount, style: theme.textTheme.bodyMedium),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 32),
                ),
                onPressed: () => _settle(context, ref),
                child: Text(item.isIncome ? 'Receber' : 'Pagar'),
              ),
            ],
          ),
          if (!item.isInvoice)
            PopupMenuButton<String>(
              tooltip: 'Ações',
              icon: const Icon(Icons.more_vert_rounded, size: 18),
              onSelected: (a) => a == 'edit' ? showEntryForm(context, entry: e) : deleteEntryFlow(context, ref, e!),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Editar')),
                PopupMenuItem(value: 'delete', child: Text('Excluir')),
              ],
            )
          else
            IconButton(
              tooltip: 'Ver fatura',
              icon: const Icon(Icons.chevron_right_rounded),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => CardDetailPage(cardId: item.card!.id)),
              ),
            ),
        ],
      ),
    );
  }

  void _settle(BuildContext context, WidgetRef ref) {
    if (item.isInvoice) {
      showCardPaymentForm(context, card: item.card!, invoiceDueOn: item.invoice!.dueOn);
    } else {
      settleEntryFlow(context, ref, item.entry!);
    }
  }
}

class _RecurrenceList extends ConsumerWidget {
  const _RecurrenceList({required this.snapshot, required this.today});

  final FinanceSnapshot snapshot;
  final DateTime today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final active = snapshot.recurrences.where((r) => r.isActive).toList()
      ..sort((a, b) => (nextOccurrence(a, today) ?? DateTime.utc(9999)).compareTo(nextOccurrence(b, today) ?? DateTime.utc(9999)));
    final ended = snapshot.recurrences.where((r) => !r.isActive).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        Text(
          'Para criar uma recorrência, lance uma receita ou despesa e escolha a repetição.',
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        if (active.isEmpty)
          const Card(child: EmptyHint(icon: Icons.repeat_rounded, text: 'Nenhuma recorrência ativa.'))
        else
          Card(
            child: Column(
              children: [
                for (var i = 0; i < active.length; i++) ...[
                  if (i > 0) const Divider(),
                  _RecurrenceTile(recurrence: active[i], snapshot: snapshot, today: today),
                ],
              ],
            ),
          ),
        if (ended.isNotEmpty) ...[
          const SizedBox(height: 12),
          Card(
            child: ExpansionTile(
              shape: const Border(),
              title: Text('Encerradas (${ended.length})', style: theme.textTheme.bodyMedium),
              children: [
                for (final r in ended)
                  ListTile(title: Text(r.description), subtitle: Text('${r.frequency.label} · ${r.amount.format()}')),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _RecurrenceTile extends ConsumerWidget {
  const _RecurrenceTile({required this.recurrence, required this.snapshot, required this.today});

  final Recurrence recurrence;
  final FinanceSnapshot snapshot;
  final DateTime today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final r = recurrence;
    final next = nextOccurrence(r, today);
    final where = r.cardId != null
        ? 'cartão ${snapshot.card(r.cardId)?.name ?? ''}'
        : (snapshot.account(r.accountId)?.name ?? 'conta definida ao pagar');
    return ListTile(
      contentPadding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      leading: Icon(r.kind == CategoryKind.income ? Icons.south_west_rounded : Icons.north_east_rounded),
      title: Text(r.description, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [
          r.frequency.label,
          where,
          if (r.autoSettle) 'automático',
          next == null ? 'sem próximas datas' : 'próxima ${formatDateBr(next)}',
        ].join(' · '),
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          MoneyText(r.amount, style: theme.textTheme.bodyMedium),
          PopupMenuButton<String>(
            tooltip: 'Ações',
            icon: const Icon(Icons.more_vert_rounded, size: 18),
            onSelected: (a) => a == 'edit' ? showRecurrenceForm(context, r) : _end(context, ref),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('Editar')),
              PopupMenuItem(value: 'end', child: Text('Encerrar')),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _end(BuildContext context, WidgetRef ref) async {
    final pending = snapshot.entries
        .where((e) => e.recurrenceId == recurrence.id && e.isPending && !(e.dueOn ?? e.occurredOn).isBefore(today))
        .toList();
    final ok = await confirmDialog(
      context,
      title: 'Encerrar recorrência?',
      message: '"${recurrence.description}" deixa de gerar novos lançamentos'
          '${pending.isEmpty ? '' : ' e ${pending.length} pendente(s) de hoje em diante serão excluídos'}. '
          'O que já foi pago continua no histórico.',
      confirmLabel: 'Encerrar',
      destructive: true,
    );
    if (!ok) return;
    try {
      await ref
          .read(financeStoreProvider.notifier)
          .endRecurrence(recurrence, deleteEntryIds: [for (final e in pending) e.id]);
      if (context.mounted) showMessage(context, 'Recorrência encerrada.');
    } catch (e) {
      if (context.mounted) showMessage(context, dbErrorMessage(e));
    }
  }
}
