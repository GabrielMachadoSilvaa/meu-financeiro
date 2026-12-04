import 'dart:math' as math;

import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../models/entities.dart';
import '../models/enums.dart';
import '../models/ledger_entry.dart';
import '../models/snapshot.dart';
import 'balances.dart';
import 'investments.dart';

/// Composição do patrimônio numa data.
///
/// Patrimônio líquido = ativos − passivos, onde:
///  * ativos = saldos de todas as contas + valor dos investimentos + bens;
///  * passivos = dívida dos cartões (compras ainda não pagas, inclusive
///    parcelas futuras) + dívidas cadastradas (financiamentos, empréstimos…).
class NetWorth {
  const NetWorth({
    required this.date,
    required this.accounts,
    required this.investments,
    required this.otherAssets,
    required this.cardDebt,
    required this.otherLiabilities,
  });

  final DateTime date;
  final Money accounts;
  final Money investments;
  final Money otherAssets;
  final Money cardDebt;
  final Money otherLiabilities;

  Money get assets => accounts + investments + otherAssets;
  Money get liabilities => cardDebt + otherLiabilities;
  Money get netWorth => assets - liabilities;
}

class PatrimonyService {
  const PatrimonyService._();

  /// Último valor informado de um bem/dívida até [date] (zero se nenhum).
  static Money itemValueAt(String itemId, Iterable<PatrimonyValuation> valuations, DateTime date) {
    PatrimonyValuation? best;
    for (final v in valuations) {
      if (v.itemId != itemId || v.valuedOn.isAfter(date)) continue;
      if (best == null || v.valuedOn.isAfter(best.valuedOn)) best = v;
    }
    return best?.value ?? Money.zero;
  }

  /// Dívida de cartões até [date]: compras feitas − pagamentos feitos, por cartão.
  static Money cardDebtAt(Iterable<LedgerEntry> entries, DateTime date) {
    final perCard = <String, int>{};
    for (final e in entries) {
      final cardId = e.cardId;
      if (cardId == null) continue;
      if (e.kind == EntryKind.expense && !e.occurredOn.isAfter(date)) {
        perCard[cardId] = (perCard[cardId] ?? 0) + e.amount.cents;
      } else if (e.kind == EntryKind.cardPayment && e.isPaid && !e.paidOn!.isAfter(date)) {
        perCard[cardId] = (perCard[cardId] ?? 0) - e.amount.cents;
      }
    }
    return Money(perCard.values.fold(0, (acc, v) => acc + math.max(0, v)));
  }

  static NetWorth at(FinanceSnapshot s, DateTime date) {
    final balances = BalanceService.balances(s.accounts, s.entries, asOf: date);
    final positions = InvestmentService.positions(
      s.investments,
      s.entries,
      s.investmentValuations,
      asOf: date,
    );
    var assets = 0, liabilities = 0;
    for (final item in s.patrimonyItems) {
      final value = itemValueAt(item.id, s.patrimonyValuations, date).cents;
      if (item.nature == PatrimonyNature.asset) {
        assets += value;
      } else {
        liabilities += value;
      }
    }
    return NetWorth(
      date: date,
      accounts: Money.sum(balances.values),
      investments: InvestmentService.totalValue(positions),
      otherAssets: Money(assets),
      cardDebt: cardDebtAt(s.entries, date),
      otherLiabilities: Money(liabilities),
    );
  }

  /// Patrimônio no fim de cada mês (ou em [today], no mês corrente).
  static List<NetWorth> monthly(
    FinanceSnapshot s, {
    required DateTime fromMonth,
    required DateTime toMonth,
    required DateTime today,
  }) {
    final result = <NetWorth>[];
    for (var m = monthStart(fromMonth); !m.isAfter(monthStart(toMonth)); m = addMonths(m, 1, anchorDay: 1)) {
      final end = monthEnd(m);
      result.add(at(s, end.isAfter(today) ? today : end));
    }
    return result;
  }
}
