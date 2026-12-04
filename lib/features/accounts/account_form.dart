import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/money.dart';
import '../../core/widgets/form_fields.dart';
import '../../data/db_errors.dart';
import '../../data/finance_store.dart';
import '../../domain/models/entities.dart';
import '../../domain/models/enums.dart';

IconData accountTypeIcon(AccountType t) => switch (t) {
      AccountType.checking => Icons.account_balance_outlined,
      AccountType.savings => Icons.savings_outlined,
      AccountType.cash => Icons.payments_outlined,
      AccountType.digitalWallet => Icons.account_balance_wallet_outlined,
      AccountType.investment => Icons.show_chart_rounded,
      AccountType.other => Icons.wallet_outlined,
    };

Future<void> showAccountForm(BuildContext context, {Account? account}) =>
    showAdaptiveForm<void>(context, builder: (_) => AccountForm(account: account));

/// Cadastro e edição de conta financeira.
class AccountForm extends ConsumerStatefulWidget {
  const AccountForm({super.key, this.account});

  final Account? account;

  @override
  ConsumerState<AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends ConsumerState<AccountForm> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _institution;
  late final TextEditingController _initial;
  late final TextEditingController _notes;
  late AccountType _type;
  late DateTime _initialOn;
  late bool _includeInTotals;
  late bool _archived;
  bool _busy = false;
  String? _error;

  bool get _editing => widget.account != null;

  @override
  void initState() {
    super.initState();
    final a = widget.account;
    _name = TextEditingController(text: a?.name ?? '');
    _institution = TextEditingController(text: a?.institution ?? '');
    _initial = TextEditingController(text: MoneyFormField.initialText(a?.initialBalance ?? Money.zero));
    _notes = TextEditingController(text: a?.notes ?? '');
    _type = a?.type ?? AccountType.checking;
    _initialOn = a?.initialBalanceOn ?? ref.read(todayProvider);
    _includeInTotals = a?.includeInTotals ?? true;
    _archived = a?.isArchived ?? false;
  }

  @override
  void dispose() {
    _name.dispose();
    _institution.dispose();
    _initial.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final account = Account(
      id: widget.account?.id ?? FinanceStore.newId(),
      name: _name.text.trim(),
      type: _type,
      institution: _institution.text,
      initialBalance: MoneyFormField.read(_initial) ?? Money.zero,
      initialBalanceOn: _initialOn,
      includeInTotals: _includeInTotals,
      isArchived: _archived,
      sortOrder: widget.account?.sortOrder ?? 0,
      notes: _notes.text,
      color: widget.account?.color,
    );
    try {
      await ref.read(financeStoreProvider.notifier).saveAccount(account);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = dbErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final a = widget.account!;
    final snapshot = ref.read(financeStoreProvider).value;
    final uses = snapshot?.entries.where((e) => e.accountId == a.id || e.toAccountId == a.id).length ?? 0;
    if (uses > 0) {
      setState(() => _error = 'Esta conta tem $uses lançamento(s) e não pode ser excluída. '
          'Para tirá-la das listas, marque "Arquivada" e salve.');
      return;
    }
    final ok = await confirmDialog(
      context,
      title: 'Excluir conta?',
      message: 'A conta "${a.name}" será excluída definitivamente. Esta ação não pode ser desfeita.',
      confirmLabel: 'Excluir',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(financeStoreProvider.notifier).deleteAccount(a.id);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = dbErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: FormSheet(
        title: _editing ? 'Editar conta' : 'Nova conta',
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
            decoration: const InputDecoration(labelText: 'Nome da conta', hintText: 'Ex.: Nubank, Carteira'),
            textCapitalization: TextCapitalization.sentences,
            maxLength: 60,
            validator: (v) => (v ?? '').trim().isEmpty ? 'Informe o nome.' : null,
          ),
          DropdownButtonFormField<AccountType>(
            isExpanded: true,
            initialValue: _type,
            decoration: const InputDecoration(labelText: 'Tipo'),
            items: [
              for (final t in AccountType.values)
                DropdownMenuItem(
                  value: t,
                  child: Row(children: [Icon(accountTypeIcon(t), size: 18), const SizedBox(width: 10), Flexible(child: Text(t.label, overflow: TextOverflow.ellipsis))]),
                ),
            ],
            onChanged: (v) => setState(() => _type = v ?? _type),
          ),
          TextFormField(
            controller: _institution,
            decoration: const InputDecoration(labelText: 'Banco ou instituição (opcional)'),
            maxLength: 80,
          ),
          MoneyFormField(
            controller: _initial,
            label: 'Saldo inicial',
            allowNegative: true,
            allowZero: true,
            helperText: 'Saldo na data abaixo. Para negativo, digite "-".',
          ),
          DateFormField(
            label: 'Data do saldo inicial',
            value: _initialOn,
            onChanged: (d) => _initialOn = d,
            helperText: 'Lançamentos a partir desta data são somados ao saldo.',
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Entra no saldo disponível'),
            subtitle: const Text('Desligue para contas que não são dinheiro de uso diário.'),
            value: _includeInTotals,
            onChanged: (v) => setState(() => _includeInTotals = v),
          ),
          if (_editing)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Arquivada'),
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
