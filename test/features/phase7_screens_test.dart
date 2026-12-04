import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_financeiro/core/dates/dates.dart';
import 'package:meu_financeiro/core/theme/app_theme.dart';
import 'package:meu_financeiro/data/finance_store.dart';
import 'package:meu_financeiro/domain/models/entities.dart';
import 'package:meu_financeiro/domain/models/enums.dart';
import 'package:meu_financeiro/domain/models/snapshot.dart';
import 'package:meu_financeiro/features/planning/planning_forms.dart';
import 'package:meu_financeiro/features/planning/planning_page.dart';

import '../domain/helpers.dart';

class _FakeStore extends FinanceStore {
  _FakeStore(this.snapshot);
  final FinanceSnapshot snapshot;
  final budgets = <Budget>[];
  final goals = <(Goal, GoalContribution?)>[];
  final contributions = <GoalContribution>[];

  @override
  Future<FinanceSnapshot> build() async => snapshot;

  @override
  Future<void> saveBudgets(List<Budget> b) async => budgets.addAll(b);

  @override
  Future<void> saveGoal(Goal g, {GoalContribution? firstContribution}) async => goals.add((g, firstContribution));

  @override
  Future<void> saveGoalContribution(GoalContribution c) async => contributions.add(c);
}

final _viagem = Goal(
  id: 'viagem',
  kind: GoalKind.objective,
  name: 'Viagem',
  target: brl('10.000,00'),
  targetOn: date(2027, 12, 1),
);

final _reserva = Goal(
  id: 'reserva',
  kind: GoalKind.emergencyFund,
  name: 'Reserva da família',
  target: brl('8.100,00'),
  accountId: 'A',
);

FinanceSnapshot _snapshot() => FinanceSnapshot(
      accounts: [account('A', initial: '5.000,00', on: date(2026, 1, 1))],
      categories: const [
        Category(id: 'ali', kind: CategoryKind.expense, name: 'Alimentação'),
        Category(id: 'cat', kind: CategoryKind.expense, name: 'Compras'),
      ],
      settings: const AppSettings(budgetAlertPercent: 80),
      entries: [
        expense('850,00', date(2026, 12, 2), category: 'ali'),
        expense('100,00', date(2026, 12, 1), category: 'cat'),
      ],
      budgets: [
        Budget(id: 'b0', month: date(2026, 12, 1), limit: brl('1.000,00')),
        Budget(id: 'b1', month: date(2026, 12, 1), categoryId: 'ali', limit: brl('1.000,00')),
        Budget(id: 'b2', month: date(2026, 12, 1), categoryId: 'cat', limit: brl('500,00')),
      ],
      goals: [_viagem, _reserva],
      goalContributions: [
        GoalContribution(id: 'c1', goalId: 'viagem', contributedOn: date(2026, 11, 10), amount: brl('2.500,00')),
      ],
    );

/// A lista vertical da aba aberta (a TabBarView também é rolável, na horizontal).
final _vertical = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;

Future<_FakeStore> _pump(WidgetTester tester, Widget home, Size size, {double dpr = 2}) async {
  tester.view.physicalSize = size * dpr;
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
  final store = _FakeStore(_snapshot());
  await tester.pumpWidget(ProviderScope(
    overrides: [
      financeStoreProvider.overrideWith(() => store),
      todayProvider.overrideWithValue(date(2026, 12, 3)),
    ],
    child: MaterialApp(theme: AppTheme.light(), home: home),
  ));
  await tester.pumpAndSettle();
  return store;
}

