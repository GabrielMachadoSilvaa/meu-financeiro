import 'package:flutter_test/flutter_test.dart';
import 'package:meu_financeiro/core/dates/dates.dart';
import 'package:meu_financeiro/domain/models/entities.dart';
import 'package:meu_financeiro/domain/models/enums.dart';
import 'package:meu_financeiro/domain/services/recurrence.dart';

import 'helpers.dart';

Recurrence rec({
  Frequency frequency = Frequency.monthly,
  DateTime? start,
  String? accountId = 'A',
  String? cardId,
  bool autoSettle = false,
  int? max,
  DateTime? end,
}) =>
    Recurrence(
      id: 'R1',
      kind: CategoryKind.expense,
      description: 'Aluguel',
      amount: brl('1.500,00'),
      categoryId: 'cat-moradia',
      frequency: frequency,
      startOn: start ?? date(2026, 1, 31),
      accountId: cardId == null ? accountId : null,
      cardId: cardId,
      autoSettle: autoSettle,
      maxOccurrences: max,
      endOn: end,
    );

void main() {
  group('Datas de ocorrência', () {
    test('mensal no dia 31 ajusta ao fim do mês sem escorregar', () {
      final d = occurrenceDates(
        startOn: date(2026, 1, 31),
        frequency: Frequency.monthly,
        until: date(2026, 5, 31),
      );
      expect(d, [date(2026, 1, 31), date(2026, 2, 28), date(2026, 3, 31), date(2026, 4, 30), date(2026, 5, 31)]);
    });

    test('semanal, anual, limite de ocorrências e data final', () {
      expect(
        occurrenceDates(startOn: date(2026, 12, 1), frequency: Frequency.weekly, until: date(2026, 12, 22)),
        [date(2026, 12, 1), date(2026, 12, 8), date(2026, 12, 15), date(2026, 12, 22)],
      );
      expect(
        occurrenceDates(startOn: date(2028, 2, 29), frequency: Frequency.yearly, until: date(2030, 12, 31)),
        [date(2028, 2, 29), date(2029, 2, 28), date(2030, 2, 28)],
      );
      expect(
        occurrenceDates(
            startOn: date(2026, 1, 10), frequency: Frequency.monthly, until: date(2030, 1, 1), maxOccurrences: 3),
        hasLength(3),
      );
      expect(
        occurrenceDates(
            startOn: date(2026, 1, 10), frequency: Frequency.quarterly, until: date(2030, 1, 1), endOn: date(2026, 7, 10)),
        [date(2026, 1, 10), date(2026, 4, 10), date(2026, 7, 10)],
      );
    });
  });

  group('Geração de lançamentos recorrentes', () {
    test('conta a pagar gera pendentes até o horizonte e é idempotente', () {
      final first = materializeRecurrence(
        rec(start: date(2026, 11, 10)),
        today: date(2026, 12, 3),
        horizon: date(2027, 1, 31),
        existingSeqs: const {},
        newId: newTestId,
      );
      expect(first.map((e) => e.dueOn), [date(2026, 11, 10), date(2026, 12, 10), date(2027, 1, 10)]);
      expect(first.every((e) => e.isPending), isTrue);
      expect(first.every((e) => e.validate().isEmpty), isTrue);

      final again = materializeRecurrence(
        rec(start: date(2026, 11, 10)),
        today: date(2026, 12, 3),
        horizon: date(2027, 1, 31),
        existingSeqs: first.map((e) => e.recurrenceSeq!).toSet(),
        newId: newTestId,
      );
      expect(again, isEmpty);
    });

    test('débito automático nasce pago quando a data já chegou', () {
      final entries = materializeRecurrence(
        rec(start: date(2026, 11, 10), autoSettle: true),
        today: date(2026, 12, 3),
        horizon: date(2026, 12, 31),
        existingSeqs: const {},
        newId: newTestId,
      );
      expect(entries.map((e) => e.status), [EntryStatus.paid, EntryStatus.pending]);
      expect(entries.first.paidOn, date(2026, 11, 10));

      final settle = dueAutoSettlements([rec(autoSettle: true)], entries, date(2026, 12, 10));
      expect(settle, hasLength(1));
      expect(settle.single.isPaid, isTrue);
      expect(settle.single.paidOn, date(2026, 12, 10));
      expect(settle.single.validate(), isEmpty);
    });

    test('assinatura no cartão só é lançada até hoje, na fatura certa', () {
      final c = card('C1', closing: 25, due: 5);
      final entries = materializeRecurrence(
        rec(cardId: 'C1', start: date(2026, 10, 15)),
        today: date(2026, 12, 3),
        horizon: date(2027, 6, 30),
        existingSeqs: const {},
        newId: newTestId,
        card: c,
      );
      expect(entries.map((e) => e.occurredOn), [date(2026, 10, 15), date(2026, 11, 15)]);
      expect(entries.map((e) => e.invoiceDueOn), [date(2026, 11, 5), date(2026, 12, 5)]);
      expect(entries.every((e) => e.validate().isEmpty), isTrue);
    });
  });
}
