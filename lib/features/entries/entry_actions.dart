import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/form_fields.dart';
import '../../data/db_errors.dart';
import '../../data/finance_store.dart';
import '../../domain/models/entities.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/ledger_entry.dart';
import '../../domain/services/entry_builder.dart';

/// Exclui um lançamento, perguntando o alcance quando é parcela ou recorrência.
/// Retorna true se algo foi excluído.
Future<bool> deleteEntryFlow(BuildContext context, WidgetRef ref, LedgerEntry e) async {
  final store = ref.read(financeStoreProvider.notifier);
  final snapshot = ref.read(financeStoreProvider).value;
  if (snapshot == null) return false;

  List<String>? ids;
  Recurrence? endRecurrence;

  if (e.installmentGroupId != null) {
    final group = snapshot.entries.where((x) => x.installmentGroupId == e.installmentGroupId).toList();
    final choice = await choiceDialog<String>(
      context,
      title: 'Excluir parcela?',
      message: 'Este lançamento faz parte de um parcelamento de ${e.installmentCount}x.',
      options: [
        ('one', 'Só esta parcela (${e.installmentNumber}/${e.installmentCount})'),
        ('all', 'Todas as ${group.length} parcelas'),
      ],
    );
    if (choice == null) return false;
    ids = choice == 'all' ? [for (final x in group) x.id] : [e.id];
  } else if (e.recurrenceId != null) {
    final future = snapshot.entries
        .where((x) => x.recurrenceId == e.recurrenceId && (x.recurrenceSeq ?? 0) >= (e.recurrenceSeq ?? 0))
        .toList();
    if (!context.mounted) return false;
    final choice = await choiceDialog<String>(
      context,
      title: 'Excluir lançamento recorrente?',
      options: [
        ('one', 'Só esta ocorrência'),
        ('future', 'Esta e as próximas (${future.length}) e encerrar a repetição'),
      ],
    );
    if (choice == null) return false;
    if (choice == 'one') {
      ids = [e.id];
    } else {
      ids = [for (final x in future) x.id];
      endRecurrence = snapshot.recurrences.where((r) => r.id == e.recurrenceId).firstOrNull;
    }
  } else {
    if (!context.mounted) return false;
    final ok = await confirmDialog(
      context,
      title: 'Excluir lançamento?',
      message: '"${e.description}" será excluído definitivamente. Esta ação não pode ser desfeita.',
      confirmLabel: 'Excluir',
      destructive: true,
    );
    if (!ok) return false;
    ids = [e.id];
  }

  try {
    if (endRecurrence != null) {
      await store.endRecurrence(endRecurrence, deleteEntryIds: ids);
    } else {
      await store.deleteEntries(ids);
    }
    if (context.mounted) showMessage(context, ids.length == 1 ? 'Lançamento excluído.' : '${ids.length} lançamentos excluídos.');
    return true;
  } catch (err) {
    if (context.mounted) showMessage(context, dbErrorMessage(err));
    return false;
  }
}

/// Marca uma conta a pagar/receber como paga/recebida (pede data e conta).
Future<bool> settleEntryFlow(BuildContext context, WidgetRef ref, LedgerEntry e) async {
  final result = await showDialog<(DateTime, String)>(
    context: context,
    builder: (_) => _SettleDialog(entry: e),
  );
  if (result == null) return false;
  try {
    await ref.read(financeStoreProvider.notifier).updateEntry(settle(e, paidOn: result.$1, accountId: result.$2));
    if (context.mounted) showMessage(context, e.kind == EntryKind.income ? 'Marcada como recebida.' : 'Marcada como paga.');
    return true;
  } catch (err) {
    if (context.mounted) showMessage(context, dbErrorMessage(err));
    return false;
  }
}

class _SettleDialog extends ConsumerStatefulWidget {
  const _SettleDialog({required this.entry});

  final LedgerEntry entry;

  @override
  ConsumerState<_SettleDialog> createState() => _SettleDialogState();
}

class _SettleDialogState extends ConsumerState<_SettleDialog> {
  final _form = GlobalKey<FormState>();
  late DateTime _date = ref.read(todayProvider);
  late String? _account = widget.entry.accountId;

  @override
  Widget build(BuildContext context) {
    final accounts = (ref.watch(financeStoreProvider).value?.accounts ?? const <Account>[])
        .where((a) => !a.isArchived || a.id == _account)
        .toList();
    final income = widget.entry.kind == EntryKind.income;
    return AlertDialog(
      title: Text(income ? 'Marcar como recebida' : 'Marcar como paga'),
      content: SizedBox(
        width: 360,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.entry.description, style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: 16),
              DateFormField(
                label: income ? 'Data do recebimento' : 'Data do pagamento',
                value: _date,
                onChanged: (d) => _date = d,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: _account,
                decoration: InputDecoration(labelText: income ? 'Conta de destino' : 'Conta utilizada'),
                items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
                onChanged: (v) => setState(() => _account = v),
                validator: (v) => v == null ? 'Escolha a conta.' : null,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(
          onPressed: () {
            if (_form.currentState!.validate()) Navigator.of(context).pop((_date, _account!));
          },
          child: const Text('Confirmar'),
        ),
      ],
    );
  }
}
