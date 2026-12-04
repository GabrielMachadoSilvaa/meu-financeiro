import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/finance_widgets.dart';
import '../../data/finance_store.dart';
import '../../domain/models/entities.dart';
import '../../domain/models/snapshot.dart';
import '../../domain/services/card_billing.dart';
import 'card_detail_page.dart';
import 'card_form.dart';

/// Cartões de crédito: fatura atual, limite e acesso às faturas.
class CardsPage extends ConsumerWidget {
  const CardsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(financeStoreProvider);
    final today = ref.watch(todayProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Cartões de crédito')),
      body: store.when(
        loading: () => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        error: (_, _) => Center(
          child: OutlinedButton(
            onPressed: () => ref.read(financeStoreProvider.notifier).reload(),
            child: const Text('Tentar novamente'),
          ),
        ),
        data: (s) {
          final active = s.cards.where((c) => !c.isArchived).toList();
          final archived = s.cards.where((c) => c.isArchived).toList();
          final bills = Money.sum(active.map((c) => CardService.currentBill(c, s.entries, today)));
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
                      Text('Faturas a pagar agora', style: theme.textTheme.bodySmall),
                      const SizedBox(height: 6),
                      MoneyText(bills, style: theme.textTheme.headlineMedium),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () => showCardForm(context),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Novo cartão'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (active.isEmpty)
                const Card(child: EmptyHint(icon: Icons.credit_card_outlined, text: 'Nenhum cartão cadastrado.'))
              else
                for (final c in active) ...[
                  _CardTile(card: c, snapshot: s, today: today),
                  const SizedBox(height: 12),
                ],
              if (archived.isNotEmpty)
                Card(
                  child: ExpansionTile(
                    shape: const Border(),
                    title: Text('Cartões arquivados (${archived.length})', style: theme.textTheme.bodyMedium),
                    children: [
                      for (final c in archived)
                        ListTile(
                          title: Text(c.name),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => _open(context, c),
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  static void _open(BuildContext context, CreditCard c) => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => CardDetailPage(cardId: c.id)),
      );
}

class _CardTile extends StatelessWidget {
  const _CardTile({required this.card, required this.snapshot, required this.today});

  final CreditCard card;
  final FinanceSnapshot snapshot;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final unpaid = CardService.unpaidClosedInvoices(card, snapshot.entries, today);
    final ref = unpaid.isNotEmpty ? unpaid.first : CardService.openInvoice(card, snapshot.entries, today);
    final status = ref.statusOn(today);
    final bill = CardService.currentBill(card, snapshot.entries, today);
    final used = CardService.usedLimit(card.id, snapshot.entries);
    final available = CardService.availableLimit(card, snapshot.entries);
    final fraction = card.limit.isZero ? 0.0 : (used.cents / card.limit.cents).clamp(0, 1).toDouble();

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radius),
        onTap: () => CardsPage._open(context, card),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.credit_card_outlined),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(card.name, style: theme.textTheme.titleSmall),
                        Text(
                          [
                            if (card.institution != null) card.institution!,
                            'fecha dia ${card.closingDay}',
                            'vence dia ${card.dueDay}',
                          ].join(' · '),
                          style: muted,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        MoneyText(bill, style: theme.textTheme.titleMedium),
                        Text(
                          'fatura ${status.label.toLowerCase()} · ${formatDateBr(ref.dueOn).substring(0, 5)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: muted?.copyWith(
                            color: status == InvoiceStatus.overdue ? context.finance.negative : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: fraction,
                  minHeight: 6,
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Usado ${(used.isNegative ? Money.zero : used).format()} de ${card.limit.format()} · '
                'disponível ${available.format()} · melhor dia de compra: ${card.bestPurchaseDay}',
                style: muted?.copyWith(fontFeatures: kTabularFigures),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
