import 'package:flutter_test/flutter_test.dart';
import 'package:meu_financeiro/core/dates/dates.dart';
import 'package:meu_financeiro/core/money/money.dart';
import 'package:meu_financeiro/domain/models/enums.dart';
import 'package:meu_financeiro/domain/services/balances.dart';
import 'package:meu_financeiro/domain/services/card_billing.dart';
import 'package:meu_financeiro/domain/services/installments.dart';
import 'package:meu_financeiro/domain/services/totals.dart';

import 'helpers.dart';

void main() {
  group('CardBilling — ciclo de fatura', () {
    const venceMesSeguinte = CardBilling(closingDay: 25, dueDay: 5);
    const venceMesmoMes = CardBilling(closingDay: 3, dueDay: 10);

    test('compra antes do fechamento entra na fatura do mês', () {
      expect(venceMesSeguinte.invoiceDueForPurchase(date(2026, 12, 3)), date(2027, 1, 5));
      expect(venceMesSeguinte.invoiceDueForPurchase(date(2026, 12, 24)), date(2027, 1, 5));
    });

    test('compra no dia do fechamento já vai para a fatura seguinte', () {
      expect(venceMesSeguinte.invoiceDueForPurchase(date(2026, 12, 25)), date(2027, 2, 5));
      expect(venceMesmoMes.invoiceDueForPurchase(date(2026, 12, 3)), date(2027, 1, 10));
    });

    test('vencimento depois do fechamento cai no mesmo mês', () {
      expect(venceMesmoMes.invoiceDueForPurchase(date(2026, 12, 2)), date(2026, 12, 10));
    });

    test('melhor dia de compra é o dia do fechamento', () {
      expect(venceMesSeguinte.bestPurchaseDay, 25);
    });

    test('fechamento no dia 31 é ajustado ao fim de meses curtos', () {
      const b = CardBilling(closingDay: 31, dueDay: 8);
      expect(b.closingDateIn(2026, 2), date(2026, 2, 28));
      expect(b.closingDateIn(2028, 2), date(2028, 2, 29));
      expect(b.invoiceDueForPurchase(date(2026, 2, 27)), date(2026, 3, 8));
      expect(b.invoiceDueForPurchase(date(2026, 2, 28)), date(2026, 4, 8));
    });

    test('fechamento e vencimento são inversos entre si por 3 anos', () {
      for (final b in const [
        CardBilling(closingDay: 25, dueDay: 5),
        CardBilling(closingDay: 3, dueDay: 10),
        CardBilling(closingDay: 31, dueDay: 30),
        CardBilling(closingDay: 28, dueDay: 30),
      ]) {
        for (var m = 0; m < 36; m++) {
          final closing = b.closingDateIn(2026, 1 + m);
          final due = b.dueDateForClosing(closing);
          expect(b.closingForInvoiceDue(due), closing, reason: 'fechamento $closing');
          expect(due.isBefore(closing), isFalse);
        }
      }
    });

    test('fatura de virada de ano', () {
      expect(venceMesSeguinte.invoiceDueForPurchase(date(2026, 12, 30)), date(2027, 2, 5));
      expect(venceMesSeguinte.invoiceDueForPurchase(date(2026, 11, 30)), date(2027, 1, 5));
    });
  });

  group('Compras parceladas', () {
    final c = card('C1', closing: 25, due: 5);

    test('R\$ 100,00 em 3x: centavos na 1ª parcela e uma parcela por fatura', () {
      final entries = buildCardPurchase(
        card: c,
        description: 'Fone',
        total: brl('100,00'),
        purchasedOn: date(2026, 12, 3),
        installments: 3,
        categoryId: 'cat-compras',
        newId: newTestId,
      );
      expect(entries.map((e) => e.amount.cents), [3334, 3333, 3333]);
      expect(Money.sum(entries.map((e) => e.amount)), brl('100,00'));
      expect(entries.map((e) => e.invoiceDueOn), [date(2027, 1, 5), date(2027, 2, 5), date(2027, 3, 5)]);
      expect(entries.map((e) => e.installmentNumber), [1, 2, 3]);
      expect(entries.map((e) => e.installmentGroupId).toSet().length, 1);
      for (final e in entries) {
        expect(e.validate(), isEmpty);
        expect(e.accountId, isNull, reason: 'compra no cartão não sai de conta');
      }
    });

    test('compra à vista não tem grupo de parcelas', () {
      final entries = buildCardPurchase(
        card: c,
        description: 'Mercado',
        total: brl('250,90'),
        purchasedOn: date(2026, 12, 3),
        installments: 1,
        categoryId: 'cat-ali',
        newId: newTestId,
      );
      expect(entries, hasLength(1));
      expect(entries.single.installmentGroupId, isNull);
      expect(entries.single.validate(), isEmpty);
    });

    test('rejeita quantidade de parcelas inválida', () {
      expect(
        () => buildCardPurchase(
          card: c,
          description: 'x',
          total: brl('10,00'),
          purchasedOn: date(2026, 12, 3),
          installments: 0,
          categoryId: 'cat',
          newId: newTestId,
        ),
        throwsArgumentError,
      );
    });

    test('parcelas em conta vencem mês a mês mantendo o dia', () {
      final entries = buildAccountInstallments(
        kind: EntryKind.expense,
        description: 'Carnê',
        total: brl('1.000,00'),
        occurredOn: date(2026, 1, 10),
        firstDueOn: date(2026, 1, 31),
        installments: 3,
        categoryId: 'cat',
        newId: newTestId,
      );
      expect(entries.map((e) => e.dueOn), [date(2026, 1, 31), date(2026, 2, 28), date(2026, 3, 31)]);
      expect(entries.every((e) => e.isPending), isTrue);
    });
  });

  group('Contabilidade do cartão', () {
    final c = card('C1', closing: 25, due: 5, limit: '1.000,00');
    final contaA = account('A', initial: '2.000,00', on: date(2026, 12, 1));
    final compra = buildCardPurchase(
      card: c,
      description: 'Notebook',
      total: brl('600,00'),
      purchasedOn: date(2026, 12, 3),
      installments: 3,
      categoryId: 'cat-compras',
      newId: newTestId,
    );

    test('compra consome o limite inteiro, inclusive parcelas futuras', () {
      expect(CardService.usedLimit('C1', compra), brl('600,00'));
      expect(CardService.availableLimit(c, compra), brl('400,00'));
    });

    test('pagamento da fatura libera limite e reduz o saldo bancário', () {
      final pagamento = cardPayment('200,00', date(2027, 1, 5), cardId: 'C1', invoiceDue: date(2027, 1, 5));
      final all = [...compra, pagamento];
      expect(CardService.usedLimit('C1', all), brl('400,00'));
      expect(BalanceService.balanceOf(contaA, all), brl('1.800,00'));
    });

    test('compra não mexe na conta; só o pagamento mexe', () {
      expect(BalanceService.balanceOf(contaA, compra), brl('2.000,00'));
    });

    test('a despesa é contada uma única vez (compra), nunca no pagamento', () {
      final pagamento = cardPayment('200,00', date(2027, 1, 5), cardId: 'C1', invoiceDue: date(2027, 1, 5));
      final all = [...compra, pagamento];
      final jan = PeriodTotals.ofMonth(all, date(2027, 1, 1));
      expect(jan.expense, brl('200,00'), reason: '1ª parcela na fatura de janeiro');
      final total = PeriodTotals.of(all, from: date(2026, 1, 1), to: date(2027, 12, 31));
      expect(total.expense, brl('600,00'));
    });

    test('situação da fatura ao longo do tempo', () {
      final pagamento = cardPayment('200,00', date(2027, 1, 4), cardId: 'C1', invoiceDue: date(2027, 1, 5));
      final jan = CardService.invoiceFor(c, date(2027, 1, 5), compra);
      expect(jan.total, brl('200,00'));
      expect(jan.closingOn, date(2026, 12, 25));
      expect(jan.statusOn(date(2026, 12, 10)), InvoiceStatus.open);
      expect(jan.statusOn(date(2026, 12, 25)), InvoiceStatus.closed);
      expect(jan.statusOn(date(2027, 1, 6)), InvoiceStatus.overdue);
      final paga = CardService.invoiceFor(c, date(2027, 1, 5), [...compra, pagamento]);
      expect(paga.statusOn(date(2027, 1, 6)), InvoiceStatus.paid);
      final fev = CardService.invoiceFor(c, date(2027, 2, 5), compra);
      expect(fev.statusOn(date(2026, 12, 10)), InvoiceStatus.future);
    });

    test('pagamento parcial deixa saldo em aberto', () {
      final parcial = cardPayment('50,00', date(2027, 1, 5), cardId: 'C1', invoiceDue: date(2027, 1, 5));
      final jan = CardService.invoiceFor(c, date(2027, 1, 5), [...compra, parcial]);
      expect(jan.remaining, brl('150,00'));
      expect(jan.statusOn(date(2027, 1, 10)), InvoiceStatus.overdue);
    });

    test('lista de faturas, fatura aberta e parcelas futuras', () {
      expect(CardService.invoices(c, compra).map((i) => i.dueOn),
          [date(2027, 1, 5), date(2027, 2, 5), date(2027, 3, 5)]);
      expect(CardService.openInvoice(c, compra, date(2026, 12, 10)).total, brl('200,00'));
      expect(CardService.futureInstallments(c, compra, date(2026, 12, 10)), hasLength(2));
      expect(CardService.currentBill(c, compra, date(2026, 12, 26)), brl('200,00'));
    });

    test('compras de outro cartão não se misturam', () {
      final outro = buildCardPurchase(
        card: card('C2'),
        description: 'Outro',
        total: brl('99,99'),
        purchasedOn: date(2026, 12, 3),
        installments: 1,
        categoryId: 'cat',
        newId: newTestId,
      );
      expect(CardService.usedLimit('C1', [...compra, ...outro]), brl('600,00'));
    });
  });
}
