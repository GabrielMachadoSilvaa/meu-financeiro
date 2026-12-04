import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_financeiro/app/auth_controller.dart';
import 'package:meu_financeiro/core/dates/dates.dart';
import 'package:meu_financeiro/core/theme/app_theme.dart';
import 'package:meu_financeiro/core/widgets/form_fields.dart';
import 'package:meu_financeiro/data/finance_repository.dart';
import 'package:meu_financeiro/data/finance_store.dart';
import 'package:meu_financeiro/domain/models/entities.dart';
import 'package:meu_financeiro/domain/models/enums.dart';
import 'package:meu_financeiro/domain/models/ledger_entry.dart';
import 'package:meu_financeiro/domain/models/snapshot.dart';
import 'package:meu_financeiro/features/entries/entry_form.dart';
import 'package:meu_financeiro/features/planning/planning_forms.dart';

import '../domain/helpers.dart';

// ── Telas ─────────────────────────────────────────────────────────────────────

class _FakeStore extends FinanceStore {
  _FakeStore(this.snapshot);
  final FinanceSnapshot snapshot;
  final goals = <(Goal, GoalContribution?)>[];
  final updated = <LedgerEntry>[];

  @override
  Future<FinanceSnapshot> build() async => snapshot;

  @override
  Future<void> saveGoal(Goal g, {GoalContribution? firstContribution}) async => goals.add((g, firstContribution));

  @override
  Future<void> updateEntry(LedgerEntry entry) async {
    expect(entry.validate(), isEmpty);
    updated.add(entry);
  }
}

final _snapshot = FinanceSnapshot(
  accounts: [account('A', initial: '1.000,00', on: date(2026, 11, 1))],
  categories: const [
    Category(id: 'sal', kind: CategoryKind.income, name: 'Salário'),
    Category(id: 'ali', kind: CategoryKind.expense, name: 'Alimentação'),
  ],
);

