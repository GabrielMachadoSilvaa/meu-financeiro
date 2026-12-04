import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../models/entities.dart';
import '../models/enums.dart';
import '../models/ledger_entry.dart';
import 'card_billing.dart';

/// Gera os lançamentos de uma compra no cartão, à vista ou parcelada.
///
/// Cada parcela é uma despesa na fatura correspondente (competência = mês da
/// fatura). O valor total é dividido sem perder centavos: a diferença fica na
/// primeira parcela.
List<LedgerEntry> buildCardPurchase({
  required CreditCard card,
  required String description,
  required Money total,
  required DateTime purchasedOn,
  required int installments,
  required String categoryId,
  required String Function() newId,
  String? notes,
}) {
  if (installments < 1 || installments > 120) {
    throw ArgumentError.value(installments, 'installments', 'deve estar entre 1 e 120');
  }
  if (!total.isPositive) {
    throw ArgumentError.value(total, 'total', 'deve ser positivo');
  }
  final billing = CardBilling.of(card);
  final amounts = total.split(installments);
  final day = dateOf(purchasedOn);
  final groupId = installments > 1 ? newId() : null;

  return [
    for (var i = 0; i < installments; i++)
      LedgerEntry(
        id: newId(),
        kind: EntryKind.expense,
        status: EntryStatus.paid,
        description: description,
        amount: amounts[i],
        occurredOn: day,
        paidOn: day,
        cardId: card.id,
        invoiceDueOn: billing.invoiceDueForPurchase(day, installmentIndex: i),
        categoryId: categoryId,
        paymentMethod: PaymentMethod.credit,
        installmentGroupId: groupId,
        installmentNumber: groupId == null ? null : i + 1,
        installmentCount: groupId == null ? null : installments,
        notes: notes,
      ),
  ];
}

/// Gera parcelas a pagar/receber em conta (ex.: carnê, boleto parcelado).
///
/// As parcelas vencem mês a mês a partir de [firstDueOn], mantendo o dia
/// (ajustado ao fim do mês quando preciso) e ficam pendentes.
List<LedgerEntry> buildAccountInstallments({
  required EntryKind kind,
  required String description,
  required Money total,
  required DateTime occurredOn,
  required DateTime firstDueOn,
  required int installments,
  required String categoryId,
  required String Function() newId,
  String? accountId,
  PaymentMethod? paymentMethod,
  String? notes,
}) {
  if (kind != EntryKind.expense && kind != EntryKind.income) {
    throw ArgumentError.value(kind, 'kind', 'apenas receita ou despesa');
  }
  if (installments < 2 || installments > 120) {
    throw ArgumentError.value(installments, 'installments', 'deve estar entre 2 e 120');
  }
  final amounts = total.split(installments);
  final groupId = newId();
  final first = dateOf(firstDueOn);
  return [
    for (var i = 0; i < installments; i++)
      LedgerEntry(
        id: newId(),
        kind: kind,
        status: EntryStatus.pending,
        description: description,
        amount: amounts[i],
        occurredOn: dateOf(occurredOn),
        dueOn: addMonths(first, i, anchorDay: first.day),
        accountId: accountId,
        categoryId: categoryId,
        paymentMethod: paymentMethod,
        installmentGroupId: groupId,
        installmentNumber: i + 1,
        installmentCount: installments,
        notes: notes,
      ),
  ];
}
