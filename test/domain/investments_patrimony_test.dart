import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meu_financeiro/core/dates/dates.dart';
import 'package:meu_financeiro/core/money/money.dart';
import 'package:meu_financeiro/domain/models/entities.dart';
import 'package:meu_financeiro/domain/models/enums.dart';
import 'package:meu_financeiro/domain/models/ledger_entry.dart';
import 'package:meu_financeiro/domain/models/snapshot.dart';
import 'package:meu_financeiro/domain/services/balances.dart';
import 'package:meu_financeiro/domain/services/dashboard.dart';
import 'package:meu_financeiro/domain/services/entry_builder.dart';
import 'package:meu_financeiro/domain/services/totals.dart';
import 'package:meu_financeiro/domain/services/goals.dart';
import 'package:meu_financeiro/domain/services/installments.dart';
import 'package:meu_financeiro/domain/services/investments.dart';
import 'package:meu_financeiro/domain/services/patrimony.dart';

import 'helpers.dart';

const cdb = Investment(id: 'cdb', name: 'CDB Banco X', type: InvestmentType.cdb);
const acao = Investment(id: 'acao', name: 'Ação ABC', type: InvestmentType.stock);

LedgerEntry move(EntryKind kind, String value, DateTime on,
        {String inv = 'cdb', String? account = 'A', String? qty}) =>
    LedgerEntry(
      id: newTestId(),
      kind: kind,
      status: EntryStatus.paid,
      description: kind.label,
      amount: brl(value),
      occurredOn: on,
      paidOn: on,
      accountId: account,
      investmentId: inv,
      quantity: qty == null ? null : Decimal.parse(qty),
    );

InvestmentValuation valuation(String value, DateTime on, {String inv = 'cdb'}) =>
    InvestmentValuation(id: newTestId(), investmentId: inv, valuedOn: on, marketValue: brl(value));

