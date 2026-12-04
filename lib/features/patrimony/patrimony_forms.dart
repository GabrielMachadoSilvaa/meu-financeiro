import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/form_fields.dart';
import '../../data/db_errors.dart';
import '../../data/finance_store.dart';
import '../../domain/models/entities.dart';
import '../../domain/models/enums.dart';

IconData patrimonyTypeIcon(PatrimonyType t) => switch (t) {
      PatrimonyType.vehicle => Icons.directions_car_outlined,
      PatrimonyType.realEstate => Icons.home_work_outlined,
      PatrimonyType.otherAsset => Icons.inventory_2_outlined,
      PatrimonyType.financing => Icons.receipt_long_outlined,
      PatrimonyType.loan => Icons.request_quote_outlined,
      PatrimonyType.otherLiability => Icons.money_off_outlined,
    };

String valueLabel(PatrimonyNature n) => n == PatrimonyNature.asset ? 'Valor do bem' : 'Saldo devedor';

// -----------------------------------------------------------------------------
// Bem ou dívida
// -----------------------------------------------------------------------------

Future<void> showPatrimonyItemForm(BuildContext context, {required PatrimonyNature nature, PatrimonyItem? item}) =>
    showAdaptiveForm<void>(context, builder: (_) => PatrimonyItemForm(nature: nature, item: item));

class PatrimonyItemForm extends ConsumerStatefulWidget {
  const PatrimonyItemForm({super.key, required this.nature, this.item});

  final PatrimonyNature nature;
  final PatrimonyItem? item;

  @override
  ConsumerState<PatrimonyItemForm> createState() => _PatrimonyItemFormState();
}

