import 'package:flutter_test/flutter_test.dart';
import 'package:meu_financeiro/core/dates/dates.dart';
import 'package:meu_financeiro/domain/models/entities.dart';
import 'package:meu_financeiro/domain/models/enums.dart';
import 'package:meu_financeiro/domain/models/snapshot.dart';
import 'package:meu_financeiro/domain/services/balances.dart';
import 'package:meu_financeiro/domain/services/bills.dart';
import 'package:meu_financeiro/domain/services/budget.dart';
import 'package:meu_financeiro/domain/services/card_billing.dart';
import 'package:meu_financeiro/domain/services/entry_builder.dart';
import 'package:meu_financeiro/domain/services/installments.dart';
import 'package:meu_financeiro/domain/services/totals.dart';

import 'helpers.dart';

void main() {
  final cartao = card('C1', closing: 25, due: 5, limit: '2.000,00');
  final contaA = account('A', initial: '3.000,00', on: date(2026, 11, 1));
  final compra = buildCardPurchase(
    card: cartao,
    description: 'TV',
    total: brl('900,00'),
    purchasedOn: date(2026, 11, 10),
    installments: 3,
    categoryId: 'cat',
    newId: newTestId,
  );

  group('Pagamento de fatura', () {
    test('é válido, sai da conta, libera limite e não é despesa', () {
      final pagamento = buildCardPayment(
        card: cartao,
        invoiceDueOn: date(2026, 12, 5),
        amount: brl('300,00'),
        accountId: 'A',
        paidOn: date(2026, 12, 4),
        newId: newTestId,
      );
      expect(pagamento.validate(), isEmpty);
      final all = [...compra, pagamento];
      expect(BalanceService.balanceOf(contaA, all), brl('2.700,00'));
      expect(CardService.usedLimit('C1', all), brl('600,00'));
      final dez = PeriodTotals.ofMonth(all, date(2026, 12, 1));
      expect(dez.expense, brl('300,00'), reason: 'só a 1ª parcela da compra, nunca o pagamento');
      final fatura = CardService.invoiceFor(cartao, date(2026, 12, 5), all);
      expect(fatura.statusOn(date(2026, 12, 6)), InvoiceStatus.paid);
    });
  });

  group('Contas a pagar e a receber', () {
    FinanceSnapshot snap() => FinanceSnapshot(
          accounts: [contaA],
          cards: [cartao],
          entries: [
            ...compra,
            expense('120,00', date(2026, 12, 1), paid: false), // atrasada
            expense('80,00', date(2026, 12, 3), paid: false), // vence hoje
            expense('99,90', date(2026, 12, 20), paid: false), // a vencer depois
            income('500,00', date(2026, 12, 5), paid: false), // a receber em 2 dias
          ],
        );

    test('a pagar inclui a fatura fechada, mas não a fatura ainda aberta', () {
      final list = payables(snap(), today: date(2026, 12, 3), reminderDays: 3);
      expect(list.map((c) => c.dueOn), [date(2026, 12, 1), date(2026, 12, 3), date(2026, 12, 5), date(2026, 12, 20)]);
      final fatura = list.firstWhere((c) => c.isInvoice);
      expect(fatura.amount, brl('300,00'));
      expect(fatura.state, BillState.dueSoon);
      expect(list.first.state, BillState.overdue);
      expect(list.last.state, BillState.upcoming);
    });

    test('a receber e contagem de lembretes', () {
      final rec = receivables(snap(), today: date(2026, 12, 3), reminderDays: 3);
      expect(rec.single.amount, brl('500,00'));
      expect(rec.single.state, BillState.dueSoon);
      // atrasada + hoje + fatura + a receber = 4 (a de 20/12 ainda não).
      expect(attentionCount(snap(), today: date(2026, 12, 3), reminderDays: 3), 4);
    });

    test('fatura paga sai da lista de contas a pagar', () {
      final s = snap();
      final pago = FinanceSnapshot(
        accounts: s.accounts,
        cards: s.cards,
        entries: [
          ...s.entries,
          buildCardPayment(
            card: cartao,
            invoiceDueOn: date(2026, 12, 5),
            amount: brl('300,00'),
            accountId: 'A',
            paidOn: date(2026, 12, 3),
            newId: newTestId,
          ),
        ],
      );
      expect(payables(pago, today: date(2026, 12, 3), reminderDays: 3).any((c) => c.isInvoice), isFalse);
    });
  });

  group('Orçamento', () {
    final s = FinanceSnapshot(
      accounts: [contaA],
      cards: [cartao],
      categories: const [
        Category(id: 'cat', kind: CategoryKind.expense, name: 'Compras'),
        Category(id: 'ali', kind: CategoryKind.expense, name: 'Alimentação'),
      ],
      settings: const AppSettings(budgetAlertPercent: 80),
      entries: [
        ...compra, // 300 na fatura de dezembro (categoria Compras)
        expense('850,00', date(2026, 12, 2), category: 'ali'),
      ],
      budgets: [
        Budget(id: 'b0', month: date(2026, 12, 1), limit: brl('1.000,00')),
        Budget(id: 'b1', month: date(2026, 12, 1), categoryId: 'ali', limit: brl('1.000,00')),
        Budget(id: 'b2', month: date(2026, 12, 1), categoryId: 'cat', limit: brl('500,00')),
      ],
    );

    test('planejado × realizado com compras do cartão no mês da fatura', () {
      final lines = budgetLines(s, date(2026, 12, 15));
      expect(lines.first.isTotal, isTrue);
      expect(lines.first.spent, brl('1.150,00'));
      expect(lines.first.level(80), BudgetLevel.exceeded);
      final ali = lines.firstWhere((l) => l.budget.categoryId == 'ali');
      expect((ali.spent, ali.remaining, ali.level(80)), (brl('850,00'), brl('150,00'), BudgetLevel.warning));
      final compras = lines.firstWhere((l) => l.budget.categoryId == 'cat');
      expect(compras.level(80), BudgetLevel.ok);
      expect(budgetAlerts(s, date(2026, 12, 1)).length, 2);
    });

    test('copiar orçamentos para o mês seguinte sem duplicar', () {
      final copy = budgetsToCopy(s, from: date(2026, 12, 1), to: date(2027, 1, 1), newId: newTestId);
      expect(copy.map((b) => b.categoryId).toSet(), {null, 'ali', 'cat'});
      expect(copy.every((b) => b.month == date(2027, 1, 1)), isTrue);
      expect(budgetsToCopy(s, from: date(2026, 12, 1), to: date(2026, 12, 1), newId: newTestId), isEmpty);
    });
  });

  group('Recorrências', () {
    final aluguel = Recurrence(
      id: 'R1',
      kind: CategoryKind.expense,
      description: 'Aluguel',
      amount: brl('1.500,00'),
      categoryId: 'mor',
      frequency: Frequency.monthly,
      startOn: date(2026, 10, 10),
      accountId: 'A',
      maxOccurrences: 5,
    );

    test('próxima ocorrência a partir de hoje e fim da série', () {
      expect(nextOccurrence(aluguel, date(2026, 12, 3)), date(2026, 12, 10));
      expect(nextOccurrence(aluguel, date(2027, 3, 1)), isNull, reason: 'só 5 ocorrências: out a fev');
      expect(nextOccurrence(aluguel.copyWith(isActive: false), date(2026, 12, 3)), isNull);
    });

    test('editar a regra muda só as ocorrências pendentes de hoje em diante', () {
      final entries = [
        expense('1.500,00', date(2026, 11, 10)), // paga
        expense('1.500,00', date(2026, 12, 10), paid: false),
        expense('1.500,00', date(2027, 1, 10), paid: false),
        expense('1.500,00', date(2026, 11, 30), paid: false), // pendente, mas no passado
      ].indexed.map((x) => x.$2.withRecurrence('R1', x.$1 + 1)).toList();
      final editado = aluguel.copyWith(amount: brl('1.650,00'), description: 'Aluguel reajustado');
      final mudar = pendingOccurrencesToUpdate(editado, entries, date(2026, 12, 3));
      expect(mudar.map((e) => e.dueOn), [date(2026, 12, 10), date(2027, 1, 10)]);
      expect(mudar.every((e) => e.amount == brl('1.650,00') && e.description == 'Aluguel reajustado'), isTrue);
      expect(mudar.every((e) => e.validate().isEmpty), isTrue);
    });
  });
}
