import 'package:meu_financeiro/core/dates/dates.dart';
import 'package:meu_financeiro/core/money/money.dart';
import 'package:meu_financeiro/domain/models/entities.dart';
import 'package:meu_financeiro/domain/models/enums.dart';
import 'package:meu_financeiro/domain/models/ledger_entry.dart';
import 'package:meu_financeiro/domain/models/snapshot.dart';

import 'helpers.dart';

/// Compra no cartão C1 (fecha dia 25, vence dia 5).
LedgerEntry purchase(String value, DateTime on, DateTime invoiceDue,
        {String category = 'laz', String desc = 'Compra', int? n, int? count}) =>
    LedgerEntry(
      id: newTestId(),
      kind: EntryKind.expense,
      status: EntryStatus.paid,
      description: desc,
      amount: brl(value),
      occurredOn: on,
      paidOn: on,
      cardId: 'C1',
      invoiceDueOn: invoiceDue,
      categoryId: category,
      installmentGroupId: n == null ? null : 'grupo',
      installmentNumber: n,
      installmentCount: count,
    );

final today = date(2026, 12, 3);

/// Cenário sintético com valores conferidos à mão (ver cada teste).
FinanceSnapshot scenario() => FinanceSnapshot(
      accounts: [account('A', initial: '1.000,00'), account('B')],
      cards: const [
        CreditCard(id: 'C1', name: 'Cartão C1', limit: Money(500000), closingDay: 25, dueDay: 5, paymentAccountId: 'A'),
      ],
      categories: const [
        Category(id: 'sal', kind: CategoryKind.income, name: 'Salário'),
        Category(id: 'ali', kind: CategoryKind.expense, name: 'Alimentação'),
        Category(id: 'mor', kind: CategoryKind.expense, name: 'Moradia'),
        Category(id: 'laz', kind: CategoryKind.expense, name: 'Lazer'),
      ],
      investments: const [Investment(id: 'inv-1', name: 'CDB Banco', type: InvestmentType.cdb)],
      investmentValuations: [
        InvestmentValuation(id: 'v1', investmentId: 'inv-1', valuedOn: date(2026, 11, 30), marketValue: brl('1.020,00')),
      ],
      entries: [
        income('5.000,00', date(2026, 11, 5), category: 'sal'),
        income('5.000,00', date(2026, 12, 5), category: 'sal', paid: false),
        expense('1.200,00', date(2026, 11, 10), category: 'mor'),
        expense('80,00', date(2026, 11, 20), category: 'ali', paid: false), // atrasada
        expense('300,00', date(2026, 12, 2), category: 'ali'),
        expense('1.200,00', date(2026, 12, 10), category: 'mor', paid: false),
        // Compra de 10/11 em 2x: 1ª parcela na fatura de 05/12, 2ª na de 05/01.
        purchase('200,00', date(2026, 11, 10), date(2026, 12, 5), desc: 'Fone', n: 1, count: 2),
        purchase('200,00', date(2026, 11, 10), date(2027, 1, 5), desc: 'Fone', n: 2, count: 2),
        // Compra de 28/11 (depois do fechamento de 25/11): fatura de 05/01.
        purchase('600,00', date(2026, 11, 28), date(2027, 1, 5), category: 'ali'),
        cardPayment('200,00', date(2026, 12, 1), cardId: 'C1', invoiceDue: date(2026, 12, 5)),
        transfer('500,00', date(2026, 12, 2), 'A', 'B'),
        invest(EntryKind.investContribution, '1.000,00', date(2026, 11, 15)),
        invest(EntryKind.investYield, '10,00', date(2026, 12, 1)),
      ],
    );
