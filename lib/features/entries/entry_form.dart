import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../../core/widgets/category_icons.dart';
import '../../core/widgets/form_fields.dart';
import '../../data/db_errors.dart';
import '../../data/finance_store.dart';
import '../../domain/models/entities.dart';
import '../../domain/models/enums.dart';
import '../../domain/models/ledger_entry.dart';
import '../../domain/models/snapshot.dart';
import '../../domain/services/card_billing.dart';
import '../../domain/services/entry_builder.dart';
import 'entry_actions.dart';

/// Abre o formulário de receita/despesa (novo ou edição).
Future<void> showEntryForm(
  BuildContext context, {
  CategoryKind? kind,
  LedgerEntry? entry,
  String? presetCardId,
  bool presetPending = false,
}) {
  final k = kind ?? (entry!.kind == EntryKind.income ? CategoryKind.income : CategoryKind.expense);
  return showAdaptiveForm<void>(
    context,
    builder: (_) => EntryForm(kind: k, entry: entry, presetCardId: presetCardId, presetPending: presetPending),
  );
}

enum _RecurrenceEnd { never, count, date }

class EntryForm extends ConsumerStatefulWidget {
  const EntryForm({super.key, required this.kind, this.entry, this.presetCardId, this.presetPending = false});

  final CategoryKind kind;
  final LedgerEntry? entry;

  /// Abre já como compra neste cartão (botão "Nova compra" do cartão).
  final String? presetCardId;

  /// Abre já como conta a pagar/receber (tela de Contas a pagar).
  final bool presetPending;

  @override
  ConsumerState<EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends ConsumerState<EntryForm> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _description;
  late final TextEditingController _amount;
  late final TextEditingController _notes;
  final _recurrenceCount = TextEditingController(text: '12');

  String? _categoryId;
  String? _accountId;
  String? _cardId;
  PaymentMethod? _method;
  IncomeType? _incomeType;
  late DateTime _date;
  bool _paid = true;
  DateTime? _dueOn;
  int _cardInstallments = 1;
  bool _splitInAccount = false;
  int _accountInstallments = 2;
  Frequency? _frequency;
  _RecurrenceEnd _end = _RecurrenceEnd.never;
  DateTime? _endDate;
  bool _autoSettle = false;

  bool _busy = false;
  String? _error;

  bool get _income => widget.kind == CategoryKind.income;
  bool get _editing => widget.entry != null;
  bool get _lockedCard => _editing && widget.entry!.cardId != null;
  bool get _cardMode => !_income && _method == PaymentMethod.credit;
  String get _noun => _income ? 'receita' : 'despesa';

  @override
  void initState() {
    super.initState();
    final e = widget.entry;
    final snapshot = ref.read(financeStoreProvider).value;
    _description = TextEditingController(text: e?.description ?? '');
    _amount = TextEditingController(text: MoneyFormField.initialText(e?.amount));
    _notes = TextEditingController(text: e?.notes ?? '');
    _date = e?.isPaid == true ? e!.paidOn! : (e?.occurredOn ?? ref.read(todayProvider));
    if (e != null) {
      _categoryId = e.categoryId;
      _accountId = e.accountId;
      _cardId = e.cardId;
      _method = e.cardId != null ? PaymentMethod.credit : e.paymentMethod;
      _incomeType = e.incomeType;
      _paid = e.isPaid;
      _dueOn = e.dueOn;
      if (e.cardId != null) _date = e.occurredOn;
    } else {
      _method = _income ? null : PaymentMethod.pix;
      _applyDefaultAccount(snapshot);
      if (!_income && widget.presetCardId != null) {
        _method = PaymentMethod.credit;
        _cardId = widget.presetCardId;
      }
      if (widget.presetPending) {
        _paid = false;
        _dueOn = _date;
      }
    }
  }

  bool _defaultAccountApplied = false;

  /// Conta padrão (a primeira conta ativa do saldo disponível), aplicada uma
  /// única vez — mesmo que os dados terminem de carregar depois de abrir.
  void _applyDefaultAccount(FinanceSnapshot? snapshot) {
    if (_editing || _defaultAccountApplied || snapshot == null) return;
    _defaultAccountApplied = true;
    final active = snapshot.accounts.where((a) => !a.isArchived && a.includeInTotals).toList();
    if (_accountId == null && active.isNotEmpty) _accountId = active.first.id;
  }

