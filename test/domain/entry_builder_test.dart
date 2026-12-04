import 'package:flutter_test/flutter_test.dart';
import 'package:meu_financeiro/core/dates/dates.dart';
import 'package:meu_financeiro/core/money/money.dart';
import 'package:meu_financeiro/domain/models/entities.dart';
import 'package:meu_financeiro/domain/models/enums.dart';
import 'package:meu_financeiro/domain/models/ledger_entry.dart';
import 'package:meu_financeiro/domain/models/snapshot.dart';
import 'package:meu_financeiro/domain/services/entry_builder.dart';
import 'package:meu_financeiro/domain/services/recurrence_sync.dart';

import 'helpers.dart';

EntryDraft draft({
  CategoryKind kind = CategoryKind.expense,
  String amount = '150,00',
  bool paid = true,
  DateTime? dueOn,
  String? accountId = 'A',
  CreditCard? card,
  PaymentMethod? method = PaymentMethod.pix,
  IncomeType? incomeType,
  int installments = 1,
}) =>
    EntryDraft(
      kind: kind,
      description: '  Conta de luz  ',
      amount: brl(amount),
      categoryId: 'cat',
      date: date(2026, 12, 3),
      paid: paid,
      dueOn: dueOn,
      accountId: accountId,
      card: card,
      paymentMethod: method,
      incomeType: incomeType,
      installments: installments,
      notes: '   ',
    );

