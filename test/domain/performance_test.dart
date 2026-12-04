import 'package:flutter_test/flutter_test.dart';
import 'package:meu_financeiro/core/dates/dates.dart';
import 'package:meu_financeiro/core/money/money.dart';
import 'package:meu_financeiro/domain/models/entities.dart';
import 'package:meu_financeiro/domain/models/enums.dart';
import 'package:meu_financeiro/domain/models/ledger_entry.dart';
import 'package:meu_financeiro/domain/models/report.dart';
import 'package:meu_financeiro/domain/models/snapshot.dart';
import 'package:meu_financeiro/domain/services/bills.dart';
import 'package:meu_financeiro/domain/services/card_billing.dart';
import 'package:meu_financeiro/domain/services/dashboard.dart';
import 'package:meu_financeiro/domain/services/reports.dart';

import 'helpers.dart';

final _today = date(2026, 12, 3);

/// Cinco anos de uso intenso (valores sintéticos): ~5 lançamentos por dia,
/// 2 cartões com compras parceladas, 8 investimentos com aportes e avaliações
/// mensais. Bem acima do uso pessoal típico.
FinanceSnapshot _heavySnapshot() {
  final entries = <LedgerEntry>[];
  final cards = [card('C1', closing: 25, due: 5, limit: '20.000,00'), card('C2', closing: 3, due: 10, limit: '10.000,00')];
  final investments = [
    for (var i = 0; i < 8; i++) Investment(id: 'inv-$i', name: 'Investimento $i', type: InvestmentType.values[i % 9]),
  ];
  final valuations = <InvestmentValuation>[];
  var seq = 0;
  for (var d = date(2022, 1, 1); !d.isAfter(_today); d = d.add(const Duration(days: 1))) {
    for (var k = 0; k < 3; k++) {
      entries.add(expense('${10 + (seq++ % 90)},${(seq % 100).toString().padLeft(2, '0')}', d,
          category: 'cat-${seq % 8}', account: 'A'));
    }
    final c = cards[seq % 2];
    final billing = CardBilling.of(c);
    final parcels = 1 + seq % 4;
    for (var p = 0; p < parcels; p++) {
      entries.add(LedgerEntry(
        id: newTestId(),
        kind: EntryKind.expense,
        status: EntryStatus.paid,
        description: 'Compra',
        amount: Money(5000 + seq % 3000),
        occurredOn: d,
        paidOn: d,
        cardId: c.id,
        invoiceDueOn: billing.invoiceDueForPurchase(d, installmentIndex: p),
        categoryId: 'cat-${seq % 8}',
        installmentGroupId: parcels > 1 ? 'g$seq' : null,
        installmentNumber: parcels > 1 ? p + 1 : null,
        installmentCount: parcels > 1 ? parcels : null,
      ));
    }
    if (d.day == 5) {
      entries.add(income('8.000,00', d, category: 'cat-sal'));
      for (final c in cards) {
        entries.add(cardPayment('1.500,00', d, cardId: c.id, invoiceDue: CardBilling.of(c).invoiceDueForPurchase(d)));
      }
      for (final inv in investments) {
        entries.add(invest(EntryKind.investContribution, '300,00', d, investment: inv.id));
        valuations.add(InvestmentValuation(
          id: newTestId(),
          investmentId: inv.id,
          valuedOn: d,
          marketValue: Money(30000 * (d.year - 2021) * 12 + d.month * 31000),
        ));
      }
    }
    if (d.day == 15) {
      entries.add(transfer('500,00', d, 'A', 'B'));
      entries.add(expense('1.200,00', d, category: 'cat-0', paid: d.isBefore(_today)));
    }
  }
  return FinanceSnapshot(
    accounts: [account('A', initial: '10.000,00', on: date(2022, 1, 1)), account('B', on: date(2022, 1, 1))],
    cards: cards,
    categories: [
      for (var i = 0; i < 8; i++) Category(id: 'cat-$i', kind: CategoryKind.expense, name: 'Categoria $i'),
      const Category(id: 'cat-sal', kind: CategoryKind.income, name: 'Salário'),
    ],
    entries: entries,
    investments: investments,
    investmentValuations: valuations,
  );
}

int _ms(void Function() body) {
  final sw = Stopwatch()..start();
  body();
  return sw.elapsedMilliseconds;
}

void main() {
  final s = _heavySnapshot();

  test('volume do teste: mais de 10 mil lançamentos', () {
    expect(s.entries.length, greaterThan(10000));
  });

  test('dashboard, contas a pagar e relatórios de 12 meses respondem rápido', () {
    final timings = <String, int>{
      'Dashboard': _ms(() => DashboardService.build(s, month: _today, today: _today)),
      'Contas a pagar': _ms(() => payables(s, today: _today, reminderDays: 3)),
    };
    final year = PeriodPreset.last12Months.resolve(_today)!;
    for (final kind in ReportKind.values) {
      timings[kind.title] = _ms(() => ReportService.build(kind, s, year, today: _today));
    }
    // ignore: avoid_print
    print('Tempos com ${s.entries.length} lançamentos: $timings');
    // Limite folgado (máquina de teste); na Web o JavaScript é algumas vezes mais lento.
    for (final e in timings.entries) {
      expect(e.value, lessThan(1500), reason: '${e.key} levou ${e.value} ms');
    }
  });
}