void main() {
  group('Investimentos', () {
    test('sem avaliação informada, o valor atual é o aplicado (nada inventado)', () {
      final p = InvestmentService.position(cdb, [move(EntryKind.investContribution, '1.000,00', date(2026, 1, 10))], []);
      expect(p.currentValue, brl('1.000,00'));
      expect(p.hasValuation, isFalse);
      expect(p.profit, Money.zero);
    });

    test('avaliação + aportes e resgates posteriores', () {
      final moves = [
        move(EntryKind.investContribution, '1.000,00', date(2026, 1, 10)),
        move(EntryKind.investContribution, '200,00', date(2026, 4, 5)),
        move(EntryKind.investRedemption, '300,00', date(2026, 5, 10)),
      ];
      final vals = [valuation('1.050,00', date(2026, 3, 31))];

      final mar = InvestmentService.position(cdb, moves, vals, asOf: date(2026, 3, 31));
      expect(mar.currentValue, brl('1.050,00'));
      expect(mar.profit, brl('50,00'));
      expect(mar.returnPercent, closeTo(5, 1e-9));

      final abr = InvestmentService.position(cdb, moves, vals, asOf: date(2026, 4, 30));
      expect(abr.currentValue, brl('1.250,00'));

      final mai = InvestmentService.position(cdb, moves, vals, asOf: date(2026, 5, 31));
      expect(mai.currentValue, brl('950,00'));
      expect(mai.profit, brl('50,00'), reason: '950 + 300 resgatados − 1.200 aportados');
    });

    test('avaliação no mesmo dia do aporte não conta o aporte duas vezes', () {
      final p = InvestmentService.position(
        cdb,
        [move(EntryKind.investContribution, '1.000,00', date(2026, 1, 10))],
        [valuation('1.000,00', date(2026, 1, 10))],
      );
      expect(p.currentValue, brl('1.000,00'));
    });

    test('ações: preço médio, venda pelo preço médio e lucro realizado', () {
      final moves = [
        move(EntryKind.investContribution, '200,00', date(2026, 1, 5), inv: 'acao', qty: '10'),
        move(EntryKind.investContribution, '300,00', date(2026, 2, 5), inv: 'acao', qty: '10'),
        move(EntryKind.investRedemption, '150,00', date(2026, 3, 5), inv: 'acao', qty: '5'),
      ];
      final p = InvestmentService.position(acao, moves, []);
      expect(p.quantity, Decimal.parse('15'));
      expect(p.averagePrice, Decimal.parse('25'));
      expect(p.costBasis, brl('375,00'));
      expect(p.currentValue, brl('375,00'));
      expect(p.profit, brl('25,00'), reason: 'vendeu 5 por 150 com custo de 125');
    });

    test('rendimentos: pagos em conta x reinvestidos', () {
      final pago = InvestmentService.position(cdb, [
        move(EntryKind.investContribution, '1.000,00', date(2026, 1, 10)),
        move(EntryKind.investYield, '10,00', date(2026, 2, 10)),
      ], []);
      expect(pago.currentValue, brl('1.000,00'));
      expect(pago.yieldsPaidOut, brl('10,00'));
      expect(pago.profit, brl('10,00'));

      final reinvestido = InvestmentService.position(cdb, [
        move(EntryKind.investContribution, '1.000,00', date(2026, 1, 10)),
        move(EntryKind.investYield, '10,00', date(2026, 2, 10), account: null),
      ], []);
      expect(reinvestido.currentValue, brl('1.010,00'));
      expect(reinvestido.profit, brl('10,00'));
    });

    test('distribuição da carteira por tipo', () {
      final moves = [
        move(EntryKind.investContribution, '1.000,00', date(2026, 1, 10)),
        move(EntryKind.investContribution, '500,00', date(2026, 1, 10), inv: 'acao', qty: '10'),
      ];
      final positions = InvestmentService.positions([cdb, acao], moves, []);
      final alloc = InvestmentService.allocation(positions);
      expect(alloc[InvestmentType.cdb], brl('1.000,00'));
      expect(alloc[InvestmentType.stock], brl('500,00'));
      expect(InvestmentService.totalValue(positions), brl('1.500,00'));
    });
  });

  group('Movimentações de investimento a partir do formulário', () {
    test('aporte com conta: sai da conta, não é despesa e entra na posição', () {
      final contaA = account('A', initial: '5.000,00', on: date(2026, 1, 1));
      final aporte = buildInvestmentMovement(
        kind: EntryKind.investContribution,
        investment: acao,
        amount: brl('1.000,00'),
        date: date(2026, 2, 1),
        accountId: 'A',
        quantity: Decimal.parse('40'),
        newId: newTestId,
      );
      expect(aporte.validate(), isEmpty);
      expect(aporte.description, 'Aporte em Ação ABC');
      expect(BalanceService.balanceOf(contaA, [aporte]), brl('4.000,00'));
      expect(PeriodTotals.ofMonth([aporte], date(2026, 2, 1)).expense, Money.zero);
      final p = InvestmentService.position(acao, [aporte], []);
      expect(p.averagePrice, Decimal.parse('25'));
    });

    test('posição anterior ao app (sem conta) e rendimento sem quantidade', () {
      final antigo = buildInvestmentMovement(
        kind: EntryKind.investContribution,
        investment: cdb,
        amount: brl('10.000,00'),
        date: date(2025, 6, 1),
        newId: newTestId,
      );
      final rendimento = buildInvestmentMovement(
        kind: EntryKind.investYield,
        investment: cdb,
        amount: brl('80,00'),
        date: date(2026, 1, 1),
        quantity: Decimal.parse('3'),
        newId: newTestId,
      );
      expect(antigo.validate(), isEmpty);
      expect(antigo.accountId, isNull);
      expect(rendimento.quantity, isNull, reason: 'rendimento não tem quantidade');
      expect(rendimento.validate(), isEmpty);
      expect(() => buildInvestmentMovement(
            kind: EntryKind.expense,
            investment: cdb,
            amount: brl('1,00'),
            date: date(2026, 1, 1),
            newId: newTestId,
          ), throwsArgumentError);
    });
  });

  group('Patrimônio líquido', () {
    final contaA = account('A', initial: '1.000,00', on: date(2026, 1, 1));
    final cartao = card('C1', closing: 25, due: 5);
    final compra = buildCardPurchase(
      card: cartao,
      description: 'TV',
      total: brl('600,00'),
      purchasedOn: date(2026, 1, 3),
      installments: 3,
      categoryId: 'cat',
      newId: newTestId,
    );
    const carro = PatrimonyItem(id: 'carro', type: PatrimonyType.vehicle, name: 'Carro');
    const financiamento = PatrimonyItem(id: 'fin', type: PatrimonyType.financing, name: 'Financiamento');
    final valores = [
      PatrimonyValuation(id: 'v1', itemId: 'carro', valuedOn: date(2026, 1, 1), value: brl('50.000,00')),
      PatrimonyValuation(id: 'v2', itemId: 'fin', valuedOn: date(2026, 1, 1), value: brl('30.000,00')),
      PatrimonyValuation(id: 'v3', itemId: 'fin', valuedOn: date(2026, 2, 1), value: brl('29.000,00')),
    ];

    FinanceSnapshot snap(List<LedgerEntry> extra) => FinanceSnapshot(
          accounts: [contaA],
          cards: [cartao],
          entries: [...compra, move(EntryKind.investContribution, '400,00', date(2026, 1, 20)), ...extra],
          investments: const [cdb],
          patrimonyItems: const [carro, financiamento],
          patrimonyValuations: valores,
        );

    test('ativos − passivos, com dívida do cartão e financiamento', () {
      final nw = PatrimonyService.at(snap(const []), date(2026, 2, 15));
      expect(nw.accounts, brl('600,00'));
      expect(nw.investments, brl('400,00'));
      expect(nw.otherAssets, brl('50.000,00'));
      expect(nw.cardDebt, brl('600,00'));
      expect(nw.otherLiabilities, brl('29.000,00'));
      expect(nw.netWorth, brl('21.400,00'));
    });

    test('pagar a fatura não altera o patrimônio (só troca caixa por dívida)', () {
      final pagamento = cardPayment('200,00', date(2026, 2, 5), cardId: 'C1', invoiceDue: date(2026, 2, 5));
      final antes = PatrimonyService.at(snap(const []), date(2026, 2, 15));
      final depois = PatrimonyService.at(snap([pagamento]), date(2026, 2, 15));
      expect(depois.accounts, brl('400,00'));
      expect(depois.cardDebt, brl('400,00'));
      expect(depois.netWorth, antes.netWorth);
    });

    test('evolução mensal usa o último valor informado de cada mês', () {
      final series = PatrimonyService.monthly(
        snap(const []),
        fromMonth: date(2026, 1, 1),
        toMonth: date(2026, 2, 1),
        today: date(2026, 2, 15),
      );
      expect(series.map((n) => n.date), [date(2026, 1, 31), date(2026, 2, 15)]);
      expect(series[0].otherLiabilities, brl('30.000,00'));
      expect(series[1].otherLiabilities, brl('29.000,00'));
    });
  });

  group('Metas', () {
    test('progresso por aportes e quanto guardar por mês', () {
      final goal = Goal(
        id: 'g1',
        kind: GoalKind.emergencyFund,
        name: 'Reserva',
        target: brl('10.000,00'),
        targetOn: date(2027, 10, 1),
      );
      final p = GoalService.progress(
        goal,
        contributions: [
          GoalContribution(id: 'a', goalId: 'g1', contributedOn: date(2026, 11, 1), amount: brl('3.000,00')),
          GoalContribution(id: 'b', goalId: 'g1', contributedOn: date(2026, 11, 2), amount: brl('-500,00')),
        ],
        accountBalances: const {},
        today: date(2026, 12, 3),
      );
      expect(p.current, brl('2.500,00'));
      expect(p.fraction, closeTo(0.25, 1e-9));
      expect(p.remaining, brl('7.500,00'));
      expect(p.monthsLeft, 10);
      expect(p.monthlyNeeded, brl('750,00'));
    });

    test('meta vinculada a conta usa o saldo; parcela mensal arredonda para cima', () {
      final goal = Goal(
        id: 'g2',
        kind: GoalKind.saving,
        name: 'Viagem',
        target: brl('10,00'),
        targetOn: date(2027, 3, 1),
        accountId: 'A',
      );
      final p = GoalService.progress(goal,
          contributions: const [], accountBalances: {'A': brl('0,00')}, today: date(2026, 12, 3));
      expect(p.monthsLeft, 3);
      expect(p.monthlyNeeded, brl('3,34'));
      final done = GoalService.progress(goal,
          contributions: const [], accountBalances: {'A': brl('12,00')}, today: date(2026, 12, 3));
      expect(done.isCompleted, isTrue);
      expect(done.fraction, 1);
    });
  });

  group('Dashboard', () {
    test('indicadores do mês calculados a partir dos lançamentos', () {
      final contaA = account('A', initial: '1.000,00', on: date(2026, 1, 1));
      final cartao = card('C1', closing: 25, due: 5);
      final s = FinanceSnapshot(
        accounts: [contaA],
        cards: [cartao],
        categories: const [
          Category(id: 'ali', kind: CategoryKind.expense, name: 'Alimentação'),
          Category(id: 'mor', kind: CategoryKind.expense, name: 'Moradia'),
        ],
        entries: [
          income('5.000,00', date(2026, 12, 5)),
          income('4.000,00', date(2026, 11, 5)),
          expense('1.500,00', date(2026, 12, 1), category: 'mor'),
          expense('300,00', date(2026, 12, 2), category: 'ali'),
          expense('99,90', date(2026, 12, 5), paid: false, category: 'mor'),
          ...buildCardPurchase(
            card: cartao,
            description: 'Mercado',
            total: brl('250,00'),
            purchasedOn: date(2026, 11, 20),
            installments: 1,
            categoryId: 'ali',
            newId: newTestId,
          ),
        ],
      );
      final d = DashboardService.build(s, month: date(2026, 12, 1), today: date(2026, 12, 3));
      expect(d.totalAvailable, brl('3.200,00'),
          reason: '1.000 + 4.000 − 1.500 − 300 (a receita do dia 5 ainda não entrou)');
      expect(d.current.income, brl('5.000,00'));
      expect(d.current.expense, brl('2.149,90'), reason: 'inclui a compra de nov. na fatura de dez.');
      expect(d.incomeChange, closeTo(25, 1e-9));
      expect(d.cards.single.bill, brl('250,00'));
      expect(d.cards.single.billDueOn, date(2026, 12, 5));
      expect(d.bills.single.entry.amount, brl('99,90'));
      expect(d.expensesByCategory.first.label, 'Moradia');
      expect(d.incomeVsExpense, hasLength(6));
      expect(d.netWorthSeries, hasLength(12));
      expect(d.netWorth.cardDebt, brl('250,00'));
    });

    test('sem dados, tudo zero e listas vazias', () {
      final d = DashboardService.build(FinanceSnapshot.empty, month: date(2026, 12, 1), today: date(2026, 12, 3));
      expect(d.totalAvailable, Money.zero);
      expect(d.netWorth.netWorth, Money.zero);
      expect(d.cards, isEmpty);
      expect(d.bills, isEmpty);
      expect(d.expensesByCategory, isEmpty);
    });
  });
}
