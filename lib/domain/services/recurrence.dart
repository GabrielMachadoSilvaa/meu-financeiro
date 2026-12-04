import '../../core/dates/dates.dart';
import '../models/entities.dart';
import '../models/enums.dart';
import '../models/ledger_entry.dart';
import 'card_billing.dart';

/// Datas das ocorrências de uma recorrência até [until] (inclusive).
///
/// Mensal/bimestral/…: mantém o dia de [startOn], ajustado ao último dia em
/// meses mais curtos (dia 31 → 30/28), sem "escorregar" nos meses seguintes.
List<DateTime> occurrenceDates({
  required DateTime startOn,
  required Frequency frequency,
  required DateTime until,
  DateTime? endOn,
  int? maxOccurrences,
}) {
  final start = dateOf(startOn);
  final result = <DateTime>[];
  for (var i = 0; i < 5000; i++) {
    if (maxOccurrences != null && i >= maxOccurrences) break;
    final d = frequency == Frequency.weekly
        ? start.add(Duration(days: 7 * i))
        : addMonths(start, i * frequency.months, anchorDay: start.day);
    if (d.isAfter(until)) break;
    if (endOn != null && d.isAfter(endOn)) break;
    result.add(d);
  }
  return result;
}

/// Lançamentos que ainda faltam gerar para uma recorrência.
///
///  * No cartão: só até [today] (assinatura não reserva limite antes de cobrar).
///  * Em conta: até [horizon], como pendentes — aparecem em "Contas a pagar".
///    Se [Recurrence.autoSettle] (débito automático) e a data já chegou,
///    a ocorrência nasce efetivada.
/// A numeração ([LedgerEntry.recurrenceSeq]) começa em 1 e torna a geração
/// idempotente: sequências já existentes em [existingSeqs] são puladas.
List<LedgerEntry> materializeRecurrence(
  Recurrence r, {
  required DateTime today,
  required DateTime horizon,
  required Set<int> existingSeqs,
  required String Function() newId,
  CreditCard? card,
}) {
  if (!r.isActive) return const [];
  if (r.cardId != null && card?.id != r.cardId) {
    throw ArgumentError('Recorrência no cartão exige o cartão correspondente.');
  }
  final until = card != null ? today : horizon;
  final dates = occurrenceDates(
    startOn: r.startOn,
    frequency: r.frequency,
    until: until,
    endOn: r.endOn,
    maxOccurrences: r.maxOccurrences,
  );
  final kind = r.kind == CategoryKind.income ? EntryKind.income : EntryKind.expense;
  final result = <LedgerEntry>[];
  for (var i = 0; i < dates.length; i++) {
    final seq = i + 1;
    if (seq <= r.generatedThrough || existingSeqs.contains(seq)) continue;
    final d = dates[i];
    if (card != null) {
      result.add(LedgerEntry(
        id: newId(),
        kind: EntryKind.expense,
        status: EntryStatus.paid,
        description: r.description,
        amount: r.amount,
        occurredOn: d,
        paidOn: d,
        cardId: card.id,
        invoiceDueOn: CardBilling.of(card).invoiceDueForPurchase(d),
        categoryId: r.categoryId,
        paymentMethod: PaymentMethod.credit,
        recurrenceId: r.id,
        recurrenceSeq: seq,
        notes: r.notes,
      ));
    } else {
      final settle = r.autoSettle && r.accountId != null && !d.isAfter(today);
      result.add(LedgerEntry(
        id: newId(),
        kind: kind,
        status: settle ? EntryStatus.paid : EntryStatus.pending,
        description: r.description,
        amount: r.amount,
        occurredOn: d,
        dueOn: d,
        paidOn: settle ? d : null,
        accountId: r.accountId,
        categoryId: r.categoryId,
        paymentMethod: r.paymentMethod,
        incomeType: kind == EntryKind.income ? r.incomeType : null,
        recurrenceId: r.id,
        recurrenceSeq: seq,
        notes: r.notes,
      ));
    }
  }
  return result;
}

/// Ocorrências pendentes de débito automático cujo vencimento já chegou:
/// devem ser marcadas como pagas na data de vencimento.
List<LedgerEntry> dueAutoSettlements(
  Iterable<Recurrence> recurrences,
  Iterable<LedgerEntry> entries,
  DateTime today,
) {
  final auto = {
    for (final r in recurrences)
      if (r.isActive && r.autoSettle && r.accountId != null) r.id: r,
  };
  return [
    for (final e in entries)
      if (e.isPending &&
          e.recurrenceId != null &&
          auto.containsKey(e.recurrenceId) &&
          e.dueOn != null &&
          !e.dueOn!.isAfter(today))
        e.copyWith(
          status: EntryStatus.paid,
          paidOn: () => e.dueOn,
          accountId: () => e.accountId ?? auto[e.recurrenceId]!.accountId,
        ),
  ];
}