void main() {
  for (final (name, size) in [('celular', const Size(375, 812)), ('computador', const Size(1280, 900))]) {
    testWidgets('orçamento: planejado × realizado e alertas ($name)', (tester) async {
      await _pump(tester, const PlanningPage(), size);
      expect(tester.takeException(), isNull);
      // Total: 950 de 1.000 (95%); Alimentação 85%: ambos acima dos 80%.
      expect(find.textContaining('Orçamento total do mês: 95% do limite'), findsOneWidget);
      expect(find.textContaining('Alimentação: 85% do limite'), findsOneWidget);
      expect(find.textContaining('Compras: 20%'), findsNothing, reason: 'Compras está dentro do limite');
      await tester.scrollUntilVisible(find.text('Gasto R\$ 100,00 de R\$ 500,00 · resta R\$ 400,00'), 200, scrollable: _vertical);
      expect(tester.takeException(), isNull);
      // Novembro não tem orçamento: nada a copiar.
      final copy = tester.widget<OutlinedButton>(
        find.ancestor(of: find.text('Copiar de nov/26'), matching: find.byWidgetPredicate((w) => w is OutlinedButton)),
      );
      expect(copy.onPressed, isNull);
    });

    testWidgets('metas: aportes, saldo de conta e valor mensal ($name)', (tester) async {
      await _pump(tester, const PlanningPage(), size);
      await tester.tap(find.widgetWithText(Tab, 'Metas'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        find.text('R\$ 2.500,00 de R\$ 10.000,00 (25%) · guardar R\$ 625,00/mês por 12 meses'),
        findsOneWidget,
      );
      // Reserva acompanha o saldo da conta: 5.000 − 950 = 4.050 de 8.100.
      await tester.scrollUntilVisible(find.textContaining('R\$ 4.050,00 de R\$ 8.100,00 (50%)'), 200, scrollable: _vertical);
      expect(find.textContaining('saldo de Conta A'), findsOneWidget);
      expect(find.text('Guardar / retirar'), findsOneWidget,
          reason: 'meta vinculada à conta não recebe aportes manuais');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('definir limite total reaproveita o orçamento do mês (sem duplicar)', (tester) async {
    final store = await _pump(tester, const PlanningPage(), const Size(1000, 1600), dpr: 1);
    await tester.tap(find.text('Definir limite'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Limite'), '120000');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    final b = store.budgets.single;
    expect((b.id, b.categoryId, b.month, b.limit), ('b0', null, date(2026, 12, 1), brl('1.200,00')));
  });

  testWidgets('copiar orçamentos de dezembro para janeiro', (tester) async {
    final store = await _pump(tester, const PlanningPage(), const Size(1000, 1600), dpr: 1);
    await tester.tap(find.byTooltip('Próximo mês'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nenhum limite neste mês'), findsOneWidget);
    await tester.tap(find.text('Copiar de dez/26'));
    await tester.pumpAndSettle();
    expect(store.budgets.length, 3);
    expect(store.budgets.every((b) => b.month == date(2027, 1, 1)), isTrue);
    expect(store.budgets.map((b) => b.id).toSet().intersection({'b0', 'b1', 'b2'}), isEmpty);
  });

  testWidgets('retirada de meta grava valor negativo', (tester) async {
    final store = await _pump(tester, const PlanningPage(), const Size(1000, 1600), dpr: 1);
    await tester.tap(find.widgetWithText(Tab, 'Metas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar / retirar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retirar'));
    await tester.enterText(find.byType(TextFormField).first, '10000');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    final c = store.contributions.single;
    expect((c.goalId, c.amount, c.contributedOn), ('viagem', brl('-100,00'), date(2026, 12, 3)));
  });

  testWidgets('nova meta já registra o valor guardado', (tester) async {
    final store = await _pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(onPressed: () => showGoalForm(context), child: const Text('abrir')),
        ),
      ),
      const Size(1000, 1600),
      dpr: 1,
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Nome'), 'Carro novo');
    await tester.enterText(find.widgetWithText(TextFormField, 'Valor da meta'), '3000000');
    await tester.enterText(find.widgetWithText(TextFormField, 'Já guardado (opcional)'), '50000');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    final (goal, first) = store.goals.single;
    expect((goal.name, goal.target, goal.accountId), ('Carro novo', brl('30.000,00'), null));
    expect((first!.goalId, first.amount, first.contributedOn), (goal.id, brl('500,00'), date(2026, 12, 3)));
  });
}
