import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_financeiro/core/dates/dates.dart';
import 'package:meu_financeiro/core/theme/app_theme.dart';
import 'package:meu_financeiro/data/finance_store.dart';
import 'package:meu_financeiro/domain/models/entities.dart';
import 'package:meu_financeiro/domain/models/enums.dart';
import 'package:meu_financeiro/domain/models/snapshot.dart';
import 'package:meu_financeiro/domain/services/installments.dart';
import 'package:meu_financeiro/features/dashboard/dashboard_page.dart';

import '../domain/helpers.dart';

class _FakeStore extends FinanceStore {
  _FakeStore(this.snapshot);
  final FinanceSnapshot snapshot;

  @override
  Future<FinanceSnapshot> build() async => snapshot;
}

class _FixedMonth extends DashboardMonth {
  @override
  DateTime build() => date(2026, 12, 1);
}

/// Dados sintéticos cobrindo todos os blocos do dashboard.
FinanceSnapshot _sample() {
  final cartao = card('C1', closing: 25, due: 5, limit: '3.000,00');
  return FinanceSnapshot(
    accounts: [account('A', initial: '2.500,00', on: date(2026, 6, 1))],
    cards: [cartao],
    categories: const [
      Category(id: 'ali', kind: CategoryKind.expense, name: 'Alimentação'),
      Category(id: 'mor', kind: CategoryKind.expense, name: 'Moradia'),
      Category(id: 'tra', kind: CategoryKind.expense, name: 'Transporte'),
      Category(id: 'saude', kind: CategoryKind.expense, name: 'Saúde'),
      Category(id: 'lazer', kind: CategoryKind.expense, name: 'Lazer'),
      Category(id: 'edu', kind: CategoryKind.expense, name: 'Educação'),
    ],
    entries: [
      for (var m = 7; m <= 12; m++) income('6.200,00', date(2026, m, 5)),
      for (var m = 7; m <= 12; m++) expense('1.800,00', date(2026, m, 2), category: 'mor'),
      expense('420,30', date(2026, 12, 2), category: 'ali'),
      expense('180,00', date(2026, 12, 2), category: 'tra'),
      expense('95,00', date(2026, 12, 2), category: 'saude'),
      expense('60,00', date(2026, 12, 2), category: 'lazer'),
      expense('49,90', date(2026, 12, 2), category: 'edu'),
      expense('230,00', date(2026, 12, 4), paid: false, category: 'mor'),
      expense('99,00', date(2026, 11, 28), paid: false, category: 'tra'),
      ...buildCardPurchase(
        card: cartao,
        description: 'Notebook',
        total: brl('4.200,00'),
        purchasedOn: date(2026, 11, 10),
        installments: 6,
        categoryId: 'edu',
        newId: newTestId,
      ),
    ],
    goals: [
      Goal(id: 'g', kind: GoalKind.emergencyFund, name: 'Reserva de emergência', target: brl('20.000,00')),
    ],
    goalContributions: [
      GoalContribution(id: 'gc', goalId: 'g', contributedOn: date(2026, 10, 1), amount: brl('5.000,00')),
    ],
  );
}

Future<void> _pump(WidgetTester tester, FinanceSnapshot snapshot, Size size) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      financeStoreProvider.overrideWith(() => _FakeStore(snapshot)),
      todayProvider.overrideWithValue(date(2026, 12, 3)),
      dashboardMonthProvider.overrideWith(_FixedMonth.new),
    ],
    child: MaterialApp(theme: AppTheme.light(), home: const DashboardPage()),
  ));
  await tester.pumpAndSettle();
}

void main() {
  for (final (name, size) in [('celular', const Size(375, 812)), ('computador', const Size(1280, 900))]) {
    testWidgets('dashboard com dados renderiza sem erros de layout ($name)', (tester) async {
      await _pump(tester, _sample(), size);
      expect(tester.takeException(), isNull);
      expect(find.text('Saldo disponível'), findsOneWidget);
      expect(find.text('Dezembro de 2026'), findsOneWidget);
      // R$ 2.500 + 5 receitas de 6.200 − 6 despesas de 1.800 − R$ 805,20 pagos em dezembro.
      expect(find.text('R\$ 21.894,80'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Metas financeiras'), 400);
      expect(find.text('Reserva de emergência'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('sem dados, mostra a orientação e nenhum número inventado', (tester) async {
    await _pump(tester, FinanceSnapshot.empty, const Size(375, 812));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Seu painel está pronto'), findsOneWidget);
    expect(find.text('Nenhuma conta cadastrada'), findsOneWidget);
  });

  testWidgets('trocar de mês atualiza o título', (tester) async {
    await _pump(tester, _sample(), const Size(1280, 900));
    await tester.tap(find.byTooltip('Mês anterior'));
    await tester.pumpAndSettle();
    expect(find.text('Novembro de 2026'), findsOneWidget);
    expect(find.text('Mês atual'), findsOneWidget);
  });
}
