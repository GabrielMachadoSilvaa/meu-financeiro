import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../models/entities.dart';
import '../models/enums.dart';
import '../models/ledger_entry.dart';

/// Ciclo de faturamento de um cartão (fechamento e vencimento).
///
/// Regras:
///  * Dias 29–31 são ajustados ao último dia de meses mais curtos.
///  * Compra feita **antes** do fechamento entra na fatura que fecha naquele mês;
///    compra feita **no dia do fechamento ou depois** entra na fatura seguinte.
///  * Se o dia de vencimento é maior que o de fechamento, a fatura vence no mesmo
///    mês em que fecha; caso contrário, vence no mês seguinte.
///  * Cada fatura é identificada pela data de vencimento.
class CardBilling {
  const CardBilling({required this.closingDay, required this.dueDay})
      : assert(closingDay >= 1 && closingDay <= 31),
        assert(dueDay >= 1 && dueDay <= 31);

  factory CardBilling.of(CreditCard card) =>
      CardBilling(closingDay: card.closingDay, dueDay: card.dueDay);

  final int closingDay;
  final int dueDay;

  bool get _dueInClosingMonth => dueDay > closingDay;

  /// Melhor dia de compra (maior prazo até o pagamento).
  int get bestPurchaseDay => closingDay;

  /// Data de fechamento da fatura que fecha em [year]/[month].
  DateTime closingDateIn(int year, int month) => clampedDate(year, month, closingDay);

  /// Vencimento da fatura que fecha em [closing].
  DateTime dueDateForClosing(DateTime closing) => _dueInClosingMonth
      ? clampedDate(closing.year, closing.month, dueDay)
      : clampedDate(closing.year, closing.month + 1, dueDay);

  /// Fechamento da fatura que vence em [dueOn].
  DateTime closingForInvoiceDue(DateTime dueOn) => _dueInClosingMonth
      ? closingDateIn(dueOn.year, dueOn.month)
      : closingDateIn(dueOn.year, dueOn.month - 1);

  /// Fechamento anterior (início do período de compras da fatura).
  DateTime previousClosing(DateTime closing) => closingDateIn(closing.year, closing.month - 1);

  /// Fechamento da fatura em que entra uma compra feita em [purchasedOn].
  DateTime closingForPurchase(DateTime purchasedOn) {
    final p = dateOf(purchasedOn);
    final thisMonth = closingDateIn(p.year, p.month);
    return p.isBefore(thisMonth) ? thisMonth : closingDateIn(p.year, p.month + 1);
  }

  /// Vencimento da fatura em que entra a parcela [installmentIndex] (0 = primeira).
  DateTime invoiceDueForPurchase(DateTime purchasedOn, {int installmentIndex = 0}) {
    final first = closingForPurchase(purchasedOn);
    final closing = closingDateIn(first.year, first.month + installmentIndex);
    return dueDateForClosing(closing);
  }

  /// Vencimento da fatura que está aberta (recebendo compras) em [today].
  DateTime openInvoiceDue(DateTime today) => invoiceDueForPurchase(today);
}

enum InvoiceStatus {
  future('Futura'),
  open('Aberta'),
  closed('Fechada'),
  paid('Paga'),
  overdue('Vencida');

  const InvoiceStatus(this.label);
  final String label;
}

/// Fatura de um cartão: compras (despesas) e pagamentos (liquidação).
class Invoice {
  Invoice({
    required this.cardId,
    required this.dueOn,
    required this.closingOn,
    required this.periodStart,
    required this.purchases,
    required this.payments,
  });

  final String cardId;
  final DateTime dueOn;
  final DateTime closingOn;

  /// Primeiro dia em que compras entram nesta fatura (= fechamento anterior).
  final DateTime periodStart;
  final List<LedgerEntry> purchases;
  final List<LedgerEntry> payments;

  Money get total => Money.sum(purchases.map((e) => e.amount));
  Money get paid => Money.sum(payments.map((e) => e.amount));

  /// Quanto falta pagar (negativo = pago a mais, vira crédito).
  Money get remaining => total - paid;

  InvoiceStatus statusOn(DateTime today) {
    final t = dateOf(today);
    if (t.isBefore(periodStart)) return InvoiceStatus.future;
    if (t.isBefore(closingOn)) return InvoiceStatus.open;
    if (remaining.cents <= 0) return InvoiceStatus.paid;
    if (t.isAfter(dueOn)) return InvoiceStatus.overdue;
    return InvoiceStatus.closed;
  }
}

