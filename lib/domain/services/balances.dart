import '../../core/money/money.dart';
import '../models/entities.dart';
import '../models/enums.dart';
import '../models/ledger_entry.dart';

/// Saldos de contas a partir do razão.
///
/// Só lançamentos efetivados (`paid`) mexem no saldo, na data [LedgerEntry.paidOn].
/// Compras no cartão não afetam contas: quem afeta é o pagamento da fatura.
class BalanceService {
  const BalanceService._();

  /// Efeito (com sinal) de um lançamento sobre a conta [accountId].
  static Money effectOn(LedgerEntry e, String accountId) {
    if (!e.isPaid) return Money.zero;
    final a = e.amount;
    switch (e.kind) {
      case EntryKind.income:
      case EntryKind.investRedemption:
      case EntryKind.investYield:
        return e.accountId == accountId ? a : Money.zero;
      case EntryKind.expense:
        return (e.cardId == null && e.accountId == accountId) ? -a : Money.zero;
      case EntryKind.cardPayment:
      case EntryKind.investContribution:
        return e.accountId == accountId ? -a : Money.zero;
      case EntryKind.transfer:
        var r = Money.zero;
        if (e.accountId == accountId) r -= a;
        if (e.toAccountId == accountId) r += a;
        return r;
    }
  }

  /// Saldo de todas as contas, opcionalmente até a data [asOf] (inclusive).
  static Map<String, Money> balances(
    Iterable<Account> accounts,
    Iterable<LedgerEntry> entries, {
    DateTime? asOf,
  }) {
    final cents = <String, int>{};
    final startOn = <String, DateTime>{};
    for (final acc in accounts) {
      final counts = asOf == null || !asOf.isBefore(acc.initialBalanceOn);
      cents[acc.id] = counts ? acc.initialBalance.cents : 0;
      startOn[acc.id] = acc.initialBalanceOn;
    }
    // O saldo inicial é o saldo no começo do dia informado: movimentos
    // anteriores a ele já estão embutidos e não são somados de novo.
    void add(String? id, int value, DateTime when) {
      if (id == null || !cents.containsKey(id) || when.isBefore(startOn[id]!)) return;
      cents[id] = cents[id]! + value;
    }

    for (final e in entries) {
      if (!e.isPaid) continue;
      final when = e.paidOn!;
      if (asOf != null && when.isAfter(asOf)) continue;
      final v = e.amount.cents;
      switch (e.kind) {
        case EntryKind.income:
        case EntryKind.investRedemption:
        case EntryKind.investYield:
          add(e.accountId, v, when);
        case EntryKind.expense:
          if (e.cardId == null) add(e.accountId, -v, when);
        case EntryKind.cardPayment:
        case EntryKind.investContribution:
          add(e.accountId, -v, when);
        case EntryKind.transfer:
          add(e.accountId, -v, when);
          add(e.toAccountId, v, when);
      }
    }
    return cents.map((k, v) => MapEntry(k, Money(v)));
  }

  static Money balanceOf(Account account, Iterable<LedgerEntry> entries, {DateTime? asOf}) =>
      balances([account], entries, asOf: asOf)[account.id]!;

  /// Saldo total disponível: contas ativas marcadas para entrar no total.
  static Money totalAvailable(Iterable<Account> accounts, Map<String, Money> balances) =>
      Money.sum(accounts
          .where((a) => a.includeInTotals && !a.isArchived)
          .map((a) => balances[a.id] ?? Money.zero));
}

/// Resumo de movimentações de uma conta num período.
class AccountActivity {
  const AccountActivity({
    required this.inflows,
    required this.outflows,
    required this.transfersIn,
    required this.transfersOut,
  });

  /// Entradas que não são transferências entre contas próprias.
  final Money inflows;

  /// Saídas que não são transferências entre contas próprias.
  final Money outflows;
  final Money transfersIn;
  final Money transfersOut;

  Money get net => inflows - outflows + transfersIn - transfersOut;

  static AccountActivity of(
    String accountId,
    Iterable<LedgerEntry> entries, {
    required DateTime from,
    required DateTime to,
  }) {
    var inflows = 0, outflows = 0, tIn = 0, tOut = 0;
    for (final e in entries) {
      if (!e.isPaid) continue;
      final d = e.paidOn!;
      if (d.isBefore(from) || d.isAfter(to)) continue;
      final v = e.amount.cents;
      if (e.kind == EntryKind.transfer) {
        if (e.accountId == accountId) tOut += v;
        if (e.toAccountId == accountId) tIn += v;
        continue;
      }
      final effect = BalanceService.effectOn(e, accountId).cents;
      if (effect > 0) inflows += effect;
      if (effect < 0) outflows += -effect;
    }
    return AccountActivity(
      inflows: Money(inflows),
      outflows: Money(outflows),
      transfersIn: Money(tIn),
      transfersOut: Money(tOut),
    );
  }
}
