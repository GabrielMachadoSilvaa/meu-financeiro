import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/money.dart';
import '../../core/widgets/finance_widgets.dart';
import '../../data/finance_store.dart';
import '../../domain/models/entities.dart';
import '../../domain/services/balances.dart';
import 'account_detail_page.dart';
import 'account_form.dart';
import 'transfer_form.dart';

/// Contas financeiras: saldos atuais, cadastro e transferências.
class AccountsPage extends ConsumerWidget {
  const AccountsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(financeStoreProvider);
    final today = ref.watch(todayProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Contas bancárias')),
      body: store.when(
        loading: () => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        error: (_, _) => Center(
          child: OutlinedButton(
            onPressed: () => ref.read(financeStoreProvider.notifier).reload(),
            child: const Text('Tentar novamente'),
          ),
        ),
        data: (s) {
          final balances = BalanceService.balances(s.accounts, s.entries, asOf: today);
          final active = s.accounts.where((a) => !a.isArchived).toList();
          final archived = s.accounts.where((a) => a.isArchived).toList();
          final total = BalanceService.totalAvailable(s.accounts, balances);
          final all = Money.sum(active.map((a) => balances[a.id] ?? Money.zero));
          final theme = Theme.of(context);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Saldo disponível', style: theme.textTheme.bodySmall),
                      const SizedBox(height: 6),
                      MoneyText(total, style: theme.textTheme.headlineMedium),
                      if (all != total) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Somando todas as contas ativas: ${all.format()}',
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: () => showAccountForm(context),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('Nova conta'),
                          ),
                          OutlinedButton.icon(
                            onPressed: active.length < 2 ? null : () => showTransferForm(context),
                            icon: const Icon(Icons.swap_horiz_rounded, size: 18),
                            label: const Text('Transferir'),
                          ),
                        ],
                      ),
                      if (active.length < 2)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            'Transferências ficam disponíveis com duas contas ativas.',
                            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (active.isEmpty)
                const Card(
                  child: EmptyHint(
                    icon: Icons.account_balance_outlined,
                    text: 'Nenhuma conta cadastrada.\nComece pela conta corrente que você mais usa.',
                  ),
                )
              else
                Card(
                  child: Column(
                    children: [
                      for (var i = 0; i < active.length; i++) ...[
                        if (i > 0) const Divider(),
                        _AccountTile(account: active[i], balance: balances[active[i].id] ?? Money.zero),
                      ],
                    ],
                  ),
                ),
              if (archived.isNotEmpty) ...[
                const SizedBox(height: 16),
                Card(
                  child: ExpansionTile(
                    shape: const Border(),
                    title: Text('Contas arquivadas (${archived.length})', style: theme.textTheme.bodyMedium),
                    children: [
                      for (final a in archived) _AccountTile(account: a, balance: balances[a.id] ?? Money.zero),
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

class _AccountTile extends StatelessWidget {
  const _AccountTile({required this.account, required this.balance});

  final Account account;
  final Money balance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitle = [account.type.label, if (account.institution != null) account.institution!].join(' · ');
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: Icon(accountTypeIcon(account.type)),
      title: Text(account.name, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle, overflow: TextOverflow.ellipsis),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          MoneyText(
            balance,
            style: theme.textTheme.titleSmall?.copyWith(
              color: balance.isNegative ? context.financeNegative : null,
            ),
          ),
          if (!account.includeInTotals)
            Text('fora do total', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => AccountDetailPage(accountId: account.id)),
      ),
    );
  }
}

extension on BuildContext {
  Color get financeNegative => Theme.of(this).colorScheme.error;
}