/// Cálculos de cartão de crédito.
///
/// A compra é a despesa; o pagamento da fatura (`card_payment`) só liquida a
/// dívida — reduz o saldo bancário e o limite utilizado, mas não é despesa.
class CardService {
  const CardService._();

  static bool _isPurchaseOf(LedgerEntry e, String cardId) =>
      e.kind == EntryKind.expense && e.cardId == cardId;

  static bool _isPaymentOf(LedgerEntry e, String cardId) =>
      e.kind == EntryKind.cardPayment && e.cardId == cardId;

  /// Limite utilizado = todas as compras (inclusive parcelas futuras) − pagamentos.
  /// Negativo significa crédito a favor (pagou a mais).
  static Money usedLimit(String cardId, Iterable<LedgerEntry> entries) {
    var cents = 0;
    for (final e in entries) {
      if (_isPurchaseOf(e, cardId)) cents += e.amount.cents;
      if (_isPaymentOf(e, cardId)) cents -= e.amount.cents;
    }
    return Money(cents);
  }

  static Money availableLimit(CreditCard card, Iterable<LedgerEntry> entries) {
    final used = usedLimit(card.id, entries);
    return card.limit - (used.isNegative ? Money.zero : used);
  }

  /// Fatura com vencimento [dueOn] (existe mesmo sem lançamentos).
  static Invoice invoiceFor(CreditCard card, DateTime dueOn, Iterable<LedgerEntry> entries) {
    final billing = CardBilling.of(card);
    final closing = billing.closingForInvoiceDue(dueOn);
    final purchases = <LedgerEntry>[];
    final payments = <LedgerEntry>[];
    for (final e in entries) {
      if (e.invoiceDueOn != dueOn) continue;
      if (_isPurchaseOf(e, card.id)) purchases.add(e);
      if (_isPaymentOf(e, card.id)) payments.add(e);
    }
    purchases.sort((a, b) => a.occurredOn.compareTo(b.occurredOn));
    payments.sort((a, b) => a.occurredOn.compareTo(b.occurredOn));
    return Invoice(
      cardId: card.id,
      dueOn: dueOn,
      closingOn: closing,
      periodStart: billing.previousClosing(closing),
      purchases: purchases,
      payments: payments,
    );
  }

  /// Todas as faturas que têm compras ou pagamentos, em ordem de vencimento.
  static List<Invoice> invoices(CreditCard card, Iterable<LedgerEntry> entries) {
    final dues = <DateTime>{};
    for (final e in entries) {
      if ((_isPurchaseOf(e, card.id) || _isPaymentOf(e, card.id)) && e.invoiceDueOn != null) {
        dues.add(e.invoiceDueOn!);
      }
    }
    final sorted = dues.toList()..sort();
    return [for (final d in sorted) invoiceFor(card, d, entries)];
  }

  /// Fatura aberta hoje (recebendo compras).
  static Invoice openInvoice(CreditCard card, Iterable<LedgerEntry> entries, DateTime today) =>
      invoiceFor(card, CardBilling.of(card).openInvoiceDue(today), entries);

  /// Faturas fechadas ou vencidas com saldo a pagar.
  static List<Invoice> unpaidClosedInvoices(
    CreditCard card,
    Iterable<LedgerEntry> entries,
    DateTime today,
  ) =>
      invoices(card, entries).where((inv) {
        final s = inv.statusOn(today);
        return s == InvoiceStatus.closed || s == InvoiceStatus.overdue;
      }).toList();

  /// Valor a pagar agora: faturas fechadas/vencidas em aberto, ou a fatura aberta atual.
  static Money currentBill(CreditCard card, Iterable<LedgerEntry> entries, DateTime today) {
    final closed = unpaidClosedInvoices(card, entries, today);
    if (closed.isNotEmpty) return Money.sum(closed.map((i) => i.remaining));
    final open = openInvoice(card, entries, today).remaining;
    return open.isNegative ? Money.zero : open;
  }

  /// Parcelas lançadas em faturas futuras (depois da fatura aberta).
  static List<LedgerEntry> futureInstallments(
    CreditCard card,
    Iterable<LedgerEntry> entries,
    DateTime today,
  ) {
    final openDue = CardBilling.of(card).openInvoiceDue(today);
    return entries
        .where((e) =>
            _isPurchaseOf(e, card.id) &&
            e.isInstallment &&
            e.invoiceDueOn != null &&
            e.invoiceDueOn!.isAfter(openDue))
        .toList()
      ..sort((a, b) => a.invoiceDueOn!.compareTo(b.invoiceDueOn!));
  }
}
