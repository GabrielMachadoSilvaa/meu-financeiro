import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../models/entities.dart';
import '../models/enums.dart';
import '../models/ledger_entry.dart';
import '../models/snapshot.dart';
import 'card_billing.dart';
import 'recurrence.dart';
import 'totals.dart';

/// Um compromisso a pagar ou a receber: lançamento pendente ou fatura de cartão.
class Commitment {
  const Commitment._({
    required this.dueOn,
    required this.amount,
    required this.state,
    required this.daysUntilDue,
    required this.isIncome,
    this.entry,
    this.invoice,
    this.card,
  });

  factory Commitment.fromEntry(LedgerEntry e, BillState state, int days) => Commitment._(
        dueOn: e.dueOn ?? e.occurredOn,
        amount: e.amount,
        state: state,
        daysUntilDue: days,
        isIncome: e.kind == EntryKind.income,
        entry: e,
      );

  factory Commitment.fromInvoice(Invoice inv, CreditCard card, BillState state, int days) => Commitment._(
        dueOn: inv.dueOn,
        amount: inv.remaining,
        state: state,
        daysUntilDue: days,
        isIncome: false,
        invoice: inv,
        card: card,
      );

  final DateTime dueOn;
  final Money amount;
  final BillState state;
  final int daysUntilDue;
  final bool isIncome;

  /// Preenchido para contas a pagar/receber comuns.
  final LedgerEntry? entry;

  /// Preenchidos para faturas de cartão fechadas e não quitadas.
  final Invoice? invoice;
  final CreditCard? card;

  bool get isInvoice => invoice != null;
  bool get needsAttention => state != BillState.upcoming;
}

BillState _stateFor(int days, int reminderDays) => days < 0
    ? BillState.overdue
    : days == 0
        ? BillState.dueToday
        : days <= reminderDays
            ? BillState.dueSoon
            : BillState.upcoming;

/// Contas a pagar: despesas pendentes + faturas fechadas/vencidas com saldo.
/// (A fatura ainda aberta não entra: o valor final só existe no fechamento.)
List<Commitment> payables(FinanceSnapshot s, {required DateTime today, required int reminderDays}) {
  final result = <Commitment>[];
  for (final e in s.entries) {
    if (!e.isPending || e.kind != EntryKind.expense) continue;
    final days = daysBetween(today, e.dueOn ?? e.occurredOn);
    result.add(Commitment.fromEntry(e, _stateFor(days, reminderDays), days));
  }
  for (final card in s.cards) {
    for (final inv in CardService.unpaidClosedInvoices(card, s.entries, today)) {
      final days = daysBetween(today, inv.dueOn);
      result.add(Commitment.fromInvoice(inv, card, _stateFor(days, reminderDays), days));
    }
  }
  result.sort((a, b) => a.dueOn.compareTo(b.dueOn));
  return result;
}

/// Contas a receber: receitas pendentes.
List<Commitment> receivables(FinanceSnapshot s, {required DateTime today, required int reminderDays}) {
  final result = <Commitment>[
    for (final e in s.entries)
      if (e.isPending && e.kind == EntryKind.income)
        Commitment.fromEntry(
          e,
          _stateFor(daysBetween(today, e.dueOn ?? e.occurredOn), reminderDays),
          daysBetween(today, e.dueOn ?? e.occurredOn),
        ),
  ]..sort((a, b) => a.dueOn.compareTo(b.dueOn));
  return result;
}

/// Quantos compromissos pedem atenção agora (atrasados, hoje ou próximos).
int attentionCount(FinanceSnapshot s, {required DateTime today, required int reminderDays}) =>
    payables(s, today: today, reminderDays: reminderDays).where((c) => c.needsAttention).length +
    receivables(s, today: today, reminderDays: reminderDays).where((c) => c.needsAttention).length;

/// Próxima data de uma recorrência a partir de hoje (null se já terminou).
DateTime? nextOccurrence(Recurrence r, DateTime today) {
  if (!r.isActive) return null;
  final dates = occurrenceDates(
    startOn: r.startOn,
    frequency: r.frequency,
    until: addMonths(today, 14),
    endOn: r.endOn,
    maxOccurrences: r.maxOccurrences,
  );
  for (final d in dates) {
    if (!d.isBefore(today)) return d;
  }
  return null;
}

/// Aplica a edição de uma regra recorrente às ocorrências **pendentes** de
/// hoje em diante. Ocorrências já pagas e as do passado não mudam.
List<LedgerEntry> pendingOccurrencesToUpdate(
  Recurrence edited,
  Iterable<LedgerEntry> entries,
  DateTime today,
) =>
    [
      for (final e in entries)
        if (e.recurrenceId == edited.id && e.isPending && !(e.dueOn ?? e.occurredOn).isBefore(today))
          LedgerEntry(
            id: e.id,
            kind: e.kind,
            status: e.status,
            description: edited.description,
            amount: edited.amount,
            occurredOn: e.occurredOn,
            dueOn: e.dueOn,
            paidOn: e.paidOn,
            accountId: edited.accountId,
            categoryId: edited.categoryId,
            paymentMethod: e.kind == EntryKind.expense ? edited.paymentMethod : null,
            incomeType: e.kind == EntryKind.income ? edited.incomeType : null,
            recurrenceId: e.recurrenceId,
            recurrenceSeq: e.recurrenceSeq,
            notes: edited.notes,
          ),
    ];
