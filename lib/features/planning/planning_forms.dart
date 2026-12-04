import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../../core/widgets/form_fields.dart';
import '../../data/db_errors.dart';
import '../../data/finance_store.dart';
import '../../domain/models/entities.dart';
import '../../domain/models/enums.dart';

/// Base comum: executa a gravação, fecha ao concluir e mostra o erro traduzido.
mixin _Saving<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool busy = false;
  String? error;

  Future<void> run(Future<void> Function() action) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => error = dbErrorMessage(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget deleteButton(VoidCallback onPressed) => TextButton.icon(
        onPressed: busy ? null : onPressed,
        icon: const Icon(Icons.delete_outline, size: 18),
        label: const Text('Excluir'),
      );
}

// -----------------------------------------------------------------------------
// Orçamento
// -----------------------------------------------------------------------------

Future<void> showBudgetForm(BuildContext context, {required DateTime month, Budget? budget}) =>
    showAdaptiveForm<void>(context, builder: (_) => BudgetForm(month: month, budget: budget));

class BudgetForm extends ConsumerStatefulWidget {
  const BudgetForm({super.key, required this.month, this.budget});

  final DateTime month;
  final Budget? budget;

  @override
  ConsumerState<BudgetForm> createState() => _BudgetFormState();
}

class _BudgetFormState extends ConsumerState<BudgetForm> with _Saving {
  final _form = GlobalKey<FormState>();
  late final _limit = TextEditingController(text: MoneyFormField.initialText(widget.budget?.limit));
  late String? _categoryId = widget.budget?.categoryId;

  @override
  void dispose() {
    _limit.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final m = monthStart(widget.month);
    final same = ref
        .read(financeStoreProvider)
        .value
        ?.budgets
        .where((b) => b.month == m && b.categoryId == _categoryId)
        .firstOrNull;
    run(() => ref.read(financeStoreProvider.notifier).saveBudgets([
          Budget(
            id: widget.budget?.id ?? same?.id ?? FinanceStore.newId(),
            month: m,
            categoryId: _categoryId,
            limit: MoneyFormField.read(_limit)!,
          ),
        ]));
  }

