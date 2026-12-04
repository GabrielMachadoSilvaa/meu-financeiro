import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../../core/widgets/form_fields.dart';
import '../../data/db_errors.dart';
import '../../data/finance_store.dart';
import '../../domain/models/entities.dart';
import '../../domain/models/ledger_entry.dart';
import '../../domain/services/card_billing.dart';
import '../../domain/services/entry_builder.dart';

Future<void> showCardPaymentForm(
  BuildContext context, {
  required CreditCard card,
  required DateTime invoiceDueOn,
  LedgerEntry? payment,
}) =>
    showAdaptiveForm<void>(
      context,
      builder: (_) => CardPaymentForm(card: card, invoiceDueOn: invoiceDueOn, payment: payment),
    );

/// Pagamento (total ou parcial) de uma fatura.
class CardPaymentForm extends ConsumerStatefulWidget {
  const CardPaymentForm({super.key, required this.card, required this.invoiceDueOn, this.payment});

  final CreditCard card;
  final DateTime invoiceDueOn;
  final LedgerEntry? payment;

  @override
  ConsumerState<CardPaymentForm> createState() => _CardPaymentFormState();
}

class _CardPaymentFormState extends ConsumerState<CardPaymentForm> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _amount;
  late final _notes = TextEditingController(text: widget.payment?.notes ?? '');
  late String? _accountId = widget.payment?.accountId ?? widget.card.paymentAccountId;
  late DateTime _date = widget.payment?.paidOn ?? ref.read(todayProvider);
  bool _busy = false;
  String? _error;

  bool get _editing => widget.payment != null;

  @override
  void initState() {
    super.initState();
    final snapshot = ref.read(financeStoreProvider).value;
    Money? suggested = widget.payment?.amount;
    if (suggested == null && snapshot != null) {
      final remaining = CardService.invoiceFor(widget.card, widget.invoiceDueOn, snapshot.entries).remaining;
      if (remaining.isPositive) suggested = remaining;
    }
    _amount = TextEditingController(text: MoneyFormField.initialText(suggested));
  }

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final built = buildCardPayment(
      card: widget.card,
      invoiceDueOn: widget.invoiceDueOn,
      amount: MoneyFormField.read(_amount)!,
      accountId: _accountId!,
      paidOn: _date,
      newId: () => widget.payment?.id ?? FinanceStore.newId(),
      notes: _notes.text,
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final store = ref.read(financeStoreProvider.notifier);
      if (_editing) {
        await store.updateEntry(built);
      } else {
        await store.addEntries([built]);
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = dbErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: 'Excluir pagamento?',
      message: 'A fatura volta a ficar em aberto e o valor retorna à conta. Esta ação não pode ser desfeita.',
      confirmLabel: 'Excluir',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(financeStoreProvider.notifier).deleteEntries([widget.payment!.id]);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = dbErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final snapshot = ref.watch(financeStoreProvider).value;
    final accounts = (snapshot?.accounts ?? const <Account>[])
        .where((a) => !a.isArchived || a.id == _accountId)
        .toList();
    final invoice = snapshot == null ? null : CardService.invoiceFor(widget.card, widget.invoiceDueOn, snapshot.entries);

    return Form(
      key: _form,
      child: FormSheet(
        title: _editing ? 'Editar pagamento' : 'Pagar fatura',
        saveLabel: _editing ? 'Salvar' : 'Registrar pagamento',
        busy: _busy,
        error: _error,
        onSave: _save,
        extraAction: _editing
            ? TextButton.icon(
                onPressed: _busy ? null : _delete,
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('Excluir'),
              )
            : null,
        children: [
          Text(
            '${widget.card.name} · fatura com vencimento em ${formatDateBr(widget.invoiceDueOn)}'
            '${invoice == null ? '' : '\nTotal ${invoice.total.format()} · já pago ${invoice.paid.format()}'}',
            style: theme.textTheme.bodyMedium,
          ),
          MoneyFormField(controller: _amount, label: 'Valor pago'),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: accounts.any((a) => a.id == _accountId) ? _accountId : null,
            decoration: const InputDecoration(labelText: 'Conta que pagou'),
            items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
            onChanged: (v) => setState(() => _accountId = v),
            validator: (v) => v == null
                ? (accounts.isEmpty ? 'Cadastre uma conta em Contas bancárias.' : 'Escolha a conta.')
                : null,
          ),
          DateFormField(label: 'Data do pagamento', value: _date, onChanged: (d) => _date = d),
          TextFormField(
            controller: _notes,
            decoration: const InputDecoration(labelText: 'Observações (opcional)'),
            maxLength: 1000,
          ),
          Text(
            'O pagamento sai da conta e libera o limite, mas não conta como despesa: '
            'as compras da fatura já foram contadas.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