  @override
  void dispose() {
    _description.dispose();
    _amount.dispose();
    _notes.dispose();
    _recurrenceCount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final snapshot = ref.read(financeStoreProvider).value;
    if (snapshot == null) return;
    final amount = MoneyFormField.read(_amount)!;
    final store = ref.read(financeStoreProvider.notifier);

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_editing) {
        await store.updateEntry(_editedEntry(amount));
      } else {
        final draft = EntryDraft(
          kind: widget.kind,
          description: _description.text,
          amount: amount,
          categoryId: _categoryId!,
          date: (_income && !_paid) ? _dueOn! : _date,
          paid: _splitInAccount ? false : _paid,
          dueOn: _splitInAccount ? (_dueOn ?? _date) : _dueOn,
          accountId: _cardMode ? null : _accountId,
          card: _cardMode ? snapshot.card(_cardId) : null,
          paymentMethod: _income ? null : _method,
          incomeType: _income ? _incomeType : null,
          installments: _cardMode ? _cardInstallments : (_splitInAccount ? _accountInstallments : 1),
          notes: _notes.text,
        );
        if (_frequency != null) {
          final recurrence = buildRecurrence(
            draft,
            id: FinanceStore.newId(),
            frequency: _frequency!,
            endOn: _end == _RecurrenceEnd.date ? _endDate : null,
            maxOccurrences: _end == _RecurrenceEnd.count ? int.tryParse(_recurrenceCount.text) : null,
            autoSettle: !_cardMode && _autoSettle,
          );
          if (_cardMode || _paid) {
            final first = buildEntries(draft, newId: FinanceStore.newId).first;
            await store.addRecurrenceWithFirst(recurrence, first);
          } else {
            await store.addRecurrence(recurrence);
          }
        } else {
          await store.addEntries(buildEntries(draft, newId: FinanceStore.newId));
        }
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = dbErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Edição altera só este lançamento (parcela/ocorrência), mantendo vínculos.
  LedgerEntry _editedEntry(Money amount) {
    final old = widget.entry!;
    if (old.cardId != null) {
      return LedgerEntry(
        id: old.id,
        kind: old.kind,
        status: old.status,
        description: _description.text.trim(),
        amount: amount,
        occurredOn: old.occurredOn,
        paidOn: old.paidOn,
        cardId: old.cardId,
        invoiceDueOn: old.invoiceDueOn,
        categoryId: _categoryId,
        paymentMethod: old.paymentMethod,
        installmentGroupId: old.installmentGroupId,
        installmentNumber: old.installmentNumber,
        installmentCount: old.installmentCount,
        recurrenceId: old.recurrenceId,
        recurrenceSeq: old.recurrenceSeq,
        notes: _notes.text,
      );
    }
    // Conta com vencimento já paga: a data editada é a do pagamento; a do fato fica.
    final occurred = (_income && !_paid) ? _dueOn! : ((_paid && old.dueOn != null) ? old.occurredOn : _date);
    return LedgerEntry(
      id: old.id,
      kind: old.kind,
      status: _paid ? EntryStatus.paid : EntryStatus.pending,
      description: _description.text.trim(),
      amount: amount,
      occurredOn: occurred,
      dueOn: _paid ? old.dueOn : _dueOn,
      paidOn: _paid ? _date : null,
      accountId: _accountId,
      categoryId: _categoryId,
      paymentMethod: _income ? null : _method,
      incomeType: _income ? _incomeType : null,
      installmentGroupId: old.installmentGroupId,
      installmentNumber: old.installmentNumber,
      installmentCount: old.installmentCount,
      recurrenceId: old.recurrenceId,
      recurrenceSeq: old.recurrenceSeq,
      notes: _notes.text,
    );
  }

  Future<void> _delete() async {
    final deleted = await deleteEntryFlow(context, ref, widget.entry!);
    if (deleted && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(financeStoreProvider).value;
    _applyDefaultAccount(snapshot);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final categories = (snapshot?.categories ?? const <Category>[])
        .where((c) => c.kind == widget.kind && (!c.isArchived || c.id == _categoryId))
        .toList();
    final accounts = (snapshot?.accounts ?? const <Account>[])
        .where((a) => !a.isArchived || a.id == _accountId)
        .toList();
    final cards = (snapshot?.cards ?? const <CreditCard>[])
        .where((c) => !c.isArchived || c.id == _cardId)
        .toList();
    final selectedCard = cards.where((c) => c.id == _cardId).firstOrNull;
    final e = widget.entry;

    String? info;
    if (e?.installmentGroupId != null) {
      info = 'Parcela ${e!.installmentNumber}/${e.installmentCount}: as alterações valem só para esta parcela.';
    } else if (e?.recurrenceId != null) {
      info = 'Lançamento recorrente: as alterações valem só para esta ocorrência.';
    }

    final children = <Widget>[
      if (info != null) Text(info, style: muted),
      TextFormField(
        controller: _description,
        decoration: InputDecoration(labelText: 'Descrição', hintText: _income ? 'Ex.: Salário' : 'Ex.: Mercado'),
        textCapitalization: TextCapitalization.sentences,
        maxLength: 120,
        validator: (v) => (v ?? '').trim().isEmpty ? 'Informe a descrição.' : null,
      ),
      MoneyFormField(
        controller: _amount,
        label: (_cardMode && _cardInstallments > 1) || _splitInAccount ? 'Valor total' : 'Valor',
      ),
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
        onChanged: (v) => setState(() => _categoryId = v),
        validator: (v) => v == null ? 'Escolha a categoria.' : null,
      ),
      if (!_income)
        DropdownButtonFormField<PaymentMethod>(
          isExpanded: true,
          initialValue: _method,
          decoration: const InputDecoration(labelText: 'Forma de pagamento'),
          items: [
            for (final m in PaymentMethod.values)
              DropdownMenuItem(
                value: m,
                enabled: m != PaymentMethod.credit || cards.isNotEmpty,
                child: Text(m == PaymentMethod.credit && cards.isEmpty ? '${m.label} (cadastre um cartão)' : m.label),
              ),
          ],
          onChanged: _lockedCard
              ? null
              : (v) => setState(() {
                    _method = v;
                    if (_cardMode) {
                      _cardId ??= cards.firstOrNull?.id;
                      _splitInAccount = false;
                    }
                  }),
        ),
      if (_cardMode) ...[
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _cardId,
          decoration: const InputDecoration(labelText: 'Cartão'),
          items: [for (final c in cards) DropdownMenuItem(value: c.id, child: Text(c.name))],
          onChanged: _lockedCard ? null : (v) => setState(() => _cardId = v),
          validator: (v) => v == null ? 'Escolha o cartão.' : null,
        ),
        if (!_lockedCard) ...[
          DateFormField(label: 'Data da compra', value: _date, onChanged: (d) => setState(() => _date = d)),
          DropdownButtonFormField<int>(
            isExpanded: true,
            initialValue: _cardInstallments,
            decoration: const InputDecoration(labelText: 'Parcelas'),
            items: [
              for (var n = 1; n <= 24; n++) DropdownMenuItem(value: n, child: Text(n == 1 ? 'À vista' : '${n}x')),
            ],
            onChanged: (v) => setState(() {
              _cardInstallments = v ?? 1;
              if (_cardInstallments > 1) _frequency = null; // parcelado não se repete
            }),
          ),
          if (selectedCard != null) Text(_invoiceHint(selectedCard), style: muted),
        ] else
          Text(
            'Compra de ${formatDateBr(e!.occurredOn)} na fatura que vence em ${formatDateBr(e.invoiceDueOn!)}. '
            'Data e cartão são definidos pela compra original.',
            style: muted,
          ),
      ] else ...[
        if (!_splitInAccount)
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: true, label: Text(_income ? 'Recebida' : 'Paga')),
              ButtonSegment(value: false, label: Text(_income ? 'A receber' : 'A pagar')),
            ],
            selected: {_paid},
            onSelectionChanged: (s) => setState(() {
              _paid = s.first;
              if (!_paid) _dueOn ??= _date;
            }),
          ),
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: accounts.any((a) => a.id == _accountId) ? _accountId : null,
          decoration: InputDecoration(
            labelText: _income ? 'Conta de destino' : 'Conta utilizada',
            helperText: (_paid && !_splitInAccount) ? null : 'Opcional enquanto estiver pendente',
          ),
          items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
          onChanged: (v) => setState(() => _accountId = v),
          validator: (v) => (_paid && !_splitInAccount && v == null)
              ? (accounts.isEmpty ? 'Cadastre uma conta em Contas bancárias.' : 'Escolha a conta.')
              : null,
        ),
        if (_paid && !_splitInAccount)
          DateFormField(
            // Cada campo de data tem a sua chave: ao alternar pago/pendente,
            // o campo não reaproveita a data mostrada pelo outro.
            key: const ValueKey('data-efetivacao'),
            label: _income ? 'Data de recebimento' : 'Data da compra/pagamento',
            value: _date,
            onChanged: (d) => _date = d,
          )
        else ...[
          if (!_income)
            DateFormField(
              key: const ValueKey('data-compra'),
              label: 'Data da compra',
              value: _date,
              onChanged: (d) => _date = d,
            ),
          DateFormField(
            key: const ValueKey('data-vencimento'),
            label: _splitInAccount ? 'Vencimento da 1ª parcela' : (_income ? 'Data prevista' : 'Vencimento'),
            value: _dueOn,
            onChanged: (d) => setState(() => _dueOn = d),
          ),
        ],
        if (!_editing && !_income && _frequency == null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Parcelado (carnê, boleto, crediário)'),
            value: _splitInAccount,
            onChanged: (v) => setState(() {
              _splitInAccount = v;
              if (v) _dueOn ??= _date;
            }),
          ),
        if (_splitInAccount)
          DropdownButtonFormField<int>(
            isExpanded: true,
            initialValue: _accountInstallments,
            decoration: const InputDecoration(labelText: 'Número de parcelas'),
            items: [for (var n = 2; n <= 60; n++) DropdownMenuItem(value: n, child: Text('${n}x'))],
            onChanged: (v) => setState(() => _accountInstallments = v ?? 2),
          ),
      ],
      if (_income)
        DropdownButtonFormField<IncomeType?>(
          isExpanded: true,
          initialValue: _incomeType,
          decoration: const InputDecoration(labelText: 'Tipo de receita'),
          items: [
            const DropdownMenuItem(value: null, child: Text('Não informar')),
            for (final t in IncomeType.values) DropdownMenuItem(value: t, child: Text(t.label)),
          ],
          onChanged: (v) => setState(() => _incomeType = v),
        ),
      if (!_editing && !_splitInAccount && _cardInstallments == 1) ..._recurrenceFields(muted),
      TextFormField(
        controller: _notes,
        decoration: const InputDecoration(labelText: 'Observações (opcional)'),
        maxLines: 2,
        maxLength: 1000,
      ),
    ];

    return Form(
      key: _form,
      child: FormSheet(
        title: _editing ? 'Editar $_noun' : 'Nova $_noun',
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
        children: children,
      ),
    );
  }

  List<Widget> _recurrenceFields(TextStyle? muted) => [
        DropdownButtonFormField<Frequency?>(
          isExpanded: true,
          initialValue: _frequency,
          decoration: const InputDecoration(labelText: 'Repetição'),
          items: [
            const DropdownMenuItem(value: null, child: Text('Não se repete')),
            for (final f in Frequency.values) DropdownMenuItem(value: f, child: Text(f.label)),
          ],
          onChanged: (v) => setState(() => _frequency = v),
        ),
        if (_frequency != null) ...[
          SegmentedButton<_RecurrenceEnd>(
            segments: const [
              ButtonSegment(value: _RecurrenceEnd.never, label: Text('Sem fim')),
              ButtonSegment(value: _RecurrenceEnd.count, label: Text('Nº de vezes')),
              ButtonSegment(value: _RecurrenceEnd.date, label: Text('Até a data')),
            ],
            selected: {_end},
            onSelectionChanged: (s) => setState(() => _end = s.first),
          ),
          if (_end == _RecurrenceEnd.count)
            TextFormField(
              controller: _recurrenceCount,
              decoration: const InputDecoration(labelText: 'Quantas vezes (incluindo esta)'),
              keyboardType: TextInputType.number,
              validator: (v) {
                final n = int.tryParse(v ?? '');
                return (n == null || n < 2 || n > 600) ? 'Informe de 2 a 600.' : null;
              },
            ),
          if (_end == _RecurrenceEnd.date)
            DateFormField(label: 'Última data', value: _endDate, onChanged: (d) => _endDate = d),
          if (!_cardMode)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_income ? 'Recebimento automático' : 'Débito automático'),
              subtitle: Text(_income
                  ? 'Marca como recebida na data de cada ocorrência.'
                  : 'Marca como paga no vencimento de cada ocorrência.'),
              value: _autoSettle,
              onChanged: (v) => setState(() => _autoSettle = v),
            ),
          Text(
            _cardMode
                ? 'As próximas cobranças entram no cartão conforme as datas chegam.'
                : 'As próximas ocorrências aparecem como pendentes até o fim do mês seguinte.',
            style: muted,
          ),
        ],
      ];

  String _invoiceHint(CreditCard card) {
    final billing = CardBilling.of(card);
    final due = billing.invoiceDueForPurchase(_date);
    final amount = Money.tryParse(_amount.text);
    final parts = (amount != null && amount.isPositive && _cardInstallments > 1)
        ? ' · ${_cardInstallments}x: 1ª de ${amount.split(_cardInstallments).first.format()}'
        : '';
    return 'Entra na fatura que vence em ${formatDateBr(due)}$parts.';
  }
}
