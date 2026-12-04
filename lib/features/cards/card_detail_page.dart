import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/finance_widgets.dart';
import '../../data/finance_store.dart';
import '../../domain/models/entities.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/ledger_entry.dart';
import '../../domain/models/snapshot.dart';
import '../../domain/services/card_billing.dart';
import '../entries/entry_form.dart';
import 'card_form.dart';
import 'card_payment_form.dart';

/// Faturas de um cartão: compras, pagamentos, parcelas futuras e histórico.
class CardDetailPage extends ConsumerStatefulWidget {
  const CardDetailPage({super.key, required this.cardId});

  final String cardId;

  @override
  ConsumerState<CardDetailPage> createState() => _CardDetailPageState();
}

class _CardDetailPageState extends ConsumerState<CardDetailPage> {
  DateTime? _selectedDue;

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(financeStoreProvider).value;
    final today = ref.watch(todayProvider);
    final card = snapshot?.card(widget.cardId);
    if (snapshot != null && card == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).maybePop();
      });
    }
    if (snapshot == null || card == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator(strokeWidth: 2)));
    }

    final theme = Theme.of(context);
    final entries = snapshot.entries;
    final open = CardService.openInvoice(card, entries, today);
    final all = CardService.invoices(card, entries);
    final dues = {...all.map((i) => i.dueOn), open.dueOn}.toList()..sort();
    final unpaid = CardService.unpaidClosedInvoices(card, entries, today);
    final selectedDue = _selectedDue != null && dues.contains(_selectedDue)
        ? _selectedDue!
        : (unpaid.isNotEmpty ? unpaid.first.dueOn : open.dueOn);
    final invoice = CardService.invoiceFor(card, selectedDue, entries);
    final status = invoice.statusOn(today);
    final used = CardService.usedLimit(card.id, entries);
    final future = CardService.futureInstallments(card, entries, today);

    return Scaffold(
      appBar: AppBar(
        title: Text(card.name),
        actions: [
          IconButton(
            tooltip: 'Nova compra',
            icon: const Icon(Icons.add_shopping_cart_rounded),
            onPressed: () => showEntryForm(context, kind: CategoryKind.expense, presetCardId: card.id),
          ),
          IconButton(
            tooltip: 'Editar cartão',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => showCardForm(context, card: card),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          _LimitCard(card: card, used: used, available: CardService.availableLimit(card, entries)),
          const SizedBox(height: 16),
          Text('Faturas', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          SizedBox(
            height: 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: dues.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final s = CardService.invoiceFor(card, dues[i], entries).statusOn(today);
                return ChoiceChip(
                  label: Text('${formatMonthShort(dues[i])} · ${s.label}'),
                  selected: dues[i] == selectedDue,
                  onSelected: (_) => setState(() => _selectedDue = dues[i]),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          _InvoiceCard(card: card, invoice: invoice, status: status),
          const SizedBox(height: 16),
          SectionCard(
            title: 'Compras desta fatura',
            subtitle: '${invoice.purchases.length} lançamento(s)',
            child: invoice.purchases.isEmpty
                ? const EmptyHint(height: 90, text: 'Nenhuma compra nesta fatura.')
                : Column(children: [for (final e in invoice.purchases) _PurchaseRow(entry: e, snapshot: snapshot)]),
          ),
          if (invoice.payments.isNotEmpty) ...[
            const SizedBox(height: 16),
            SectionCard(
              title: 'Pagamentos desta fatura',
              child: Column(
                children: [
                  for (final p in invoice.payments)
                    _Row(
                      title: 'Pago em ${formatDateBr(p.paidOn!)}',
                      subtitle: snapshot.account(p.accountId)?.name ?? '',
                      amount: p.amount,
                      onTap: () => showCardPaymentForm(context, card: card, invoiceDueOn: invoice.dueOn, payment: p),
                    ),
                ],
              ),
            ),
          ],
          if (future.isNotEmpty) ...[
            const SizedBox(height: 16),
            SectionCard(
              title: 'Parcelas futuras',
              subtitle: 'Total: ${Money.sum(future.map((e) => e.amount)).format()}',
              child: Column(
                children: [
                  for (final e in future)
                    _Row(
                      title: '${e.description} (${e.installmentNumber}/${e.installmentCount})',
                      subtitle: 'fatura de ${formatDateBr(e.invoiceDueOn!)}',
                      amount: e.amount,
                      onTap: () => showEntryForm(context, entry: e),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          SectionCard(
            title: 'Histórico de faturas',
            child: all.isEmpty
                ? const EmptyHint(height: 90, text: 'Nenhuma fatura com lançamentos ainda.')
                : Column(
                    children: [
                      for (final inv in all.reversed)
                        _Row(
                          title: 'Vencimento ${formatDateBr(inv.dueOn)} · ${inv.statusOn(today).label}',
                          subtitle: 'pago ${inv.paid.format()}',
                          amount: inv.total,
                          onTap: () => setState(() => _selectedDue = inv.dueOn),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _LimitCard extends StatelessWidget {
  const _LimitCard({required this.card, required this.used, required this.available});

  final CreditCard card;
  final Money used;
  final Money available;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final shown = used.isNegative ? Money.zero : used;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Limite disponível', style: theme.textTheme.bodySmall),
            const SizedBox(height: 4),
            MoneyText(available, style: theme.textTheme.headlineMedium),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: card.limit.isZero ? 0 : (shown.cents / card.limit.cents).clamp(0, 1).toDouble(),
                minHeight: 6,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                color: theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Utilizado ${shown.format()} de ${card.limit.format()}'
              '${used.isNegative ? ' · crédito a favor ${(-used).format()}' : ''}',
              style: muted?.copyWith(fontFeatures: kTabularFigures),
            ),
            Text(
              'Fecha dia ${card.closingDay} · vence dia ${card.dueDay} · melhor dia de compra: ${card.bestPurchaseDay}',
              style: muted,
            ),
          ],
        ),
      ),
    );
  }
}

class _InvoiceCard extends StatelessWidget {
  const _InvoiceCard({required this.card, required this.invoice, required this.status});

  final CreditCard card;
  final Invoice invoice;
  final InvoiceStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final lastPurchaseDay = invoice.closingOn.subtract(const Duration(days: 1));
    final remaining = invoice.remaining;
    final canPay = status != InvoiceStatus.future && remaining.isPositive;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: status == InvoiceStatus.overdue
                        ? context.finance.negative.withValues(alpha: 0.12)
                        : theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Fatura ${status.label.toLowerCase()}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: status == InvoiceStatus.overdue ? context.finance.negative : null,
                    ),
                  ),
                ),
                const Spacer(),
                Text('vence ${formatDateBr(invoice.dueOn)}', style: theme.textTheme.bodyMedium),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Compras de ${formatDateBr(invoice.periodStart)} a ${formatDateBr(lastPurchaseDay)} · '
              'fecha em ${formatDateBr(invoice.closingOn)}',
              style: muted,
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 32,
              runSpacing: 12,
              children: [
                _Value('Total', invoice.total),
                _Value('Pago', invoice.paid),
                _Value(remaining.isNegative ? 'Crédito' : 'Falta pagar', remaining.abs()),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: canPay
                      ? () => showCardPaymentForm(context, card: card, invoiceDueOn: invoice.dueOn)
                      : null,
                  icon: const Icon(Icons.payments_outlined, size: 18),
                  label: const Text('Pagar fatura'),
                ),
                OutlinedButton.icon(
                  onPressed: () => showEntryForm(context, kind: CategoryKind.expense, presetCardId: card.id),
                  icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
                  label: const Text('Nova compra'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Value extends StatelessWidget {
  const _Value(this.label, this.value);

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
        MoneyText(value, style: theme.textTheme.titleMedium),
      ],
    );
  }
}

class _PurchaseRow extends StatelessWidget {
  const _PurchaseRow({required this.entry, required this.snapshot});

  final LedgerEntry entry;
  final FinanceSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final installment = e.installmentNumber == null ? '' : ' (${e.installmentNumber}/${e.installmentCount})';
    return _Row(
      title: '${e.description}$installment',
      subtitle: '${formatDateBr(e.occurredOn)} · ${snapshot.category(e.categoryId)?.name ?? ''}',
      amount: e.amount,
      onTap: () => showEntryForm(context, entry: e),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.title, required this.subtitle, required this.amount, this.onTap});

  final String title;
  final String subtitle;
  final Money amount;
  final VoidCallback? onTap;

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
            MoneyText(amount, style: theme.textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}