Future<_FakeStore> _open(WidgetTester tester, Widget Function() form) async {
  tester.view.physicalSize = const Size(1000, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = _FakeStore(_snapshot);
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
            onPressed: () => showAdaptiveForm<void>(context, builder: (_) => form()),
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

/// Texto mostrado no campo de data com o rótulo [label].
String _dateShown(WidgetTester tester, String label) {
  final decorator = find.widgetWithText(InputDecorator, label);
  return tester
      .widgetList<Text>(find.descendant(of: decorator, matching: find.byType(Text)))
      .map((t) => t.data)
      .whereType<String>()
      .firstWhere((s) => RegExp(r'^\d\d/\d\d/\d{4}$').hasMatch(s), orElse: () => '');
}

// ── Store ─────────────────────────────────────────────────────────────────────

class _FakeRepo implements FinanceRepository {
  bool failLoad = false;
  bool failInsert = false;
  final calls = <String>[];

  @override
  Future<FinanceSnapshot> loadAll() async {
    if (failLoad) throw Exception('sem conexão');
    return FinanceSnapshot.empty;
  }

  @override
  Future<void> upsertCategory(Category c) async => calls.add('upsertCategory');

  @override
  Future<void> upsertRecurrence(Recurrence r) async => calls.add('upsertRecurrence:${r.generatedThrough}');

  @override
  Future<void> updateRecurrenceRule(Recurrence r) async => calls.add('updateRecurrenceRule');

  @override
  Future<void> deleteRecurrence(String id) async => calls.add('deleteRecurrence:$id');

  @override
  Future<void> insertEntries(List<LedgerEntry> entries) async {
    calls.add('insertEntries');
    if (failInsert) throw Exception('recusado');
  }

  @override
  Future<void> updateEntry(LedgerEntry e) async => calls.add('updateEntry');

  @override
  Future<void> deleteEntries(List<String> ids) async => calls.add('deleteEntries');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _LoggedIn extends AuthUserId {
  @override
  String? build() => 'dono';
}

Future<(ProviderContainer, _FakeRepo)> _store() async {
  final repo = _FakeRepo();
  final container = ProviderContainer(retry: (_, _) => null, overrides: [
    financeRepositoryProvider.overrideWithValue(repo),
    authUserIdProvider.overrideWith(_LoggedIn.new),
  ]);
  addTearDown(container.dispose);
  // Como uma tela aberta: alguém escuta os dados (senão a recarga fica pausada).
  container.listen(financeStoreProvider, (_, _) {});
  await container.read(financeStoreProvider.future);
  return (container, repo);
}

final _rule = Recurrence(
  id: 'rec-1',
  kind: CategoryKind.expense,
  description: 'Aluguel',
  amount: brl('1.200,00'),
  categoryId: 'ali',
  frequency: Frequency.monthly,
  startOn: date(2026, 12, 10),
  accountId: 'A',
  generatedThrough: 6,
);

void main() {
  testWidgets('meta nova salva sem preencher o campo opcional "Já guardado"', (tester) async {
    final store = await _open(tester, () => const GoalForm());
    await tester.enterText(find.widgetWithText(TextFormField, 'Nome'), 'Viagem');
    await tester.enterText(find.widgetWithText(TextFormField, 'Valor da meta'), '500000');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(find.text('Informe o valor.'), findsNothing);
    final (goal, first) = store.goals.single;
    expect((goal.name, goal.target, first), ('Viagem', brl('5.000,00'), null));
  });

  testWidgets('receita: ao alternar "A receber" → "Recebida", o campo mostra a data que será gravada', (tester) async {
    final pendente = LedgerEntry(
      id: 'r1',
      kind: EntryKind.income,
      status: EntryStatus.pending,
      description: 'Freela',
      amount: brl('800,00'),
      occurredOn: date(2026, 12, 1),
      dueOn: date(2027, 1, 10),
      accountId: 'A',
      categoryId: 'sal',
    );
    final store = await _open(tester, () => EntryForm(kind: CategoryKind.income, entry: pendente));
    expect(_dateShown(tester, 'Data prevista'), '10/01/2027');
    await tester.tap(find.text('Recebida'));
    await tester.pumpAndSettle();
    final shown = _dateShown(tester, 'Data de recebimento');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    final saved = store.updated.single;
    expect(saved.isPaid, isTrue);
    expect(formatDateBr(saved.paidOn!), shown, reason: 'a data na tela é a data gravada');
  });

  testWidgets('editar conta já paga mantém a data do fato e o vencimento', (tester) async {
    final paga = LedgerEntry(
      id: 'd1',
      kind: EntryKind.expense,
      status: EntryStatus.paid,
      description: 'Luz',
      amount: brl('150,00'),
      occurredOn: date(2026, 12, 1),
      dueOn: date(2026, 12, 10),
      paidOn: date(2026, 12, 12),
      accountId: 'A',
      categoryId: 'ali',
      paymentMethod: PaymentMethod.pix,
    );
    final store = await _open(tester, () => EntryForm(kind: CategoryKind.expense, entry: paga));
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    final e = store.updated.single;
    expect((e.occurredOn, e.dueOn, e.paidOn), (date(2026, 12, 1), date(2026, 12, 10), date(2026, 12, 12)));
  });

  group('FinanceStore', () {
    test('gravação feita + recarga com falha: não devolve erro (evita gravar duas vezes)', () async {
      final (container, repo) = await _store();
      repo.failLoad = true;
      await container
          .read(financeStoreProvider.notifier)
          .saveCategory(const Category(id: 'c', kind: CategoryKind.expense, name: 'Pets'));
      expect(repo.calls, ['upsertCategory']);
      expect(container.read(financeStoreProvider).hasError, isTrue, reason: 'a tela mostra a falha de carga');
    });

    test('recorrência com 1ª ocorrência: se a ocorrência falhar, a regra é desfeita', () async {
      final (container, repo) = await _store();
      repo.failInsert = true;
      final first = expense('1.200,00', date(2026, 12, 10), category: 'ali');
      await expectLater(
        container.read(financeStoreProvider.notifier).addRecurrenceWithFirst(_rule, first),
        throwsException,
      );
      expect(repo.calls, ['upsertRecurrence:1', 'insertEntries', 'deleteRecurrence:rec-1']);
    });

    test('editar e encerrar recorrência não regravam generated_through', () async {
      final (container, repo) = await _store();
      final store = container.read(financeStoreProvider.notifier);
      await store.updateRecurrence(_rule, const []);
      await store.endRecurrence(_rule, deleteEntryIds: const ['x']);
      expect(repo.calls, ['updateRecurrenceRule', 'updateRecurrenceRule', 'deleteEntries']);
    });
  });
}
