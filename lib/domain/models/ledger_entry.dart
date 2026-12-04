import 'package:decimal/decimal.dart';
import 'package:meta/meta.dart';

import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import 'enums.dart';

/// Uma linha do razão único (`public.transactions`).
///
/// Regras por [kind] (as mesmas do CHECK `tx_kind_rules` no banco) são
/// verificadas por [validate] antes de salvar.
@immutable
class LedgerEntry {
  const LedgerEntry({
    required this.id,
    required this.kind,
    required this.status,
    required this.description,
    required this.amount,
    required this.occurredOn,
    this.dueOn,
    this.paidOn,
    this.accountId,
    this.toAccountId,
    this.cardId,
    this.invoiceDueOn,
    this.categoryId,
    this.investmentId,
    this.quantity,
    this.paymentMethod,
    this.incomeType,
    this.installmentGroupId,
    this.installmentNumber,
    this.installmentCount,
    this.recurrenceId,
    this.recurrenceSeq,
    this.notes,
  });

  final String id;
  final EntryKind kind;
  final EntryStatus status;
  final String description;

  /// Sempre positivo; o sinal vem do [kind].
  final Money amount;

  /// Data do fato (compra, recebimento, transferência).
  final DateTime occurredOn;

  /// Vencimento (contas a pagar/receber).
  final DateTime? dueOn;

  /// Data em que foi efetivado; obrigatória quando [status] é pago.
  final DateTime? paidOn;

  final String? accountId;
  final String? toAccountId;
  final String? cardId;

  /// Vencimento da fatura do cartão em que esta compra/pagamento entra.
  final DateTime? invoiceDueOn;
  final String? categoryId;
  final String? investmentId;
  final Decimal? quantity;
  final PaymentMethod? paymentMethod;
  final IncomeType? incomeType;
  final String? installmentGroupId;
  final int? installmentNumber;
  final int? installmentCount;
  final String? recurrenceId;
  final int? recurrenceSeq;
  final String? notes;

  bool get isPaid => status == EntryStatus.paid;
  bool get isPending => status == EntryStatus.pending;
  bool get isCardExpense => kind == EntryKind.expense && cardId != null;
  bool get isInstallment => installmentGroupId != null;

  /// Data de competência — espelha a coluna gerada `competence_on` do banco.
  DateTime get competenceOn => invoiceDueOn ?? dueOn ?? occurredOn;

  /// Conta como receita nos relatórios (inclui rendimentos de investimentos).
  bool get countsAsIncome => kind == EntryKind.income || kind == EntryKind.investYield;

  /// Conta como despesa nos relatórios (inclui compras no cartão; nunca o pagamento da fatura).
  bool get countsAsExpense => kind == EntryKind.expense;

  /// Lista de problemas que impediriam gravar o lançamento (vazia = válido).
  List<String> validate() {
    final errors = <String>[];
    if (description.trim().isEmpty) errors.add('Informe a descrição.');
    if (description.trim().length > 120) errors.add('Descrição com mais de 120 caracteres.');
    if (!amount.isPositive) errors.add('O valor deve ser maior que zero.');
    if (isPaid && paidOn == null) errors.add('Informe a data de pagamento.');
    if (isPending && paidOn != null) errors.add('Lançamento pendente não tem data de pagamento.');
    if (incomeType != null && kind != EntryKind.income) {
      errors.add('Tipo de receita só se aplica a receitas.');
    }
    if (quantity != null &&
        kind != EntryKind.investContribution &&
        kind != EntryKind.investRedemption) {
      errors.add('Quantidade só se aplica a aportes e resgates.');
    }
    if (quantity != null && quantity! <= Decimal.zero) {
      errors.add('A quantidade deve ser maior que zero.');
    }
    if (installmentGroupId != null) {
      final n = installmentNumber, c = installmentCount;
      if (n == null || c == null || c < 2 || c > 120 || n < 1 || n > c) {
        errors.add('Parcelamento inválido.');
      }
    }

    switch (kind) {
      case EntryKind.income:
        if (categoryId == null) errors.add('Escolha uma categoria.');
        if (cardId != null || toAccountId != null || investmentId != null || invoiceDueOn != null) {
          errors.add('Receita não usa cartão, conta de destino de transferência nem investimento.');
        }
        if (isPaid && accountId == null) errors.add('Escolha a conta de destino.');
      case EntryKind.expense:
        if (categoryId == null) errors.add('Escolha uma categoria.');
        if (toAccountId != null || investmentId != null) {
          errors.add('Despesa não usa conta de destino nem investimento.');
        }
        if (cardId != null) {
          if (accountId != null) errors.add('Compra no cartão não sai de conta bancária.');
          if (invoiceDueOn == null) errors.add('Compra no cartão precisa da fatura.');
          if (!isPaid) errors.add('Compra no cartão é sempre efetivada.');
        } else {
          if (invoiceDueOn != null) errors.add('Fatura só se aplica a compras no cartão.');
          if (isPaid && accountId == null) errors.add('Escolha a conta utilizada.');
        }
      case EntryKind.transfer:
        if (accountId == null || toAccountId == null) {
          errors.add('Escolha as contas de origem e destino.');
        } else if (accountId == toAccountId) {
          errors.add('Origem e destino devem ser contas diferentes.');
        }
        if (cardId != null || investmentId != null || categoryId != null || invoiceDueOn != null) {
          errors.add('Transferência não usa cartão, categoria nem investimento.');
        }
      case EntryKind.cardPayment:
        if (accountId == null) errors.add('Escolha a conta que pagou a fatura.');
        if (cardId == null || invoiceDueOn == null) errors.add('Escolha o cartão e a fatura.');
        if (toAccountId != null || investmentId != null || categoryId != null) {
          errors.add('Pagamento de fatura não tem categoria nem investimento.');
        }
        if (!isPaid) errors.add('Pagamento de fatura é sempre efetivado.');
      case EntryKind.investContribution:
      case EntryKind.investRedemption:
      case EntryKind.investYield:
        if (investmentId == null) errors.add('Escolha o investimento.');
        if (cardId != null || toAccountId != null || invoiceDueOn != null || categoryId != null) {
          errors.add('Movimentação de investimento não usa cartão nem categoria.');
        }
        if (!isPaid) errors.add('Movimentação de investimento é sempre efetivada.');
    }
    return errors;
  }

