import 'package:decimal/decimal.dart';

import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../models/entities.dart';
import '../models/enums.dart';
import '../models/ledger_entry.dart';
import 'installments.dart';

/// Dados de um formulário de receita/despesa, antes de virarem lançamentos.
class EntryDraft {
  const EntryDraft({
    required this.kind,
    required this.description,
    required this.amount,
    required this.categoryId,
    required this.date,
    this.paid = true,
    this.dueOn,
    this.accountId,
    this.card,
    this.paymentMethod,
    this.incomeType,
    this.installments = 1,
    this.notes,
  });

  /// Receita ou despesa.
  final CategoryKind kind;
  final String description;

  /// Valor total (para parcelas, o total da compra).
  final Money amount;
  final String categoryId;

  /// Data do fato: recebimento, compra ou emissão.
  final DateTime date;

  /// Já foi pago/recebido? (compras no cartão são sempre efetivadas.)
  final bool paid;

  /// Vencimento quando pendente; para parcelas em conta, vencimento da 1ª.
  final DateTime? dueOn;
  final String? accountId;

  /// Preenchido quando a despesa é no cartão de crédito.
  final CreditCard? card;
  final PaymentMethod? paymentMethod;
  final IncomeType? incomeType;
  final int installments;
  final String? notes;

  bool get isCard => card != null;
}

/// Converte o formulário nos lançamentos a gravar.
///
/// * Cartão: uma despesa por parcela, cada uma na sua fatura.
/// * Parcelado em conta (carnê/boleto): parcelas pendentes mês a mês.
/// * Demais: um único lançamento, pago ou pendente.
List<LedgerEntry> buildEntries(EntryDraft d, {required String Function() newId}) {
  final description = d.description.trim();
  final notes = (d.notes == null || d.notes!.trim().isEmpty) ? null : d.notes!.trim();
  final day = dateOf(d.date);

  if (d.card != null) {
    if (d.kind != CategoryKind.expense) {
      throw ArgumentError('Cartão de crédito só se aplica a despesas.');
    }
    return buildCardPurchase(
      card: d.card!,
      description: description,
      total: d.amount,
      purchasedOn: day,
      installments: d.installments,
      categoryId: d.categoryId,
      newId: newId,
      notes: notes,
    );
  }

  final kind = d.kind == CategoryKind.income ? EntryKind.income : EntryKind.expense;

  if (d.installments > 1) {
    return buildAccountInstallments(
      kind: kind,
      description: description,
      total: d.amount,
      occurredOn: day,
      firstDueOn: d.dueOn ?? day,
      installments: d.installments,
      categoryId: d.categoryId,
      newId: newId,
      accountId: d.accountId,
      paymentMethod: d.paymentMethod,
      notes: notes,
    );
  }

  return [
    LedgerEntry(
      id: newId(),
      kind: kind,
      status: d.paid ? EntryStatus.paid : EntryStatus.pending,
      description: description,
      amount: d.amount,
      occurredOn: day,
      dueOn: d.paid ? null : dateOf(d.dueOn ?? day),
      paidOn: d.paid ? day : null,
      accountId: d.accountId,
      categoryId: d.categoryId,
      paymentMethod: kind == EntryKind.expense ? d.paymentMethod : null,
      incomeType: kind == EntryKind.income ? d.incomeType : null,
      notes: notes,
    ),
  ];
}

/// Regra de recorrência a partir do formulário (as ocorrências são geradas
/// pela sincronização: até hoje no cartão, até o fim do mês seguinte em conta).
Recurrence buildRecurrence(
  EntryDraft d, {
  required String id,
  required Frequency frequency,
  DateTime? endOn,
  int? maxOccurrences,
  bool autoSettle = false,
}) {
  final notes = (d.notes == null || d.notes!.trim().isEmpty) ? null : d.notes!.trim();
  return Recurrence(
    id: id,
    kind: d.kind,
    description: d.description.trim(),
    amount: d.amount,
    categoryId: d.categoryId,
    frequency: frequency,
    startOn: dateOf(d.isCard ? d.date : (d.paid ? d.date : (d.dueOn ?? d.date))),
    accountId: d.isCard ? null : d.accountId,
    cardId: d.card?.id,
    paymentMethod: d.isCard ? PaymentMethod.credit : d.paymentMethod,
    incomeType: d.kind == CategoryKind.income ? d.incomeType : null,
    endOn: endOn,
    maxOccurrences: maxOccurrences,
    autoSettle: autoSettle,
    notes: notes,
  );
}

/// Pagamento (total ou parcial) de uma fatura de cartão.
///
/// Liquida a dívida: sai da conta pagadora e libera limite, mas **não** é
/// despesa — a despesa já foi contada em cada compra.
LedgerEntry buildCardPayment({
  required CreditCard card,
  required DateTime invoiceDueOn,
  required Money amount,
  required String accountId,
  required DateTime paidOn,
  required String Function() newId,
  String? notes,
}) {
  final day = dateOf(paidOn);
  return LedgerEntry(
    id: newId(),
    kind: EntryKind.cardPayment,
    status: EntryStatus.paid,
    description: 'Pagamento da fatura ${card.name} (venc. ${formatDateBr(invoiceDueOn)})',
    amount: amount,
    occurredOn: day,
    paidOn: day,
    accountId: accountId,
    cardId: card.id,
    invoiceDueOn: invoiceDueOn,
    paymentMethod: PaymentMethod.other,
    notes: (notes == null || notes.trim().isEmpty) ? null : notes.trim(),
  );
}

/// Movimentação de investimento: aporte, resgate ou rendimento.
///
/// Com [accountId], o dinheiro sai/entra da conta (aporte é transferência para
/// o investimento, não despesa). Sem conta: posição anterior ao app ou
/// rendimento reinvestido.
LedgerEntry buildInvestmentMovement({
  required EntryKind kind,
  required Investment investment,
  required Money amount,
  required DateTime date,
  required String Function() newId,
  String? accountId,
  Decimal? quantity,
  String? notes,
  String? id,
}) {
  if (!kind.isInvestment) throw ArgumentError.value(kind, 'kind', 'não é movimentação de investimento');
  final day = dateOf(date);
  final verb = switch (kind) {
    EntryKind.investContribution => 'Aporte em',
    EntryKind.investRedemption => 'Resgate de',
    _ => 'Rendimento de',
  };
  final name = investment.name.length > 100 ? investment.name.substring(0, 100) : investment.name;
  return LedgerEntry(
    id: id ?? newId(),
    kind: kind,
    status: EntryStatus.paid,
    description: '$verb $name',
    amount: amount,
    occurredOn: day,
    paidOn: day,
    accountId: accountId,
    investmentId: investment.id,
    quantity: kind == EntryKind.investYield ? null : quantity,
    paymentMethod: accountId == null ? null : PaymentMethod.transfer,
    notes: (notes == null || notes.trim().isEmpty) ? null : notes.trim(),
  );
}

/// Marca um lançamento pendente como pago/recebido.
LedgerEntry settle(LedgerEntry e, {required DateTime paidOn, required String accountId}) => e.copyWith(
      status: EntryStatus.paid,
      paidOn: () => dateOf(paidOn),
      accountId: () => accountId,
    );
