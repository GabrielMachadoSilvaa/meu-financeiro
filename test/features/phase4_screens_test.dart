import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_financeiro/core/dates/dates.dart';
import 'package:meu_financeiro/core/theme/app_theme.dart';
import 'package:meu_financeiro/core/widgets/form_fields.dart';
import 'package:meu_financeiro/data/finance_store.dart';
import 'package:meu_financeiro/domain/models/entities.dart';
import 'package:meu_financeiro/domain/models/enums.dart';
import 'package:meu_financeiro/domain/models/ledger_entry.dart';
import 'package:meu_financeiro/domain/models/snapshot.dart';
import 'package:meu_financeiro/features/accounts/accounts_page.dart';
import 'package:meu_financeiro/features/entries/entries_page.dart';
import 'package:meu_financeiro/features/entries/entry_form.dart';

import '../domain/helpers.dart';

/// Store falsa: guarda o que seria gravado no banco.
class _FakeStore extends FinanceStore {
  _FakeStore(this.snapshot);
  final FinanceSnapshot snapshot;
  final saved = <LedgerEntry>[];

  @override
  Future<FinanceSnapshot> build() async => snapshot;

  @override
  Future<void> addEntries(List<LedgerEntry> entries) async {
    for (final e in entries) {
      expect(e.validate(), isEmpty, reason: 'o formulário só grava lançamentos válidos');
    }
    saved.addAll(entries);
  }
}

FinanceSnapshot _snapshot() => FinanceSnapshot(
      accounts: [account('A', initial: '1.000,00', on: date(2026, 11, 1))],
      cards: [card('C1', closing: 25, due: 5)],
      categories: const [
        Category(id: 'ali', kind: CategoryKind.expense, name: 'Alimentação', icon: 'restaurant'),
        Category(id: 'sal', kind: CategoryKind.income, name: 'Salário', icon: 'work'),
      ],
      entries: [
        expense('230,00', date(2026, 12, 2), category: 'ali'),
        expense('89,90', date(2026, 12, 20), paid: false, category: 'ali'),
        income('5.000,00', date(2026, 12, 1), category: 'sal'),
      ],
    );

Future<_FakeStore> _pumpForm(WidgetTester tester, CategoryKind kind) async {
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
            onPressed: () => showAdaptiveForm<void>(context, builder: (_) => EntryForm(kind: kind)),
            child: const Text('abrir'),
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
  return store;
}

Future<void> _choose(WidgetTester tester, String fieldLabel, String option) async {
  await tester.tap(find.widgetWithText(InputDecorator, fieldLabel).first);
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

void main() {
  group('Digitação de valores', () {
    TextEditingValue fmt(String text, {bool negative = false}) => CentsInputFormatter(allowNegative: negative)
        .formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: text));

    test('dígitos entram como centavos, com milhar', () {
      expect(fmt('1').text, '0,01');
      expect(fmt('12').text, '0,12');
      expect(fmt('123456').text, '1.234,56');
      expect(fmt('abc').text, '');
      expect(fmt('-1050', negative: true).text, '-10,50');
      expect(fmt('-1050').text, '10,50');
    });
  });

  group('Formulário de despesa', () {
    testWidgets('não salva sem os campos obrigatórios', (tester) async {
      final store = await _pumpForm(tester, CategoryKind.expense);
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();
      expect(find.text('Informe a descrição.'), findsOneWidget);
      expect(find.text('Informe o valor.'), findsOneWidget);
      expect(find.text('Escolha a categoria.'), findsOneWidget);
      expect(store.saved, isEmpty);
    });

    testWidgets('despesa paga em conta vira um lançamento correto', (tester) async {
      final store = await _pumpForm(tester, CategoryKind.expense);
      await tester.enterText(find.widgetWithText(TextFormField, 'Descrição'), 'Mercado');
      await tester.enterText(find.widgetWithText(TextFormField, 'Valor'), '15990');
      await _choose(tester, 'Categoria', 'Alimentação');
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();

      if (store.saved.isEmpty) {
        final texts = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).whereType<String>();
        fail('Nada foi salvo. Textos na tela: ${texts.join(' | ')}');
      }
      final e = store.saved.single;
      expect(e.kind, EntryKind.expense);
      expect(e.amount.cents, 15990);
      expect(e.isPaid, isTrue);
      expect(e.paidOn, date(2026, 12, 3));
      expect(e.accountId, 'A');
      expect(e.paymentMethod, PaymentMethod.pix);
      expect(e.categoryId, 'ali');
    });

    testWidgets('compra em 3x no cartão gera uma parcela por fatura', (tester) async {
      final store = await _pumpForm(tester, CategoryKind.expense);
      await tester.enterText(find.widgetWithText(TextFormField, 'Descrição'), 'Fone');
      await tester.enterText(find.widgetWithText(TextFormField, 'Valor'), '30000');
      await _choose(tester, 'Categoria', 'Alimentação');
      await _choose(tester, 'Forma de pagamento', 'Cartão de crédito');
      expect(find.textContaining('Entra na fatura que vence em 05/01/2027'), findsOneWidget);
      await _choose(tester, 'Parcelas', '3x');
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();

      expect(store.saved.map((e) => e.invoiceDueOn), [date(2027, 1, 5), date(2027, 2, 5), date(2027, 3, 5)]);
      expect(store.saved.map((e) => e.amount.cents), [10000, 10000, 10000]);
      expect(store.saved.every((e) => e.cardId == 'C1' && e.accountId == null), isTrue);
    });

    testWidgets('conta a pagar exige vencimento e fica pendente', (tester) async {
      final store = await _pumpForm(tester, CategoryKind.expense);
      await tester.enterText(find.widgetWithText(TextFormField, 'Descrição'), 'Luz');
      await tester.enterText(find.widgetWithText(TextFormField, 'Valor'), '18050');
      await _choose(tester, 'Categoria', 'Alimentação');
      await tester.tap(find.text('A pagar'));
      await tester.pumpAndSettle();
      expect(find.text('Vencimento'), findsOneWidget);
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();
      final e = store.saved.single;
      expect(e.isPending, isTrue);
      expect(e.dueOn, date(2026, 12, 3));
    });
  });

  group('Telas de lista', () {
    Future<void> pumpPage(WidgetTester tester, Widget page, Size size) async {
      tester.view.physicalSize = size * 2;
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          financeStoreProvider.overrideWith(() => _FakeStore(_snapshot())),
          todayProvider.overrideWithValue(date(2026, 12, 3)),
        ],
        child: MaterialApp(theme: AppTheme.light(), home: page),
      ));
      await tester.pumpAndSettle();
    }

    for (final (name, size) in [('celular', const Size(375, 812)), ('computador', const Size(1280, 900))]) {
      testWidgets('despesas: lista, totais e busca ($name)', (tester) async {
        await pumpPage(tester, const EntriesPage(kind: CategoryKind.expense), size);
        expect(tester.takeException(), isNull);
        expect(find.text('R\$ 319,90'), findsOneWidget, reason: 'total do mês');
        expect(find.text('a pagar'), findsOneWidget);
        await tester.enterText(find.widgetWithText(TextField, 'Buscar descrição'), 'zzz');
        await tester.pumpAndSettle();
        expect(find.textContaining('Nenhuma despesa encontrada'), findsOneWidget);
      });

      testWidgets('contas: saldo atual ($name)', (tester) async {
        await pumpPage(tester, const AccountsPage(), size);
        expect(tester.takeException(), isNull);
        // 1.000 + 5.000 − 230 (a despesa pendente não conta).
        expect(find.text('R\$ 5.770,00'), findsWidgets);
      });
    }
  });
}
