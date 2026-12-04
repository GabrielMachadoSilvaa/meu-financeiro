import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/form_fields.dart';
import '../../data/db_errors.dart';
import '../../data/finance_store.dart';
import '../../domain/models/entities.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/ledger_entry.dart';

Future<void> showTransferForm(BuildContext context, {LedgerEntry? transfer, String? fromAccountId}) =>
    showAdaptiveForm<void>(
      context,
      builder: (_) => TransferForm(transfer: transfer, fromAccountId: fromAccountId),
    );

/// Transferência entre contas próprias: move saldo sem ser receita nem despesa.
class TransferForm extends ConsumerStatefulWidget {
  const TransferForm({super.key, this.transfer, this.fromAccountId});

  final LedgerEntry? transfer;
  final String? fromAccountId;

  @override
  ConsumerState<TransferForm> createState() => _TransferFormState();
}

class _TransferFormState extends ConsumerState<TransferForm> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _amount;
  late final TextEditingController _description;
  late final TextEditingController _notes;
  String? _from;
  String? _to;
  late DateTime _date;
  bool _busy = false;
  String? _error;

  bool get _editing => widget.transfer != null;

  @override
  void initState() {
    super.initState();
    final t = widget.transfer;
    _amount = TextEditingController(text: MoneyFormField.initialText(t?.amount));
    _description = TextEditingController(text: t?.description ?? 'Transferência');
    _notes = TextEditingController(text: t?.notes ?? '');
    _from = t?.accountId ?? widget.fromAccountId;
    _to = t?.toAccountId;
    _date = t?.occurredOn ?? ref.read(todayProvider);
  }

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final entry = LedgerEntry(
      id: widget.transfer?.id ?? FinanceStore.newId(),
      kind: EntryKind.transfer,
      status: EntryStatus.paid,
      description: _description.text.trim(),
      amount: MoneyFormField.read(_amount)!,
      occurredOn: _date,
      paidOn: _date,
      accountId: _from,
      toAccountId: _to,
      paymentMethod: PaymentMethod.transfer,
      notes: _notes.text,
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final store = ref.read(financeStoreProvider.notifier);
      if (_editing) {
        await store.updateEntry(entry);
      } else {
        await store.addEntries([entry]);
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
      title: 'Excluir transferência?',
      message: 'Os saldos das duas contas voltam ao que eram. Esta ação não pode ser desfeita.',
      confirmLabel: 'Excluir',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(financeStoreProvider.notifier).deleteEntries([widget.transfer!.id]);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = dbErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(financeStoreProvider).value;
    final accounts = (snapshot?.accounts ?? const <Account>[])
        .where((a) => !a.isArchived || a.id == _from || a.id == _to)
        .toList();
    DropdownMenuItem<String> item(Account a) => DropdownMenuItem(value: a.id, child: Text(a.name));

    return Form(
      key: _form,
      child: FormSheet(
        title: _editing ? 'Editar transferência' : 'Transferir entre contas',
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
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _from,
            decoration: const InputDecoration(labelText: 'De (conta de origem)'),
            items: [for (final a in accounts) item(a)],
            onChanged: (v) => setState(() => _from = v),
            validator: (v) => v == null ? 'Escolha a conta de origem.' : null,
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _to,
            decoration: const InputDecoration(labelText: 'Para (conta de destino)'),
            items: [for (final a in accounts) item(a)],
            onChanged: (v) => setState(() => _to = v),
            validator: (v) {
              if (v == null) return 'Escolha a conta de destino.';
              if (v == _from) return 'Origem e destino devem ser diferentes.';
              return null;
            },
          ),
          MoneyFormField(controller: _amount),
          DateFormField(label: 'Data', value: _date, onChanged: (d) => _date = d),
          TextFormField(
            controller: _description,
            decoration: const InputDecoration(labelText: 'Descrição'),
            maxLength: 120,
            validator: (v) => (v ?? '').trim().isEmpty ? 'Informe a descrição.' : null,
          ),
          TextFormField(
            controller: _notes,
            decoration: const InputDecoration(labelText: 'Observações (opcional)'),
            maxLines: 2,
            maxLength: 1000,
          ),
          Text(
            'Transferências não contam como receita nem despesa.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
