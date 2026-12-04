import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/money.dart';
import '../../core/widgets/form_fields.dart';
import '../../data/db_errors.dart';
import '../../data/finance_store.dart';
import '../../domain/models/entities.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/ledger_entry.dart';
import '../../domain/services/entry_builder.dart';

IconData investmentTypeIcon(InvestmentType t) => switch (t) {
      InvestmentType.stock || InvestmentType.etf => Icons.candlestick_chart_outlined,
      InvestmentType.reit => Icons.apartment_outlined,
      InvestmentType.crypto => Icons.currency_bitcoin_rounded,
      InvestmentType.fund => Icons.pie_chart_outline_rounded,
      InvestmentType.treasury => Icons.account_balance_outlined,
      _ => Icons.savings_outlined,
    };

/// `0,00012345` / `1500` (sem zeros finais).
String formatDecimalBr(Decimal d, {int maxDecimals = 8}) {
  var s = d.toStringAsFixed(maxDecimals);
  if (s.contains('.')) s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  return s.replaceAll('.', ',');
}

/// Aceita `0,5`, `1.234,5` ou `0.5`.
Decimal? parseDecimalBr(String input) {
  final t = input.trim().replaceAll(' ', '');
  if (t.isEmpty) return null;
  return Decimal.tryParse(t.contains(',') ? t.replaceAll('.', '').replaceAll(',', '.') : t);
}

// -----------------------------------------------------------------------------
// Cadastro do investimento
// -----------------------------------------------------------------------------

Future<void> showInvestmentForm(BuildContext context, {Investment? investment}) =>
    showAdaptiveForm<void>(context, builder: (_) => InvestmentForm(investment: investment));

class InvestmentForm extends ConsumerStatefulWidget {
  const InvestmentForm({super.key, this.investment});

  final Investment? investment;

  @override
  ConsumerState<InvestmentForm> createState() => _InvestmentFormState();
}

