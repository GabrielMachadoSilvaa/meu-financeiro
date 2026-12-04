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
import 'package:meu_financeiro/domain/services/installments.dart';
import 'package:meu_financeiro/features/bills/bills_page.dart';
import 'package:meu_financeiro/features/bills/reminders.dart';
import 'package:meu_financeiro/features/cards/card_detail_page.dart';
import 'package:meu_financeiro/features/cards/card_form.dart';
import 'package:meu_financeiro/features/cards/cards_page.dart';

import '../domain/helpers.dart';

class _FakeStore extends FinanceStore {
  _FakeStore(this.snapshot);
  final FinanceSnapshot snapshot;
  final saved = <LedgerEntry>[];
  final cards = <CreditCard>[];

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
  Future<void> saveCard(CreditCard c) async => cards.add(c);
}

final _cartao = card('C1', closing: 25, due: 5, limit: '2.000,00');

FinanceSnapshot _snapshot() => FinanceSnapshot(
      accounts: [account('A', initial: '3.000,00', on: date(2026, 11, 1))],
      cards: [_cartao],
      categories: const [Category(id: 'cat', kind: CategoryKind.expense, name: 'Compras')],
      entries: [
        ...buildCardPurchase(
          card: _cartao,
          description: 'TV',
          total: brl('900,00'),
          purchasedOn: date(2026, 11, 10),
          installments: 3,
          categoryId: 'cat',
          newId: newTestId,
        ),
        expense('120,00', date(2026, 12, 1), paid: false, category: 'cat'),
        income('500,00', date(2026, 12, 5), paid: false),
      ],
    );

Future<_FakeStore> _pump(WidgetTester tester, Widget page, Size size, {int dpr = 2}) async {
  tester.view.physicalSize = size * dpr.toDouble();
  tester.view.devicePixelRatio = dpr.toDouble();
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
    testWidgets('cartões: fatura a pagar e limite ($name)', (tester) async {
      await _pump(tester, const CardsPage(), size);
      expect(tester.takeException(), isNull);
      expect(find.text('Cartão C1'), findsOneWidget);
      expect(find.text('R\$ 300,00'), findsWidgets, reason: 'fatura fechada de dezembro');
      expect(find.textContaining('disponível R\$ 1.100,00'), findsOneWidget);
    });

    testWidgets('contas a pagar: atrasada e fatura do cartão ($name)', (tester) async {
      await _pump(tester, const BillsPage(), size);
      expect(tester.takeException(), isNull);
      expect(find.text('Atrasadas (1)'), findsOneWidget);
      expect(find.text('Fatura Cartão C1'), findsOneWidget);
      await tester.tap(find.widgetWithText(Tab, 'A receber'));
      await tester.pumpAndSettle();
      expect(find.text('R\$ 500,00'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('pagar fatura gera um pagamento válido com o valor em aberto', (tester) async {
    final store = await _pump(tester, const CardDetailPage(cardId: 'C1'), const Size(1000, 1600), dpr: 1);
    expect(find.text('Fatura fechada'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Pagar fatura'));
    await tester.pumpAndSettle();
    expect(find.text('300,00'), findsOneWidget, reason: 'sugere o valor que falta pagar');
    await tester.tap(find.widgetWithText(InputDecorator, 'Conta que pagou'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Conta A').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Registrar pagamento'));
    await tester.pumpAndSettle();

    final p = store.saved.single;
    expect(p.kind, EntryKind.cardPayment);
    expect(p.amount, brl('300,00'));
    expect(p.invoiceDueOn, date(2026, 12, 5));
    expect(p.accountId, 'A');
    expect(p.paidOn, date(2026, 12, 3));
  });

  testWidgets('cadastro de cartão valida e salva fechamento e vencimento', (tester) async {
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
            builder: (context) =>
                TextButton(onPressed: () => showCardForm(context), child: const Text('abrir')),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(find.text('Informe o nome.'), findsOneWidget);
    expect(find.text('Informe o dia.'), findsNWidgets(2));

    await tester.enterText(find.widgetWithText(TextFormField, 'Nome do cartão'), 'Roxinho');
    await tester.enterText(find.widgetWithText(TextFormField, 'Limite total'), '500000');
    for (final (label, day) in [('Dia de fechamento', 'Dia 3'), ('Dia de vencimento', 'Dia 10')]) {
      await tester.tap(find.widgetWithText(InputDecorator, label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(day).last);
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('Melhor dia de compra: dia 3'), findsOneWidget);
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    final c = store.cards.single;
    expect((c.name, c.limit.cents, c.closingDay, c.dueDay), ('Roxinho', 500000, 3, 10));
  });

  test('mensagem do lembrete diário resume o que pede atenção', () {
    final msg = reminderMessage(_snapshot(), date(2026, 12, 3))!;
    expect(msg.$1, 'Meu Financeiro: 3 contas pedem atenção');
    expect(msg.$2, contains('Atrasadas: 1 (R\$ 120,00)'));
    expect(msg.$2, contains('A pagar em até 3 dias: 1 (R\$ 300,00)'));
    expect(msg.$2, contains('A receber: 1 (R\$ 500,00)'));
  });
}
