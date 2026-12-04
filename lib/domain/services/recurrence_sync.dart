import 'dart:math' as math;

import '../../core/dates/dates.dart';
import '../models/entities.dart';
import '../models/ledger_entry.dart';
import '../models/snapshot.dart';
import 'recurrence.dart';

/// O que precisa ser gravado para manter as recorrências em dia.
class RecurrenceSyncPlan {
  const RecurrenceSyncPlan({
    required this.inserts,
    required this.settlements,
    required this.recurrences,
  });

  /// Novas ocorrências a criar.
  final List<LedgerEntry> inserts;

  /// Débitos automáticos que venceram e passam a "pago".
  final List<LedgerEntry> settlements;

  /// Recorrências com `generatedThrough` avançado.
  final List<Recurrence> recurrences;

  bool get isEmpty => inserts.isEmpty && settlements.isEmpty && recurrences.isEmpty;
}

/// Horizonte de geração: até o fim do mês seguinte, para que as contas do
/// próximo mês já apareçam em "Contas a pagar".
DateTime recurrenceHorizon(DateTime today) => monthEnd(addMonths(monthStart(today), 1, anchorDay: 1));

RecurrenceSyncPlan planRecurrenceSync(
  FinanceSnapshot s, {
  required DateTime today,
  required String Function() newId,
}) {
  final horizon = recurrenceHorizon(today);
  final inserts = <LedgerEntry>[];
  final updated = <Recurrence>[];

  for (final r in s.recurrences.where((r) => r.isActive)) {
    final card = r.cardId == null ? null : s.card(r.cardId);
    if (r.cardId != null && card == null) continue; // cartão removido: nada a gerar
    final existing = {
      for (final e in s.entries)
        if (e.recurrenceId == r.id && e.recurrenceSeq != null) e.recurrenceSeq!,
    };
    final generated = materializeRecurrence(
      r,
      today: today,
      horizon: horizon,
      existingSeqs: existing,
      newId: newId,
      card: card,
    );
    final maxExisting = existing.isEmpty ? 0 : existing.reduce(math.max);
    final maxNew = generated.isEmpty ? 0 : generated.map((e) => e.recurrenceSeq!).reduce(math.max);
    final through = math.max(r.generatedThrough, math.max(maxExisting, maxNew));
    inserts.addAll(generated);
    if (through != r.generatedThrough) updated.add(r.copyWith(generatedThrough: through));
  }

  return RecurrenceSyncPlan(
    inserts: inserts,
    settlements: dueAutoSettlements(s.recurrences, s.entries, today),
    recurrences: updated,
  );
}