  factory LedgerEntry.fromJson(Map<String, dynamic> json) => LedgerEntry(
        id: json['id'] as String,
        kind: enumFromDb(EntryKind.values, json['kind']),
        status: enumFromDb(EntryStatus.values, json['status']),
        description: json['description'] as String,
        amount: Money.fromJson(json['amount_cents']),
        occurredOn: parseDbDate(json['occurred_on'] as String),
        dueOn: parseDbDateOrNull(json['due_on']),
        paidOn: parseDbDateOrNull(json['paid_on']),
        accountId: json['account_id'] as String?,
        toAccountId: json['to_account_id'] as String?,
        cardId: json['card_id'] as String?,
        invoiceDueOn: parseDbDateOrNull(json['invoice_due_on']),
        categoryId: json['category_id'] as String?,
        investmentId: json['investment_id'] as String?,
        quantity: json['quantity'] == null ? null : Decimal.parse(json['quantity'].toString()),
        paymentMethod: enumFromDbOrNull(PaymentMethod.values, json['payment_method']),
        incomeType: enumFromDbOrNull(IncomeType.values, json['income_type']),
        installmentGroupId: json['installment_group_id'] as String?,
        installmentNumber: json['installment_number'] as int?,
        installmentCount: json['installment_count'] as int?,
        recurrenceId: json['recurrence_id'] as String?,
        recurrenceSeq: json['recurrence_seq'] as int?,
        notes: json['notes'] as String?,
      );

  /// Payload para insert/update (sem colunas geradas nem user_id, que vem do banco).
  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.db,
        'status': status.db,
        'description': description.trim(),
        'amount_cents': amount.cents,
        'occurred_on': toDbDate(occurredOn),
        'due_on': dueOn == null ? null : toDbDate(dueOn!),
        'paid_on': paidOn == null ? null : toDbDate(paidOn!),
        'account_id': accountId,
        'to_account_id': toAccountId,
        'card_id': cardId,
        'invoice_due_on': invoiceDueOn == null ? null : toDbDate(invoiceDueOn!),
        'category_id': categoryId,
        'investment_id': investmentId,
        // Enviado como texto para não perder precisão em JSON.
        'quantity': quantity?.toString(),
        'payment_method': paymentMethod?.db,
        'income_type': incomeType?.db,
        'installment_group_id': installmentGroupId,
        'installment_number': installmentNumber,
        'installment_count': installmentCount,
        'recurrence_id': recurrenceId,
        'recurrence_seq': recurrenceSeq,
        'notes': (notes == null || notes!.trim().isEmpty) ? null : notes!.trim(),
      };

  LedgerEntry copyWith({
    EntryStatus? status,
    String? description,
    Money? amount,
    DateTime? occurredOn,
    DateTime? Function()? dueOn,
    DateTime? Function()? paidOn,
    String? Function()? accountId,
    String? Function()? categoryId,
    DateTime? Function()? invoiceDueOn,
    PaymentMethod? Function()? paymentMethod,
    String? Function()? notes,
  }) =>
      LedgerEntry(
        id: id,
        kind: kind,
        status: status ?? this.status,
        description: description ?? this.description,
        amount: amount ?? this.amount,
        occurredOn: occurredOn ?? this.occurredOn,
        dueOn: dueOn != null ? dueOn() : this.dueOn,
        paidOn: paidOn != null ? paidOn() : this.paidOn,
        accountId: accountId != null ? accountId() : this.accountId,
        toAccountId: toAccountId,
        cardId: cardId,
        invoiceDueOn: invoiceDueOn != null ? invoiceDueOn() : this.invoiceDueOn,
        categoryId: categoryId != null ? categoryId() : this.categoryId,
        investmentId: investmentId,
        quantity: quantity,
        paymentMethod: paymentMethod != null ? paymentMethod() : this.paymentMethod,
        incomeType: incomeType,
        installmentGroupId: installmentGroupId,
        installmentNumber: installmentNumber,
        installmentCount: installmentCount,
        recurrenceId: recurrenceId,
        recurrenceSeq: recurrenceSeq,
        notes: notes != null ? notes() : this.notes,
      );

  /// Mesma linha, vinculada a uma recorrência (ocorrência número [seq]).
  LedgerEntry withRecurrence(String recurrenceId, int seq) => LedgerEntry(
        id: id,
        kind: kind,
        status: status,
        description: description,
        amount: amount,
        occurredOn: occurredOn,
        dueOn: dueOn,
        paidOn: paidOn,
        accountId: accountId,
        toAccountId: toAccountId,
        cardId: cardId,
        invoiceDueOn: invoiceDueOn,
        categoryId: categoryId,
        investmentId: investmentId,
        quantity: quantity,
        paymentMethod: paymentMethod,
        incomeType: incomeType,
        recurrenceId: recurrenceId,
        recurrenceSeq: seq,
        notes: notes,
      );

  @override
  bool operator ==(Object other) =>
      other is LedgerEntry && other.id == id && _sameJson(other);

  bool _sameJson(LedgerEntry other) => toJson().toString() == other.toJson().toString();

  @override
  int get hashCode => id.hashCode;
}
