import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meu_financeiro/core/dates/dates.dart';
import 'package:meu_financeiro/domain/models/enums.dart';
import 'package:meu_financeiro/domain/models/ledger_entry.dart';
import 'package:meu_financeiro/domain/services/balances.dart';
import 'package:meu_financeiro/domain/services/totals.dart';

import 'helpers.dart';

void main() {
  final a = account('A', initial: '1.000,00', on: date(2026, 12, 1));
  final b = account('B', initial: '0', on: date(2026, 12, 1));

  group('Saldos de contas', () {
    test('receitas e despesas efetivadas alteram o saldo; pendentes não', () {
      final entries = [
        income('500,00', date(2026, 12, 5)),
        expense('200,00', date(2026, 12, 6)),
        expense('999,00', date(2026, 12, 20), paid: false),
      ];
      expect(BalanceService.balanceOf(a, entries), brl('1.300,00'));
    });

    test('transferência move saldo sem virar receita nem despesa', () {
      final entries = [transfer('300,00', date(2026, 12, 7), 'A', 'B')];
      final bal = BalanceService.balances([a, b], entries);
      expect(bal['A'], brl('700,00'));
      expect(bal['B'], brl('300,00'));
      final totals = PeriodTotals.ofMonth(entries, date(2026, 12, 1));
      expect(totals.income.isZero, isTrue);
      expect(totals.expense.isZero, isTrue);
    });

    test('saldo em uma data considera só o que foi pago até ela', () {
      final entries = [
        income('500,00', date(2026, 12, 5)),
        expense('200,00', date(2026, 12, 10)),
      ];
      expect(BalanceService.balanceOf(a, entries, asOf: date(2026, 12, 7)), brl('1.500,00'));
      expect(BalanceService.balanceOf(a, entries, asOf: date(2026, 11, 30)), brl('0'));
    });

    test('movimentos anteriores à data do saldo inicial já estão nele', () {
      final entries = [
        expense('300,00', date(2026, 11, 28)), // antes de 01/12: já embutido no saldo inicial
        expense('50,00', date(2026, 12, 1)), // no próprio dia: conta
      ];
      expect(BalanceService.balanceOf(a, entries), brl('950,00'));
    });

    test('aporte sai da conta, resgate e rendimento voltam', () {
      final entries = [
        invest(EntryKind.investContribution, '400,00', date(2026, 12, 2)),
        invest(EntryKind.investRedemption, '150,00', date(2026, 12, 20)),
        invest(EntryKind.investYield, '12,34', date(2026, 12, 21)),
        invest(EntryKind.investYield, '5,00', date(2026, 12, 21), account: null),
      ];
      expect(BalanceService.balanceOf(a, entries), brl('762,34'));
    });

    test('saldo total ignora contas arquivadas ou fora do total', () {
      final c = account('C', initial: '50,00', inTotals: false);
      final d = account('D', initial: '70,00', archived: true);
      final bal = BalanceService.balances([a, b, c, d], const []);
      expect(BalanceService.totalAvailable([a, b, c, d], bal), brl('1.000,00'));
    });

    test('resumo de movimentações separa transferências', () {
      final entries = [
        income('500,00', date(2026, 12, 5)),
        expense('200,00', date(2026, 12, 6)),
        transfer('100,00', date(2026, 12, 7), 'A', 'B'),
        transfer('30,00', date(2026, 12, 8), 'B', 'A'),
      ];
      final act = AccountActivity.of('A', entries, from: date(2026, 12, 1), to: date(2026, 12, 31));
      expect(act.inflows, brl('500,00'));
      expect(act.outflows, brl('200,00'));
      expect(act.transfersOut, brl('100,00'));
      expect(act.transfersIn, brl('30,00'));
      expect(act.net, brl('230,00'));
    });
  });

  group('Totais do período', () {
    test('receitas incluem rendimentos; separa o que está pendente', () {
      final entries = [
        income('5.000,00', date(2026, 12, 5)),
        income('800,00', date(2026, 12, 20), paid: false),
        invest(EntryKind.investYield, '10,00', date(2026, 12, 21)),
        expense('1.200,00', date(2026, 12, 10)),
        expense('300,00', date(2026, 12, 28), paid: false),
        invest(EntryKind.investContribution, '1.000,00', date(2026, 12, 11)),
        expense('70,00', date(2026, 11, 30)),
      ];
      final t = PeriodTotals.ofMonth(entries, date(2026, 12, 1));
      expect(t.income, brl('5.810,00'));
      expect(t.incomePending, brl('800,00'));
      expect(t.expense, brl('1.500,00'));
      expect(t.expensePending, brl('300,00'));
      expect(t.result, brl('4.310,00'));
    });

    test('série mensal atravessa a virada do ano', () {
      final entries = [
        income('100,00', date(2026, 11, 5)),
        expense('40,00', date(2027, 1, 5)),
      ];
      final s = monthlySeries(entries, fromMonth: date(2026, 11, 1), toMonth: date(2027, 1, 1));
      expect(s.map((m) => m.month), [date(2026, 11, 1), date(2026, 12, 1), date(2027, 1, 1)]);
      expect(s[0].totals.income, brl('100,00'));
      expect(s[1].totals.income.isZero, isTrue);
      expect(s[2].totals.expense, brl('40,00'));
    });

    test('variação percentual em relação ao mês anterior', () {
      expect(percentChange(brl('100,00'), brl('125,00')), closeTo(25, 1e-9));
      expect(percentChange(brl('0'), brl('10,00')), isNull);
    });

    test('totais por categoria', () {
      final entries = [
        expense('10,00', date(2026, 12, 1), category: 'ali'),
        expense('15,50', date(2026, 12, 2), category: 'ali'),
        expense('99,00', date(2026, 12, 3), category: 'lazer'),
        income('1,00', date(2026, 12, 3)),
      ];
      final m = totalsByCategory(entries,
          kind: CategoryKind.expense, from: date(2026, 12, 1), to: date(2026, 12, 31));
      expect(m['ali'], brl('25,50'));
      expect(m['lazer'], brl('99,00'));
      expect(m.length, 2);
    });

    test('fluxo de caixa por data de pagamento', () {
      final entries = [
        income('3.000,00', date(2026, 12, 5)),
        expense('500,00', date(2026, 12, 6)),
        cardPayment('800,00', date(2026, 12, 10), cardId: 'C1', invoiceDue: date(2026, 12, 10)),
        invest(EntryKind.investContribution, '1.000,00', date(2026, 12, 11)),
        invest(EntryKind.investRedemption, '200,00', date(2026, 12, 12)),
        transfer('50,00', date(2026, 12, 13), 'A', 'B'),
      ];
      final cf = CashFlow.of(entries, from: date(2026, 12, 1), to: date(2026, 12, 31));
      expect(cf.operatingIn, brl('3.000,00'));
      expect(cf.operatingOut, brl('500,00'));
      expect(cf.cardPayments, brl('800,00'));
      expect(cf.investedOut, brl('1.000,00'));
      expect(cf.investedIn, brl('200,00'));
      expect(cf.net, brl('900,00'));
    });

    test('contas a pagar classificadas pelo vencimento', () {
      final today = date(2026, 12, 10);
      final entries = [
        expense('1,00', date(2026, 12, 8), paid: false),
        expense('2,00', date(2026, 12, 10), paid: false),
        expense('3,00', date(2026, 12, 12), paid: false),
        expense('4,00', date(2026, 12, 30), paid: false),
        expense('5,00', date(2026, 12, 1)),
      ];
      final bills = pendingBills(entries, today: today, reminderDays: 3);
      expect(bills.map((b) => b.state),
          [BillState.overdue, BillState.dueToday, BillState.dueSoon, BillState.upcoming]);
      expect(bills.first.daysUntilDue, -2);
    });
  });

  group('Validação de lançamentos', () {
    test('lançamentos bem formados não têm erros', () {
      expect(income('1,00', date(2026, 12, 1)).validate(), isEmpty);
      expect(transfer('1,00', date(2026, 12, 1), 'A', 'B').validate(), isEmpty);
      expect(
        cardPayment('1,00', date(2026, 12, 1), cardId: 'C', invoiceDue: date(2026, 12, 5)).validate(),
        isEmpty,
      );
    });

    test('transferência para a mesma conta é recusada', () {
      expect(transfer('1,00', date(2026, 12, 1), 'A', 'A').validate(), isNotEmpty);
    });

    test('despesa paga sem conta é recusada; pendente sem conta é aceita', () {
      expect(expense('1,00', date(2026, 12, 1), account: null).validate(), isNotEmpty);
      expect(expense('1,00', date(2026, 12, 1), account: null, paid: false).validate(), isEmpty);
    });

    test('compra no cartão com conta bancária é recusada', () {
      final e = LedgerEntry(
        id: 'x',
        kind: EntryKind.expense,
        status: EntryStatus.paid,
        description: 'Compra',
        amount: brl('10,00'),
        occurredOn: date(2026, 12, 1),
        paidOn: date(2026, 12, 1),
        cardId: 'C',
        accountId: 'A',
        invoiceDueOn: date(2027, 1, 5),
        categoryId: 'cat',
      );
      expect(e.validate(), contains('Compra no cartão não sai de conta bancária.'));
    });

    test('ida e volta em JSON preserva valores e quantidade decimal', () {
      final e = LedgerEntry(
        id: 'x',
        kind: EntryKind.investContribution,
        status: EntryStatus.paid,
        description: 'Compra BTC',
        amount: brl('1.234,56'),
        occurredOn: date(2026, 12, 1),
        paidOn: date(2026, 12, 1),
        accountId: 'A',
        investmentId: 'inv',
        quantity: Decimal.parse('0.00012345'),
      );
      final back = LedgerEntry.fromJson({...e.toJson(), 'competence_on': '2026-12-01'});
      expect(back.amount.cents, 123456);
      expect(back.quantity, Decimal.parse('0.00012345'));
      expect(back.occurredOn, date(2026, 12, 1));
      expect(back.validate(), isEmpty);
    });
  });
}