void main() {
  group('Montagem de lançamentos a partir do formulário', () {
    test('receita recebida', () {
      final e = buildEntries(
        draft(kind: CategoryKind.income, incomeType: IncomeType.fixed, method: null),
        newId: newTestId,
      ).single;
      expect(e.kind, EntryKind.income);
      expect(e.isPaid, isTrue);
      expect(e.paidOn, date(2026, 12, 3));
      expect(e.incomeType, IncomeType.fixed);
      expect(e.paymentMethod, isNull);
      expect(e.description, 'Conta de luz');
      expect(e.notes, isNull);
      expect(e.validate(), isEmpty);
    });

    test('receita a receber, sem conta definida ainda', () {
      final e = buildEntries(
        draft(kind: CategoryKind.income, paid: false, dueOn: date(2026, 12, 20), accountId: null),
        newId: newTestId,
      ).single;
      expect(e.isPending, isTrue);
      expect(e.dueOn, date(2026, 12, 20));
      expect(e.paidOn, isNull);
      expect(e.validate(), isEmpty);
    });

    test('despesa paga em conta e despesa a pagar com vencimento', () {
      final paga = buildEntries(draft(), newId: newTestId).single;
      expect(paga.paymentMethod, PaymentMethod.pix);
      expect(paga.validate(), isEmpty);

      final aPagar = buildEntries(draft(paid: false, dueOn: date(2026, 12, 15)), newId: newTestId).single;
      expect(aPagar.competenceOn, date(2026, 12, 15));
      expect(aPagar.validate(), isEmpty);
    });

    test('carnê em conta: parcelas pendentes mês a mês', () {
      final parcelas = buildEntries(
        draft(amount: '1.000,00', paid: false, dueOn: date(2026, 12, 31), installments: 3, method: PaymentMethod.boleto),
        newId: newTestId,
      );
      expect(parcelas.map((e) => e.dueOn), [date(2026, 12, 31), date(2027, 1, 31), date(2027, 2, 28)]);
      expect(Money.sum(parcelas.map((e) => e.amount)), brl('1.000,00'));
      expect(parcelas.every((e) => e.isPending && e.validate().isEmpty), isTrue);
    });

    test('compra parcelada no cartão vai para as faturas, sem conta bancária', () {
      final c = card('C1', closing: 25, due: 5);
      final parcelas = buildEntries(draft(card: c, installments: 2, accountId: 'A'), newId: newTestId);
      expect(parcelas.map((e) => e.invoiceDueOn), [date(2027, 1, 5), date(2027, 2, 5)]);
      expect(parcelas.every((e) => e.accountId == null && e.validate().isEmpty), isTrue);
    });

    test('receita no cartão é recusada', () {
      expect(
        () => buildEntries(draft(kind: CategoryKind.income, card: card('C1')), newId: newTestId),
        throwsArgumentError,
      );
    });

    test('marcar como paga define data e conta', () {
      final pendente = buildEntries(draft(paid: false, dueOn: date(2026, 12, 15), accountId: null), newId: newTestId).single;
      final paga = settle(pendente, paidOn: date(2026, 12, 14), accountId: 'B');
      expect(paga.isPaid, isTrue);
      expect(paga.paidOn, date(2026, 12, 14));
      expect(paga.accountId, 'B');
      expect(paga.validate(), isEmpty);
    });
  });

  group('Regra de recorrência a partir do formulário', () {
    test('em conta começa no vencimento; no cartão, na data da compra', () {
      final conta = buildRecurrence(draft(paid: false, dueOn: date(2026, 12, 10)), id: 'r', frequency: Frequency.monthly);
      expect(conta.startOn, date(2026, 12, 10));
      expect(conta.accountId, 'A');
      expect(conta.cardId, isNull);

      final cartao = buildRecurrence(draft(card: card('C1')), id: 'r2', frequency: Frequency.monthly);
      expect(cartao.startOn, date(2026, 12, 3));
      expect(cartao.cardId, 'C1');
      expect(cartao.accountId, isNull);
      expect(cartao.paymentMethod, PaymentMethod.credit);
    });
  });

  group('Sincronização de recorrências', () {
    final aluguel = Recurrence(
      id: 'R1',
      kind: CategoryKind.expense,
      description: 'Aluguel',
      amount: brl('1.500,00'),
      categoryId: 'mor',
      frequency: Frequency.monthly,
      startOn: date(2026, 11, 10),
      accountId: 'A',
    );

    test('gera até o fim do mês seguinte e avança o controle', () {
      final plan = planRecurrenceSync(FinanceSnapshot(recurrences: [aluguel]), today: date(2026, 12, 3), newId: newTestId);
      expect(plan.inserts.map((e) => e.dueOn), [date(2026, 11, 10), date(2026, 12, 10), date(2027, 1, 10)]);
      expect(plan.recurrences.single.generatedThrough, 3);
      expect(plan.inserts.every((e) => e.validate().isEmpty), isTrue);
    });

    test('é idempotente e não recria ocorrência excluída', () {
      final first = planRecurrenceSync(FinanceSnapshot(recurrences: [aluguel]), today: date(2026, 12, 3), newId: newTestId);
      final updated = first.recurrences.single;
      final again = planRecurrenceSync(
        FinanceSnapshot(recurrences: [updated], entries: first.inserts),
        today: date(2026, 12, 3),
        newId: newTestId,
      );
      expect(again.isEmpty, isTrue);

      // Usuário excluiu a ocorrência de dezembro (seq 2): ela não volta.
      final semDezembro = first.inserts.where((e) => e.recurrenceSeq != 2).toList();
      final depois = planRecurrenceSync(
        FinanceSnapshot(recurrences: [updated], entries: semDezembro),
        today: date(2026, 12, 20),
        newId: newTestId,
      );
      expect(depois.inserts, isEmpty);
    });

    test('com o passar dos meses gera as próximas', () {
      final first = planRecurrenceSync(FinanceSnapshot(recurrences: [aluguel]), today: date(2026, 12, 3), newId: newTestId);
      final next = planRecurrenceSync(
        FinanceSnapshot(recurrences: first.recurrences, entries: first.inserts),
        today: date(2027, 1, 15),
        newId: newTestId,
      );
      expect(next.inserts.map((e) => e.recurrenceSeq), [4]);
      expect(next.inserts.single.dueOn, date(2027, 2, 10));
    });

    test('ignora recorrências inativas e de cartão removido', () {
      final inativa = aluguel.copyWith(isActive: false);
      final semCartao = Recurrence(
        id: 'R2',
        kind: CategoryKind.expense,
        description: 'Streaming',
        amount: brl('39,90'),
        categoryId: 'ass',
        frequency: Frequency.monthly,
        startOn: date(2026, 11, 1),
        cardId: 'inexistente',
      );
      final plan = planRecurrenceSync(
        FinanceSnapshot(recurrences: [inativa, semCartao]),
        today: date(2026, 12, 3),
        newId: newTestId,
      );
      expect(plan.isEmpty, isTrue);
    });

    test('débito automático vencido é marcado como pago', () {
      final auto = Recurrence(
        id: 'R3',
        kind: CategoryKind.expense,
        description: 'Internet',
        amount: brl('99,90'),
        categoryId: 'casa',
        frequency: Frequency.monthly,
        startOn: date(2026, 12, 1),
        accountId: 'A',
        autoSettle: true,
        generatedThrough: 1,
      );
      final pendente = LedgerEntry(
        id: 'x',
        kind: EntryKind.expense,
        status: EntryStatus.pending,
        description: 'Internet',
        amount: brl('99,90'),
        occurredOn: date(2026, 12, 1),
        dueOn: date(2026, 12, 1),
        accountId: 'A',
        categoryId: 'casa',
        recurrenceId: 'R3',
        recurrenceSeq: 1,
      );
      final plan = planRecurrenceSync(
        FinanceSnapshot(recurrences: [auto], entries: [pendente]),
        today: date(2026, 12, 3),
        newId: newTestId,
      );
      expect(plan.settlements.single.isPaid, isTrue);
      expect(plan.inserts.single.dueOn, date(2027, 1, 1));
      expect(plan.inserts.single.isPending, isTrue);
    });
  });
}