class _PatrimonyItemFormState extends ConsumerState<PatrimonyItemForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.item?.name ?? '');
  late final _institution = TextEditingController(text: widget.item?.institution ?? '');
  late final _notes = TextEditingController(text: widget.item?.notes ?? '');
  final _value = TextEditingController();
  late PatrimonyType _type =
      widget.item?.type ?? PatrimonyType.values.firstWhere((t) => t.nature == widget.nature);
  late DateTime _valuedOn = ref.read(todayProvider);
  late bool _archived = widget.item?.isArchived ?? false;
  bool _busy = false;
  String? _error;

  bool get _editing => widget.item != null;
  bool get _asset => widget.nature == PatrimonyNature.asset;

  @override
  void dispose() {
    _name.dispose();
    _institution.dispose();
    _notes.dispose();
    _value.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = dbErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final item = PatrimonyItem(
      id: widget.item?.id ?? FinanceStore.newId(),
      type: _type,
      name: _name.text.trim(),
      institution: _institution.text,
      notes: _notes.text,
      isArchived: _archived,
    );
    final first = _editing
        ? null
        : PatrimonyValuation(
            id: FinanceStore.newId(),
            itemId: item.id,
            valuedOn: _valuedOn,
            value: MoneyFormField.read(_value)!,
          );
    _run(() => ref.read(financeStoreProvider.notifier).savePatrimonyItem(item, firstValue: first));
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: _asset ? 'Excluir bem?' : 'Excluir dívida?',
      message: '"${widget.item!.name}" e todo o histórico de valores serão excluídos definitivamente. '
          'Se foi vendido ou quitado, prefira registrar valor zero ou arquivar.',
      confirmLabel: 'Excluir',
      destructive: true,
    );
    if (ok && mounted) _run(() => ref.read(financeStoreProvider.notifier).deletePatrimonyItem(widget.item!.id));
  }

  @override
  Widget build(BuildContext context) {
    final types = PatrimonyType.values.where((t) => t.nature == widget.nature).toList();
    return Form(
      key: _form,
      child: FormSheet(
        title: _editing ? (_asset ? 'Editar bem' : 'Editar dívida') : (_asset ? 'Novo bem' : 'Nova dívida'),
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
          DropdownButtonFormField<PatrimonyType>(
            isExpanded: true,
            initialValue: _type,
            decoration: const InputDecoration(labelText: 'Tipo'),
            items: [
              for (final t in types)
                DropdownMenuItem(
                  value: t,
                  child: Row(children: [Icon(patrimonyTypeIcon(t), size: 18), const SizedBox(width: 10), Text(t.label)]),
                ),
            ],
            onChanged: (v) => setState(() => _type = v ?? _type),
          ),
          TextFormField(
            controller: _name,
            decoration: InputDecoration(
              labelText: 'Nome',
              hintText: _asset ? 'Ex.: Carro, Apartamento' : 'Ex.: Financiamento do carro',
            ),
            maxLength: 80,
            validator: (v) => (v ?? '').trim().isEmpty ? 'Informe o nome.' : null,
          ),
          TextFormField(
            controller: _institution,
            decoration: InputDecoration(labelText: _asset ? 'Detalhes (opcional)' : 'Banco/credor (opcional)'),
            maxLength: 80,
          ),
          if (!_editing) ...[
            MoneyFormField(controller: _value, label: valueLabel(widget.nature), allowZero: true),
            DateFormField(label: 'Data do valor', value: _valuedOn, onChanged: (d) => _valuedOn = d),
          ],
          if (_editing)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Arquivado'),
              subtitle: const Text('Some das listas; o histórico continua contando nos meses passados.'),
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

// -----------------------------------------------------------------------------
// Valor numa data
// -----------------------------------------------------------------------------

Future<void> showPatrimonyValueForm(BuildContext context, {required PatrimonyItem item, PatrimonyValuation? valuation}) =>
    showAdaptiveForm<void>(context, builder: (_) => PatrimonyValueForm(item: item, valuation: valuation));

class PatrimonyValueForm extends ConsumerStatefulWidget {
  const PatrimonyValueForm({super.key, required this.item, this.valuation});

  final PatrimonyItem item;
  final PatrimonyValuation? valuation;

  @override
  ConsumerState<PatrimonyValueForm> createState() => _PatrimonyValueFormState();
}

class _PatrimonyValueFormState extends ConsumerState<PatrimonyValueForm> {
  final _form = GlobalKey<FormState>();
  late final _value = TextEditingController(text: MoneyFormField.initialText(widget.valuation?.value));
  late final _notes = TextEditingController(text: widget.valuation?.notes ?? '');
  late DateTime _date = widget.valuation?.valuedOn ?? ref.read(todayProvider);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _value.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = dbErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final sameDay = ref
        .read(financeStoreProvider)
        .value
        ?.patrimonyValuations
        .where((v) => v.itemId == widget.item.id && v.valuedOn == _date)
        .firstOrNull;
    _run(() => ref.read(financeStoreProvider.notifier).savePatrimonyValuation(PatrimonyValuation(
          id: widget.valuation?.id ?? sameDay?.id ?? FinanceStore.newId(),
          itemId: widget.item.id,
          valuedOn: _date,
          value: MoneyFormField.read(_value)!,
          notes: _notes.text,
        )));
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: 'Excluir valor?',
      message: 'Este registro do histórico será excluído definitivamente.',
      confirmLabel: 'Excluir',
      destructive: true,
    );
    if (ok && mounted) {
      _run(() => ref.read(financeStoreProvider.notifier).deletePatrimonyValuation(widget.valuation!.id));
    }
  }

  @override
  Widget build(BuildContext context) => Form(
        key: _form,
        child: FormSheet(
          title: '${valueLabel(widget.item.nature)} · ${widget.item.name}',
          busy: _busy,
          error: _error,
          onSave: _save,
          extraAction: widget.valuation != null
              ? TextButton.icon(
                  onPressed: _busy ? null : _delete,
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Excluir'),
                )
              : null,
          children: [
            DateFormField(label: 'Data', value: _date, onChanged: (d) => _date = d),
            MoneyFormField(controller: _value, label: valueLabel(widget.item.nature), allowZero: true),
            TextFormField(
              controller: _notes,
              decoration: const InputDecoration(labelText: 'Observações (opcional)'),
              maxLength: 500,
            ),
          ],
        ),
      );
}
