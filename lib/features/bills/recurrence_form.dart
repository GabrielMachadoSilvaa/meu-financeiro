import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/category_icons.dart';
import '../../core/widgets/form_fields.dart';
import '../../data/db_errors.dart';
import '../../data/finance_store.dart';
import '../../domain/models/entities.dart';
import '../../domain/services/bills.dart';

Future<void> showRecurrenceForm(BuildContext context, Recurrence recurrence) =>
    showAdaptiveForm<void>(context, builder: (_) => RecurrenceForm(recurrence: recurrence));

/// Edita uma regra recorrente; vale para as ocorrências pendentes de hoje em diante.
class RecurrenceForm extends ConsumerStatefulWidget {
  const RecurrenceForm({super.key, required this.recurrence});

  final Recurrence recurrence;

  @override
  ConsumerState<RecurrenceForm> createState() => _RecurrenceFormState();
}

class _RecurrenceFormState extends ConsumerState<RecurrenceForm> {
  final _form = GlobalKey<FormState>();
  late final _description = TextEditingController(text: widget.recurrence.description);
  late final _amount = TextEditingController(text: MoneyFormField.initialText(widget.recurrence.amount));
  late final _notes = TextEditingController(text: widget.recurrence.notes ?? '');
  late String _categoryId = widget.recurrence.categoryId;
  late String? _accountId = widget.recurrence.accountId;
  late bool _autoSettle = widget.recurrence.autoSettle;
  bool _busy = false;
  String? _error;

  bool get _isCard => widget.recurrence.cardId != null;

  @override
  void dispose() {
    _description.dispose();
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  Recurrence _edited() => widget.recurrence.copyWith(
        description: _description.text.trim(),
        amount: MoneyFormField.read(_amount),
        categoryId: _categoryId,
        accountId: () => _isCard ? null : _accountId,
        autoSettle: !_isCard && _autoSettle && _accountId != null,
        notes: () => _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      );

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final snapshot = ref.read(financeStoreProvider).value;
    if (snapshot == null) return;
    final edited = _edited();
    final updates = pendingOccurrencesToUpdate(edited, snapshot.entries, ref.read(todayProvider));
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(financeStoreProvider.notifier).updateRecurrence(edited, updates);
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
    final r = widget.recurrence;
    final categories = (snapshot?.categories ?? const <Category>[])
        .where((c) => c.kind == r.kind && (!c.isArchived || c.id == _categoryId))
        .toList();
    final accounts = (snapshot?.accounts ?? const <Account>[])
        .where((a) => !a.isArchived || a.id == _accountId)
        .toList();
    final affected = snapshot == null
        ? 0
        : pendingOccurrencesToUpdate(r, snapshot.entries, ref.read(todayProvider)).length;

    return Form(
      key: _form,
      child: FormSheet(
        title: 'Editar recorrência',
        busy: _busy,
        error: _error,
        onSave: _save,
        children: [
          Text(
            '${r.frequency.label}${_isCard ? ' · cartão ${snapshot?.card(r.cardId)?.name ?? ''}' : ''}. '
            'Altera a regra e $affected ocorrência(s) pendente(s) a partir de hoje; as já pagas não mudam.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          TextFormField(
            controller: _description,
            decoration: const InputDecoration(labelText: 'Descrição'),
            maxLength: 120,
            validator: (v) => (v ?? '').trim().isEmpty ? 'Informe a descrição.' : null,
          ),
          MoneyFormField(controller: _amount),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _categoryId,
            decoration: const InputDecoration(labelText: 'Categoria'),
            items: [
              for (final c in categories)
                DropdownMenuItem(
                  value: c.id,
                  child: Row(children: [Icon(categoryIcon(c.icon), size: 18), const SizedBox(width: 10), Flexible(child: Text(c.name, overflow: TextOverflow.ellipsis))]),
                ),
            ],
            onChanged: (v) => setState(() => _categoryId = v ?? _categoryId),
          ),
          if (!_isCard) ...[
            DropdownButtonFormField<String?>(
              isExpanded: true,
              initialValue: _accountId,
              decoration: const InputDecoration(labelText: 'Conta'),
              items: [
                const DropdownMenuItem(value: null, child: Text('Definir ao pagar')),
                for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name)),
              ],
              onChanged: (v) => setState(() => _accountId = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Efetivar automaticamente na data'),
              subtitle: const Text('Débito/recebimento automático. Exige uma conta definida.'),
              value: _autoSettle && _accountId != null,
              onChanged: _accountId == null ? null : (v) => setState(() => _autoSettle = v),
            ),
          ],
          TextFormField(
            controller: _notes,
            decoration: const InputDecoration(labelText: 'Observações (opcional)'),
            maxLength: 500,
          ),
        ],
      ),
    );
  }
}