class _InvestmentFormState extends ConsumerState<InvestmentForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.investment?.name ?? '');
  late final _institution = TextEditingController(text: widget.investment?.institution ?? '');
  late final _ticker = TextEditingController(text: widget.investment?.ticker ?? '');
  late final _notes = TextEditingController(text: widget.investment?.notes ?? '');
  late InvestmentType _type = widget.investment?.type ?? InvestmentType.cdb;
  late bool _archived = widget.investment?.isArchived ?? false;
  bool _busy = false;
  String? _error;

  bool get _editing => widget.investment != null;

  @override
  void dispose() {
    _name.dispose();
    _institution.dispose();
    _ticker.dispose();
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
    _run(() => ref.read(financeStoreProvider.notifier).saveInvestment(Investment(
          id: widget.investment?.id ?? FinanceStore.newId(),
          name: _name.text.trim(),
          type: _type,
          institution: _institution.text,
          ticker: _ticker.text,
          isArchived: _archived,
          notes: _notes.text,
        )));
  }

  Future<void> _delete() async {
    final inv = widget.investment!;
    final moves = ref.read(financeStoreProvider).value?.entries.where((e) => e.investmentId == inv.id).length ?? 0;
    if (moves > 0) {
      setState(() => _error = 'Este investimento tem $moves movimentação(ões) e não pode ser excluído. '
          'Para tirá-lo das listas, marque "Arquivado" e salve.');
      return;
    }
    final ok = await confirmDialog(
      context,
      title: 'Excluir investimento?',
      message: '"${inv.name}" e os valores informados serão excluídos definitivamente.',
      confirmLabel: 'Excluir',
      destructive: true,
    );
    if (ok && mounted) _run(() => ref.read(financeStoreProvider.notifier).deleteInvestment(inv.id));
  }

  @override
  Widget build(BuildContext context) => Form(
        key: _form,
        child: FormSheet(
          title: _editing ? 'Editar investimento' : 'Novo investimento',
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
              decoration: const InputDecoration(labelText: 'Nome', hintText: 'Ex.: CDB Banco X 110% CDI'),
              maxLength: 80,
              validator: (v) => (v ?? '').trim().isEmpty ? 'Informe o nome.' : null,
            ),
            DropdownButtonFormField<InvestmentType>(
              isExpanded: true,
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'Categoria'),
              items: [
                for (final t in InvestmentType.values)
                  DropdownMenuItem(
                    value: t,
                    child: Row(children: [Icon(investmentTypeIcon(t), size: 18), const SizedBox(width: 10), Text(t.label)]),
                  ),
              ],
              onChanged: (v) => setState(() => _type = v ?? _type),
            ),
            TextFormField(
              controller: _institution,
              decoration: const InputDecoration(labelText: 'Instituição (opcional)'),
              maxLength: 80,
            ),
            TextFormField(
              controller: _ticker,
              decoration: const InputDecoration(labelText: 'Código/ticker (opcional)', hintText: 'Ex.: PETR4, BTC'),
              textCapitalization: TextCapitalization.characters,
              maxLength: 20,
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

// -----------------------------------------------------------------------------
// Aporte, resgate e rendimento
// -----------------------------------------------------------------------------

Future<void> showMovementForm(
  BuildContext context, {
  required Investment investment,
  required EntryKind kind,
  LedgerEntry? movement,
}) =>
    showAdaptiveForm<void>(
      context,
      builder: (_) => MovementForm(investment: investment, kind: kind, movement: movement),
    );

class MovementForm extends ConsumerStatefulWidget {
  const MovementForm({super.key, required this.investment, required this.kind, this.movement});

  final Investment investment;
  final EntryKind kind;
  final LedgerEntry? movement;

  @override
  ConsumerState<MovementForm> createState() => _MovementFormState();
}

class _MovementFormState extends ConsumerState<MovementForm> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(text: MoneyFormField.initialText(widget.movement?.amount));
  late final _quantity = TextEditingController(
    text: widget.movement?.quantity == null ? '' : formatDecimalBr(widget.movement!.quantity!),
  );
  late final _notes = TextEditingController(text: widget.movement?.notes ?? '');
  late String? _accountId = widget.movement?.accountId;
  late DateTime _date = widget.movement?.occurredOn ?? ref.read(todayProvider);
  bool _busy = false;
  String? _error;

  bool get _editing => widget.movement != null;
  bool get _hasQuantity => widget.kind != EntryKind.investYield;

  String get _title => switch (widget.kind) {
        EntryKind.investContribution => 'Aporte',
        EntryKind.investRedemption => 'Resgate',
        _ => 'Rendimento',
      };

  @override
  void dispose() {
    _amount.dispose();
    _quantity.dispose();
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
    final entry = buildInvestmentMovement(
      kind: widget.kind,
      investment: widget.investment,
      amount: MoneyFormField.read(_amount)!,
      date: _date,
      accountId: _accountId,
      quantity: _hasQuantity ? parseDecimalBr(_quantity.text) : null,
      notes: _notes.text,
      id: widget.movement?.id,
      newId: FinanceStore.newId,
    );
    final store = ref.read(financeStoreProvider.notifier);
    _run(() => _editing ? store.updateEntry(entry) : store.addEntries([entry]));
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: 'Excluir movimentação?',
      message: 'A posição e o saldo da conta (se houver) são recalculados. Esta ação não pode ser desfeita.',
      confirmLabel: 'Excluir',
      destructive: true,
    );
    if (ok && mounted) {
      _run(() => ref.read(financeStoreProvider.notifier).deleteEntries([widget.movement!.id]));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accounts = (ref.watch(financeStoreProvider).value?.accounts ?? const <Account>[])
        .where((a) => !a.isArchived || a.id == _accountId)
        .toList();
    final accountHelp = switch (widget.kind) {
      EntryKind.investContribution => 'De onde saiu o dinheiro. Sem conta: posição de antes do app.',
      EntryKind.investRedemption => 'Para onde foi o dinheiro.',
      _ => 'Conta que recebeu. Sem conta: rendimento reinvestido no próprio ativo.',
    };
    return Form(
      key: _form,
      child: FormSheet(
        title: '${_editing ? 'Editar ${_title.toLowerCase()}' : _title} · ${widget.investment.name}',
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
          MoneyFormField(
            controller: _amount,
            label: widget.kind == EntryKind.investRedemption ? 'Valor recebido' : 'Valor',
          ),
          DateFormField(label: 'Data', value: _date, onChanged: (d) => _date = d),
          DropdownButtonFormField<String?>(
            isExpanded: true,
            initialValue: _accountId,
            decoration: InputDecoration(labelText: 'Conta', helperText: accountHelp, helperMaxLines: 2),
            items: [
              const DropdownMenuItem(value: null, child: Text('Sem conta')),
              for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name)),
            ],
            onChanged: (v) => setState(() => _accountId = v),
          ),
          if (_hasQuantity)
            TextFormField(
              controller: _quantity,
              decoration: const InputDecoration(
                labelText: 'Quantidade (opcional)',
                helperText: 'Para ações, FIIs, ETFs e cripto: cotas/unidades. Calcula o preço médio.',
                helperMaxLines: 2,
              ),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              validator: (v) {
                if ((v ?? '').trim().isEmpty) return null;
                final q = parseDecimalBr(v!);
                return (q == null || q <= Decimal.zero) ? 'Quantidade inválida.' : null;
              },
            ),
          TextFormField(
            controller: _notes,
            decoration: const InputDecoration(labelText: 'Observações (opcional)'),
            maxLength: 1000,
          ),
          if (widget.kind == EntryKind.investContribution)
            Text(
              'Aporte não é despesa: o dinheiro só muda de lugar (da conta para o investimento).',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Valor de mercado informado
// -----------------------------------------------------------------------------

Future<void> showValuationForm(
  BuildContext context, {
  required Investment investment,
  InvestmentValuation? valuation,
  Decimal? quantity,
}) =>
    showAdaptiveForm<void>(
      context,
      builder: (_) => ValuationForm(investment: investment, valuation: valuation, quantity: quantity),
    );

class ValuationForm extends ConsumerStatefulWidget {
  const ValuationForm({super.key, required this.investment, this.valuation, this.quantity});

  final Investment investment;
  final InvestmentValuation? valuation;

  /// Quantidade em carteira (permite informar o preço unitário).
  final Decimal? quantity;

  @override
  ConsumerState<ValuationForm> createState() => _ValuationFormState();
}

class _ValuationFormState extends ConsumerState<ValuationForm> {
  final _form = GlobalKey<FormState>();
  late final _value = TextEditingController(text: MoneyFormField.initialText(widget.valuation?.marketValue));
  final _unitPrice = TextEditingController();
  late final _notes = TextEditingController(text: widget.valuation?.notes ?? '');
  late DateTime _date = widget.valuation?.valuedOn ?? ref.read(todayProvider);
  bool _busy = false;
  String? _error;

  bool get _editing => widget.valuation != null;
  bool get _canUseUnitPrice => widget.quantity != null && widget.quantity! > Decimal.zero;

  @override
  void dispose() {
    _value.dispose();
    _unitPrice.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _fromUnitPrice(String text) {
    final price = Money.tryParse(text);
    if (price == null || !_canUseUnitPrice) return;
    _value.text = MoneyFormField.initialText(price.multiply(widget.quantity!));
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
    // Um valor por dia: se já existe avaliação nesta data, ela é atualizada.
    final sameDay = ref
        .read(financeStoreProvider)
        .value
        ?.investmentValuations
        .where((v) => v.investmentId == widget.investment.id && v.valuedOn == _date)
        .firstOrNull;
    final valuation = InvestmentValuation(
      id: widget.valuation?.id ?? sameDay?.id ?? FinanceStore.newId(),
      investmentId: widget.investment.id,
      valuedOn: _date,
      marketValue: MoneyFormField.read(_value)!,
      notes: _notes.text,
    );
    _run(() => ref.read(financeStoreProvider.notifier).saveInvestmentValuation(valuation));
  }

  Future<void> _delete() async {
    final ok = await confirmDialog(
      context,
      title: 'Excluir valor informado?',
      message: 'O valor atual passa a usar a avaliação anterior (ou o valor aplicado).',
      confirmLabel: 'Excluir',
      destructive: true,
    );
    if (ok && mounted) {
      _run(() => ref.read(financeStoreProvider.notifier).deleteInvestmentValuation(widget.valuation!.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Form(
      key: _form,
      child: FormSheet(
        title: 'Valor de mercado · ${widget.investment.name}',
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
            'Informe quanto a posição inteira vale na data, conforme o extrato da corretora ou do banco. '
            'O app não busca cotações.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          DateFormField(label: 'Data', value: _date, onChanged: (d) => _date = d),
          if (_canUseUnitPrice)
            TextFormField(
              controller: _unitPrice,
              decoration: InputDecoration(
                labelText: 'Preço por unidade (opcional)',
                prefixText: 'R\$ ',
                helperText: 'Calcula o total: ${formatDecimalBr(widget.quantity!)} × preço.',
              ),
              keyboardType: TextInputType.number,
              inputFormatters: [CentsInputFormatter()],
              onChanged: _fromUnitPrice,
            ),
          MoneyFormField(controller: _value, label: 'Valor total da posição', allowZero: true),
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