  @override
  Widget build(BuildContext context) {
    final categories = (ref.watch(financeStoreProvider).value?.categories ?? const <Category>[])
        .where((c) => c.kind == CategoryKind.expense && (!c.isArchived || c.id == _categoryId))
        .toList();
    return Form(
      key: _form,
      child: FormSheet(
        title: 'Orçamento de ${formatMonthYear(widget.month)}',
        busy: busy,
        error: error,
        onSave: _save,
        extraAction: widget.budget == null
            ? null
            : deleteButton(() async {
                final ok = await confirmDialog(
                  context,
                  title: 'Excluir orçamento?',
                  message: 'O limite deste mês deixa de existir; os lançamentos não mudam.',
                  confirmLabel: 'Excluir',
                  destructive: true,
                );
                if (ok && mounted) run(() => ref.read(financeStoreProvider.notifier).deleteBudget(widget.budget!.id));
              }),
        children: [
          DropdownButtonFormField<String?>(
            isExpanded: true,
            initialValue: _categoryId,
            decoration: const InputDecoration(labelText: 'Aplica-se a'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Todas as despesas do mês (total)')),
              for (final c in categories) DropdownMenuItem(value: c.id, child: Text(c.name)),
            ],
            onChanged: widget.budget == null ? (v) => setState(() => _categoryId = v) : null,
          ),
          MoneyFormField(controller: _limit, label: 'Limite'),
          Text(
            'Compras no cartão contam no mês da fatura, como no restante do app.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Metas
// -----------------------------------------------------------------------------

Future<void> showGoalForm(BuildContext context, {Goal? goal}) =>
    showAdaptiveForm<void>(context, builder: (_) => GoalForm(goal: goal));

class GoalForm extends ConsumerStatefulWidget {
  const GoalForm({super.key, this.goal});

  final Goal? goal;

  @override
  ConsumerState<GoalForm> createState() => _GoalFormState();
}

class _GoalFormState extends ConsumerState<GoalForm> with _Saving {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.goal?.name ?? '');
  late final _target = TextEditingController(text: MoneyFormField.initialText(widget.goal?.target));
  late final _notes = TextEditingController(text: widget.goal?.notes ?? '');
  final _initial = TextEditingController();
  late GoalKind _kind = widget.goal?.kind ?? GoalKind.saving;
  late DateTime? _targetOn = widget.goal?.targetOn;
  late String? _accountId = widget.goal?.accountId;
  late bool _archived = widget.goal?.isArchived ?? false;

  bool get _editing => widget.goal != null;

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    _notes.dispose();
    _initial.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final goal = Goal(
      id: widget.goal?.id ?? FinanceStore.newId(),
      kind: _kind,
      name: _name.text.trim(),
      target: MoneyFormField.read(_target)!,
      targetOn: _targetOn,
      accountId: _accountId,
      isArchived: _archived,
      notes: _notes.text,
    );
    final initial = Money.tryParse(_initial.text);
    final first = (!_editing && _accountId == null && initial != null && initial.isPositive)
        ? GoalContribution(
            id: FinanceStore.newId(),
            goalId: goal.id,
            contributedOn: ref.read(todayProvider),
            amount: initial,
            notes: 'Valor já guardado ao criar a meta',
          )
        : null;
    run(() => ref.read(financeStoreProvider.notifier).saveGoal(goal, firstContribution: first));
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    final accounts = (ref.watch(financeStoreProvider).value?.accounts ?? const <Account>[])
        .where((a) => !a.isArchived || a.id == _accountId)
        .toList();
    return Form(
      key: _form,
      child: FormSheet(
        title: _editing ? 'Editar meta' : 'Nova meta',
        busy: busy,
        error: error,
        onSave: _save,
        extraAction: !_editing
            ? null
            : deleteButton(() async {
                final ok = await confirmDialog(
                  context,
                  title: 'Excluir meta?',
                  message: '"${widget.goal!.name}" e os aportes registrados nela serão excluídos definitivamente.',
                  confirmLabel: 'Excluir',
                  destructive: true,
                );
                if (ok && mounted) run(() => ref.read(financeStoreProvider.notifier).deleteGoal(widget.goal!.id));
              }),
        children: [
          DropdownButtonFormField<GoalKind>(
            isExpanded: true,
            initialValue: _kind,
            decoration: const InputDecoration(labelText: 'Tipo'),
            items: [for (final k in GoalKind.values) DropdownMenuItem(value: k, child: Text(k.label))],
            onChanged: (v) => setState(() => _kind = v ?? _kind),
          ),
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Nome', hintText: 'Ex.: Viagem, Reserva de 6 meses'),
            maxLength: 80,
            validator: (v) => (v ?? '').trim().isEmpty ? 'Informe o nome.' : null,
          ),
          MoneyFormField(controller: _target, label: 'Valor da meta'),
          DateFormField(
            label: 'Data-alvo (opcional)',
            value: _targetOn,
            required: false,
            onChanged: (d) => setState(() => _targetOn = d),
          ),
          DropdownButtonFormField<String?>(
            isExpanded: true,
            initialValue: _accountId,
            decoration: const InputDecoration(labelText: 'Acompanhar por'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Aportes registrados na meta')),
              for (final a in accounts) DropdownMenuItem(value: a.id, child: Text('Saldo da conta ${a.name}')),
            ],
            onChanged: (v) => setState(() => _accountId = v),
          ),
          if (!_editing && _accountId == null)
            MoneyFormField(controller: _initial, label: 'Já guardado (opcional)', allowZero: true, optional: true),
          Text(
            _accountId == null
                ? 'O progresso é a soma dos aportes e retiradas que você registrar.'
                : 'O progresso é o saldo atual da conta escolhida (ex.: uma poupança só para a meta).',
            style: muted,
          ),
          if (_editing)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Arquivada'),
              value: _archived,
              onChanged: (v) => setState(() => _archived = v),
            ),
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

// -----------------------------------------------------------------------------
// Aporte/retirada em meta
// -----------------------------------------------------------------------------

Future<void> showContributionForm(BuildContext context, {required Goal goal, GoalContribution? contribution}) =>
    showAdaptiveForm<void>(context, builder: (_) => ContributionForm(goal: goal, contribution: contribution));

class ContributionForm extends ConsumerStatefulWidget {
  const ContributionForm({super.key, required this.goal, this.contribution});

  final Goal goal;
  final GoalContribution? contribution;

  @override
  ConsumerState<ContributionForm> createState() => _ContributionFormState();
}

class _ContributionFormState extends ConsumerState<ContributionForm> with _Saving {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(text: MoneyFormField.initialText(widget.contribution?.amount.abs()));
  late final _notes = TextEditingController(text: widget.contribution?.notes ?? '');
  late bool _withdraw = widget.contribution?.amount.isNegative ?? false;
  late DateTime _date = widget.contribution?.contributedOn ?? ref.read(todayProvider);

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    final amount = MoneyFormField.read(_amount)!;
    run(() => ref.read(financeStoreProvider.notifier).saveGoalContribution(GoalContribution(
          id: widget.contribution?.id ?? FinanceStore.newId(),
          goalId: widget.goal.id,
          contributedOn: _date,
          amount: _withdraw ? -amount : amount,
          notes: _notes.text,
        )));
  }

  @override
  Widget build(BuildContext context) => Form(
        key: _form,
        child: FormSheet(
          title: widget.goal.name,
          busy: busy,
          error: error,
          onSave: _save,
          extraAction: widget.contribution == null
              ? null
              : deleteButton(() async {
                  final ok = await confirmDialog(
                    context,
                    title: 'Excluir registro?',
                    message: 'O progresso da meta é recalculado.',
                    confirmLabel: 'Excluir',
                    destructive: true,
                  );
                  if (ok && mounted) {
                    run(() => ref.read(financeStoreProvider.notifier).deleteGoalContribution(widget.contribution!.id));
                  }
                }),
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Guardar')),
                ButtonSegment(value: true, label: Text('Retirar')),
              ],
              selected: {_withdraw},
              onSelectionChanged: (s) => setState(() => _withdraw = s.first),
            ),
            MoneyFormField(controller: _amount),
            DateFormField(label: 'Data', value: _date, onChanged: (d) => _date = d),
            TextFormField(
              controller: _notes,
              decoration: const InputDecoration(labelText: 'Observações (opcional)'),
              maxLength: 500,
            ),
          ],
        ),
      );
}
