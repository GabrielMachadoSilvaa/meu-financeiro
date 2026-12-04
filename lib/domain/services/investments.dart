import 'dart:math' as math;

import 'package:decimal/decimal.dart';

import '../../core/money/money.dart';
import '../models/entities.dart';
import '../models/enums.dart';
import '../models/ledger_entry.dart';

/// Situação de um investimento numa data.
///
/// Nenhuma cotação é inventada: o valor de mercado só existe quando o
/// proprietário informa uma avaliação ([InvestmentValuation]). Sem avaliação,
/// o valor atual é o valor aplicado ([hasValuation] = false).
class InvestmentPosition {
  const InvestmentPosition({
    required this.investment,
    required this.contributed,
    required this.redeemed,
    required this.yieldsPaidOut,
    required this.yieldsReinvested,
    required this.costBasis,
    required this.currentValue,
    required this.hasValuation,
    this.quantity,
    this.averagePrice,
    this.lastValuationOn,
  });

  final Investment investment;

  /// Soma dos aportes.
  final Money contributed;

  /// Soma dos resgates (valor recebido).
  final Money redeemed;

  /// Rendimentos creditados em conta (dividendos, juros pagos).
  final Money yieldsPaidOut;

  /// Rendimentos que ficaram no próprio investimento.
  final Money yieldsReinvested;

  /// Valor aplicado que ainda está na posição.
  final Money costBasis;

  /// Valor atual: última avaliação informada ajustada pelas movimentações
  /// posteriores, ou o valor aplicado quando não há avaliação.
  final Money currentValue;
  final bool hasValuation;

  /// Quantidade em carteira (só quando as movimentações têm quantidade).
  final Decimal? quantity;

  /// Preço médio de compra (só quando há quantidade).
  final Decimal? averagePrice;
  final DateTime? lastValuationOn;

  Money get totalYields => yieldsPaidOut + yieldsReinvested;

  /// Lucro/prejuízo acumulado = valor atual + resgates + rendimentos pagos − aportes.
  Money get profit => currentValue + redeemed + yieldsPaidOut - contributed;

  /// Rentabilidade acumulada simples sobre o total aportado (null sem aportes).
  double? get returnPercent =>
      contributed.isZero ? null : profit.cents / contributed.cents * 100;
}

class InvestmentService {
  const InvestmentService._();

  static InvestmentPosition position(
    Investment investment,
    Iterable<LedgerEntry> entries,
    Iterable<InvestmentValuation> valuations, {
    DateTime? asOf,
  }) {
    final moves = entries
        .where((e) =>
            e.investmentId == investment.id &&
            e.kind.isInvestment &&
            (asOf == null || !e.occurredOn.isAfter(asOf)))
        .toList()
      ..sort((a, b) => a.occurredOn.compareTo(b.occurredOn));
    final vals = valuations
        .where((v) => v.investmentId == investment.id && (asOf == null || !v.valuedOn.isAfter(asOf)))
        .toList()
      ..sort((a, b) => a.valuedOn.compareTo(b.valuedOn));

    final qtyTracked = moves.any((e) => e.quantity != null);
    var contributed = 0, redeemed = 0, yPaid = 0, yReinvested = 0, cost = 0;
    var qty = Decimal.zero;

    for (final e in moves) {
      final v = e.amount.cents;
      switch (e.kind) {
        case EntryKind.investContribution:
          contributed += v;
          cost += v;
          if (e.quantity != null) qty += e.quantity!;
        case EntryKind.investRedemption:
          redeemed += v;
          if (qtyTracked && e.quantity != null && qty > Decimal.zero) {
            // Venda pelo preço médio: o custo sai na proporção da quantidade vendida.
            final q = e.quantity! > qty ? qty : e.quantity!;
            final fraction = (q / qty).toDecimal(scaleOnInfinitePrecision: 20);
            cost -= Money(cost).multiply(fraction).cents;
            qty -= q;
            if (qty == Decimal.zero) cost = 0;
          } else {
            cost = math.max(0, cost - v);
          }
        case EntryKind.investYield:
          if (e.accountId != null) {
            yPaid += v;
          } else {
            yReinvested += v;
          }
        default:
          break;
      }
    }

    Decimal? averagePrice;
    if (qtyTracked && qty > Decimal.zero) {
      averagePrice = (Money(cost).toDecimal() / qty).toDecimal(scaleOnInfinitePrecision: 10);
    }

    final last = vals.isEmpty ? null : vals.last;
    int current;
    if (last != null) {
      // Movimentações no mesmo dia da avaliação já estão nela.
      var c = last.marketValue.cents;
      for (final e in moves) {
        if (!e.occurredOn.isAfter(last.valuedOn)) continue;
        switch (e.kind) {
          case EntryKind.investContribution:
            c += e.amount.cents;
          case EntryKind.investRedemption:
            c -= e.amount.cents;
          case EntryKind.investYield:
            if (e.accountId == null) c += e.amount.cents;
          default:
            break;
        }
      }
      current = math.max(0, c);
    } else {
      current = cost + yReinvested;
    }

    return InvestmentPosition(
      investment: investment,
      contributed: Money(contributed),
      redeemed: Money(redeemed),
      yieldsPaidOut: Money(yPaid),
      yieldsReinvested: Money(yReinvested),
      costBasis: Money(cost),
      currentValue: Money(current),
      hasValuation: last != null,
      quantity: qtyTracked ? qty : null,
      averagePrice: averagePrice,
      lastValuationOn: last?.valuedOn,
    );
  }

  static List<InvestmentPosition> positions(
    Iterable<Investment> investments,
    Iterable<LedgerEntry> entries,
    Iterable<InvestmentValuation> valuations, {
    DateTime? asOf,
  }) =>
      [for (final i in investments) position(i, entries, valuations, asOf: asOf)];

  /// Distribuição da carteira por tipo (só posições com valor).
  static Map<InvestmentType, Money> allocation(Iterable<InvestmentPosition> positions) {
    final cents = <InvestmentType, int>{};
    for (final p in positions) {
      if (!p.currentValue.isPositive) continue;
      cents[p.investment.type] = (cents[p.investment.type] ?? 0) + p.currentValue.cents;
    }
    return cents.map((k, v) => MapEntry(k, Money(v)));
  }

  static Money totalValue(Iterable<InvestmentPosition> positions) =>
      Money.sum(positions.map((p) => p.currentValue));

  static Money totalCost(Iterable<InvestmentPosition> positions) =>
      Money.sum(positions.map((p) => p.costBasis));
}
