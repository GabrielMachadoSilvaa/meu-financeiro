import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../../core/widgets/finance_widgets.dart';
import '../../core/widgets/form_fields.dart';
import '../../core/widgets/month_navigator.dart';
import '../../data/finance_store.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/ledger_entry.dart';
import '../../domain/models/snapshot.dart';
import '../../domain/services/balances.dart';
import '../entries/entry_form.dart';
import 'account_form.dart';
import 'transfer_form.dart';

/// Histórico de uma conta: saldo, entradas, saídas e transferências do mês.
class AccountDetailPage extends ConsumerStatefulWidget {
  const AccountDetailPage({super.key, required this.accountId});

  final String accountId;

  @override
  ConsumerState<AccountDetailPage> createState() => _AccountDetailPageState();
}

class _AccountDetailPageState extends ConsumerState<AccountDetailPage> {
  late DateTime _month = monthStart(ref.read(todayProvider));

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(financeStoreProvider).value;
    final today = ref.watch(todayProvider);
    final account = snapshot?.account(widget.accountId);
    if (snapshot != null && account == null) {
      // A conta foi excluída (nesta tela ou em outro aparelho): volta para a lista.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).maybePop();
      });
    }
    if (snapshot == null || account == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: snapshot == null
              ? const CircularProgressIndicator(strokeWidth: 2)
              : const Text('Esta conta não existe mais.'),
        ),
      );
    }

    final theme = Theme.of(context);
    final balance = BalanceService.balanceOf(account, snapshot.entries, asOf: today);
    final from = _month;
    final to = monthEnd(_month);
    final activity = AccountActivity.of(account.id, snapshot.entries, from: from, to: to);
    final movements = snapshot.entries
        .where((e) =>
            e.isPaid &&
            !e.paidOn!.isBefore(from) &&
            !e.paidOn!.isAfter(to) &&
            !BalanceService.effectOn(e, account.id).isZero)
        .toList()
      ..sort((a, b) => b.paidOn!.compareTo(a.paidOn!));
    final pending = snapshot.entries.where((e) => e.isPending && e.accountId == account.id).toList()
      ..sort((a, b) => (a.dueOn ?? a.occurredOn).compareTo(b.dueOn ?? b.occurredOn));

    return Scaffold(
      appBar: AppBar(
        title: Text(account.name),
        actions: [
          IconButton(
            tooltip: 'Transferir desta conta',
            icon: const Icon(Icons.swap_horiz_rounded),
            onPressed: () => showTransferForm(context, fromAccountId: account.id),
          ),
          IconButton(
            tooltip: 'Editar conta',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => showAccountForm(context, account: account),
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
                  Text('Saldo atual', style: theme.textTheme.bodySmall),
                  const SizedBox(height: 6),
                  MoneyText(balance, style: theme.textTheme.headlineMedium),
                  const SizedBox(height: 4),
                  Text(
                    [
                      account.type.label,
                      if (account.institution != null) account.institution!,
                      'saldo inicial ${account.initialBalance.format()} em ${formatDateBr(account.initialBalanceOn)}',
                    ].join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          MonthNavigator(
            month: _month,
            currentMonth: monthStart(today),
            onChanged: (m) => setState(() => _month = m),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _Stat('Entradas', activity.inflows),
              _Stat('Saídas', -activity.outflows),
              _Stat('Transf. recebidas', activity.transfersIn),
              _Stat('Transf. enviadas', -activity.transfersOut),
            ],
          ),
          const SizedBox(height: 16),
          SectionCard(
            title: 'Movimentações',
            subtitle: 'Efetivadas em ${formatMonthYear(_month)}',
            child: movements.isEmpty
                ? const EmptyHint(height: 100, text: 'Nenhuma movimentação neste mês.')
                : Column(
                    children: [
                      for (final e in movements)
                        _MovementRow(entry: e, accountId: account.id, snapshot: snapshot),
                    ],
                  ),
          ),
          if (pending.isNotEmpty) ...[
            const SizedBox(height: 16),
            SectionCard(
              title: 'Previstos nesta conta',
              subtitle: 'Contas a pagar e a receber ainda pendentes',
              child: Column(
                children: [
                  for (final e in pending) _MovementRow(entry: e, accountId: account.id, snapshot: snapshot),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);

  final String label;
  final Money value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 150),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              const SizedBox(height: 4),
              MoneyText(value, colorize: true, style: theme.textTheme.titleSmall),
            ],
          ),
        ),
      ),
    );
  }
}

class _MovementRow extends StatelessWidget {
  const _MovementRow({required this.entry, required this.accountId, required this.snapshot});

  final LedgerEntry entry;
  final String accountId;
  final FinanceSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final e = entry;
    final signed = e.isPaid
        ? BalanceService.effectOn(e, accountId)
        : (e.countsAsIncome ? e.amount : -e.amount);
    final String detail = switch (e.kind) {
      EntryKind.transfer => e.accountId == accountId
          ? 'Para ${snapshot.account(e.toAccountId)?.name ?? 'outra conta'}'
          : 'De ${snapshot.account(e.accountId)?.name ?? 'outra conta'}',
      EntryKind.cardPayment => 'Pagamento de fatura · ${snapshot.card(e.cardId)?.name ?? 'cartão'}',
      _ => snapshot.category(e.categoryId)?.name ?? e.kind.label,
    };
    final date = e.isPaid ? e.paidOn! : (e.dueOn ?? e.occurredOn);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _open(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.description, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
                  Text(
                    '${formatDateBr(date)}${e.isPending ? ' (previsto)' : ''} · $detail',
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            MoneyText(signed, colorize: true, showPlus: true, style: theme.textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }

  void _open(BuildContext context) {
    switch (entry.kind) {
      case EntryKind.transfer:
        showTransferForm(context, transfer: entry);
      case EntryKind.income:
      case EntryKind.expense:
        showEntryForm(context, entry: entry);
      default:
        showMessage(context, 'Este lançamento é editado no módulo de ${entry.kind == EntryKind.cardPayment ? 'cartões' : 'investimentos'}.');
    }
  }
}
