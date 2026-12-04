import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_financeiro/core/dates/dates.dart';
import 'package:meu_financeiro/core/theme/app_theme.dart';
import 'package:meu_financeiro/data/finance_store.dart';
import 'package:meu_financeiro/domain/models/entities.dart';
import 'package:meu_financeiro/domain/models/enums.dart';
import 'package:meu_financeiro/domain/models/ledger_entry.dart';
import 'package:meu_financeiro/domain/models/snapshot.dart';
import 'package:meu_financeiro/domain/services/entry_builder.dart';
import 'package:meu_financeiro/features/investments/investment_detail_page.dart';
import 'package:meu_financeiro/features/investments/investments_page.dart';
import 'package:meu_financeiro/features/patrimony/patrimony_forms.dart';
import 'package:meu_financeiro/features/patrimony/patrimony_page.dart';

import '../domain/helpers.dart';

class _FakeStore extends FinanceStore {
  _FakeStore(this.snapshot);
  final FinanceSnapshot snapshot;
  final saved = <LedgerEntry>[];
  final items = <(PatrimonyItem, PatrimonyValuation?)>[];

  @override
  Future<FinanceSnapshot> build() async => snapshot;

  @override
  Future<void> addEntries(List<LedgerEntry> entries) async {
    for (final e in entries) {
      expect(e.validate(), isEmpty);
    }
    saved.addAll(entries);
  }

  @override
  Future<void> savePatrimonyItem(PatrimonyItem i, {PatrimonyValuation? firstValue}) async =>
      items.add((i, firstValue));
}

const _cdb = Investment(id: 'cdb', name: 'CDB Banco X', type: InvestmentType.cdb);
const _acao = Investment(id: 'acao', name: 'Ação ABC', type: InvestmentType.stock);

FinanceSnapshot _snapshot() => FinanceSnapshot(
      accounts: [account('A', initial: '5.000,00', on: date(2026, 1, 1))],
      investments: const [_cdb, _acao],
      entries: [
        buildInvestmentMovement(
          kind: EntryKind.investContribution,
          investment: _cdb,
          amount: brl('1.000,00'),
          date: date(2026, 2, 1),
          accountId: 'A',
          newId: newTestId,
        ),
        buildInvestmentMovement(
          kind: EntryKind.investContribution,
          investment: _acao,
          amount: brl('500,00'),
          date: date(2026, 3, 1),
          quantity: Decimal.parse('20'),
          newId: newTestId,
        ),
      ],
      investmentValuations: [
        InvestmentValuation(id: 'v', investmentId: 'cdb', valuedOn: date(2026, 11, 30), marketValue: brl('1.100,00')),
      ],
      patrimonyItems: const [
        PatrimonyItem(id: 'carro', type: PatrimonyType.vehicle, name: 'Carro'),
        PatrimonyItem(id: 'fin', type: PatrimonyType.financing, name: 'Financiamento do carro'),
      ],
      patrimonyValuations: [
        PatrimonyValuation(id: 'p1', itemId: 'carro', valuedOn: date(2026, 1, 1), value: brl('40.000,00')),
        PatrimonyValuation(id: 'p2', itemId: 'fin', valuedOn: date(2026, 1, 1), value: brl('15.000,00')),
      ],
    );

Future<_FakeStore> _pump(WidgetTester tester, Widget page, Size size, {double dpr = 2}) async {
  tester.view.physicalSize = size * dpr;
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
  final store = _FakeStore(_snapshot());
  await tester.pumpWidget(ProviderScope(
    overrides: [
      financeStoreProvider.overrideWith(() => store),
      todayProvider.overrideWithValue(date(2026, 12, 3)),
    ],
    child: MaterialApp(theme: AppTheme.light(), home: page),
  ));
  await tester.pumpAndSettle();
  return store;
}

void main() {
  for (final (name, size) in [('celular', const Size(375, 812)), ('computador', const Size(1280, 900))]) {
    testWidgets('investimentos: valor, resultado e aviso sem cotação ($name)', (tester) async {
      await _pump(tester, const InvestmentsPage(), size);
      expect(tester.takeException(), isNull);
      // CDB avaliado em 1.100 + ação pelo valor aplicado (500).
      expect(find.text('R\$ 1.600,00'), findsWidgets);
      expect(find.text('+R\$ 100,00'), findsOneWidget);
      expect(find.textContaining('1 investimento(s) sem valor de mercado informado'), findsOneWidget);
    });

    testWidgets('patrimônio: composição e líquido ($name)', (tester) async {
      await _pump(tester, const PatrimonyPage(), size);
      expect(tester.takeException(), isNull);
      // 4.000 em conta + 1.600 investidos + 40.000 carro − 15.000 financiamento.
      expect(find.text('R\$ 30.600,00'), findsWidgets);
      await tester.scrollUntilVisible(find.text('Financiamento do carro'), 300);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('detalhe: preço médio e aporte pelo formulário', (tester) async {
    final store = await _pump(tester, const InvestmentDetailPage(investmentId: 'acao'), const Size(1000, 1600), dpr: 1);
    expect(find.text('20'), findsOneWidget, reason: 'quantidade');
    expect(find.text('R\$ 25,00'), findsOneWidget, reason: 'preço médio');
    expect(find.textContaining('Sem valor de mercado informado'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Aporte'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Valor'), '30000');
    await tester.enterText(find.widgetWithText(TextFormField, 'Quantidade (opcional)'), '10');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    final e = store.saved.single;
    expect(e.kind, EntryKind.investContribution);
    expect(e.amount, brl('300,00'));
    expect(e.quantity, Decimal.parse('10'));
    expect(e.investmentId, 'acao');
    expect(e.accountId, isNull);
  });

  testWidgets('novo bem já registra o valor inicial', (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = _FakeStore(_snapshot());
    await tester.pumpWidget(ProviderScope(
      overrides: [
        financeStoreProvider.overrideWith(() => store),
        todayProvider.overrideWithValue(date(2026, 12, 3)),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPatrimonyItemForm(context, nature: PatrimonyNature.asset),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Nome'), 'Moto');
    await tester.enterText(find.widgetWithText(TextFormField, 'Valor do bem'), '1250000');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    final (item, value) = store.items.single;
    expect(item.name, 'Moto');
    expect(item.nature, PatrimonyNature.asset);
    expect(value!.value, brl('12.500,00'));
    expect(value.valuedOn, date(2026, 12, 3));
    expect(value.itemId, item.id);
  });
}
