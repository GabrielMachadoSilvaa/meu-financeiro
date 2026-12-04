import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates/dates.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/form_fields.dart';
import '../../data/db_errors.dart';
import '../../data/finance_store.dart';
import '../../domain/models/entities.dart';
import '../../domain/services/card_billing.dart';

Future<void> showCardForm(BuildContext context, {CreditCard? card}) =>
    showAdaptiveForm<void>(context, builder: (_) => CardForm(card: card));

/// Cadastro e edição de cartão de crédito.
class CardForm extends ConsumerStatefulWidget {
  const CardForm({super.key, this.card});

  final CreditCard? card;

  @override
  ConsumerState<CardForm> createState() => _CardFormState();
}

class _CardFormState extends ConsumerState<CardForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.card?.name ?? '');
  late final _institution = TextEditingController(text: widget.card?.institution ?? '');
  late final _limit = TextEditingController(text: MoneyFormField.initialText(widget.card?.limit));
  late final _notes = TextEditingController(text: widget.card?.notes ?? '');
  late int? _closingDay = widget.card?.closingDay;
  late int? _dueDay = widget.card?.dueDay;
  late String? _paymentAccountId = widget.card?.paymentAccountId;
  late bool _archived = widget.card?.isArchived ?? false;
  bool _busy = false;
  String? _error;

  bool get _editing => widget.card != null;

  @override
  void dispose() {
    _name.dispose();
    _institution.dispose();
    _limit.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(financeStoreProvider.notifier).saveCard(CreditCard(
            id: widget.card?.id ?? FinanceStore.newId(),
            name: _name.text.trim(),
            institution: _institution.text,
            limit: MoneyFormField.read(_limit)!,
            closingDay: _closingDay!,
            dueDay: _dueDay!,
            paymentAccountId: _paymentAccountId,
            color: widget.card?.color,
            isArchived: _archived,
            notes: _notes.text,
          ));
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = dbErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final c = widget.card!;
    final snapshot = ref.read(financeStoreProvider).value;
    final uses = (snapshot?.entries.where((e) => e.cardId == c.id).length ?? 0) +
        (snapshot?.recurrences.where((r) => r.cardId == c.id).length ?? 0);
    if (uses > 0) {
      setState(() => _error = 'Este cartão tem $uses compra(s)/pagamento(s) e não pode ser excluído. '
          'Para tirá-lo das listas, marque "Arquivado" e salve.');
      return;
    }
    final ok = await confirmDialog(
      context,
      title: 'Excluir cartão?',
      message: 'O cartão "${c.name}" será excluído definitivamente. Esta ação não pode ser desfeita.',
      confirmLabel: 'Excluir',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(financeStoreProvider.notifier).deleteCard(c.id);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = dbErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _cycleHint() {
    if (_closingDay == null || _dueDay == null) return null;
    final billing = CardBilling(closingDay: _closingDay!, dueDay: _dueDay!);
    final today = ref.read(todayProvider);
    final due = billing.openInvoiceDue(today);
    final closing = billing.closingForInvoiceDue(due);
    return 'Melhor dia de compra: dia ${billing.bestPurchaseDay}. '
        'Compras de hoje entram na fatura que fecha em ${formatDateBr(closing)} e vence em ${formatDateBr(due)}.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final accounts = (ref.watch(financeStoreProvider).value?.accounts ?? const <Account>[])
        .where((a) => !a.isArchived || a.id == _paymentAccountId)
        .toList();
    final days = [for (var d = 1; d <= 31; d++) DropdownMenuItem(value: d, child: Text('Dia $d'))];
    final hint = _cycleHint();

    return Form(
      key: _form,
      child: FormSheet(
        title: _editing ? 'Editar cartão' : 'Novo cartão',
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
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Nome do cartão', hintText: 'Ex.: Nubank Black'),
            textCapitalization: TextCapitalization.sentences,
            maxLength: 60,
            validator: (v) => (v ?? '').trim().isEmpty ? 'Informe o nome.' : null,
          ),
          TextFormField(
            controller: _institution,
            decoration: const InputDecoration(labelText: 'Banco ou instituição (opcional)'),
            maxLength: 80,
          ),
          MoneyFormField(controller: _limit, label: 'Limite total', allowZero: true),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  isExpanded: true,
                  initialValue: _closingDay,
                  decoration: const InputDecoration(labelText: 'Dia de fechamento'),
                  items: days,
                  onChanged: (v) => setState(() => _closingDay = v),
                  validator: (v) => v == null ? 'Informe o dia.' : null,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<int>(
                  isExpanded: true,
                  initialValue: _dueDay,
                  decoration: const InputDecoration(labelText: 'Dia de vencimento'),
                  items: days,
                  onChanged: (v) => setState(() => _dueDay = v),
                  validator: (v) => v == null ? 'Informe o dia.' : null,
                ),
              ),
            ],
          ),
          if (hint != null) Text(hint, style: muted),
          if (widget.card != null &&
              (_closingDay != widget.card!.closingDay || _dueDay != widget.card!.dueDay))
            Text(
              'As compras já lançadas continuam nas faturas em que entraram; '
              'os novos dias valem para as compras a partir de agora.',
              style: muted?.copyWith(color: context.finance.warning),
            ),
          DropdownButtonFormField<String?>(
            isExpanded: true,
            initialValue: _paymentAccountId,
            decoration: const InputDecoration(labelText: 'Conta que paga a fatura (opcional)'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Escolher na hora do pagamento')),
              for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name)),
            ],
            onChanged: (v) => setState(() => _paymentAccountId = v),
          ),
          Text(
            'O limite disponível é calculado: limite total − compras ainda não pagas (inclusive parcelas futuras). '
            'Se o cartão já tem compras de antes do app, lance-as (ou as parcelas restantes) com a data original.',
            style: muted,
          ),
          if (_editing)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Arquivado'),
              subtitle: const Text('Some das listas, mas mantém o histórico.'),
              value: _archived,
              onChanged: (v) => setState(() => _archived = v),
            ),
          TextFormField(
            controller: _notes,
            decoration: const InputDecoration(labelText: 'Observações (opcional)'),
            maxLines: 2,
            maxLength: 500,
          ),
        ],
      ),
    );
  }
}
