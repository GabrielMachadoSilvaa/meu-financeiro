import 'package:meu_financeiro/core/dates/dates.dart';
import 'package:meu_financeiro/core/money/money.dart';
import 'package:meu_financeiro/domain/models/entities.dart';
import 'package:meu_financeiro/domain/models/enums.dart';
import 'package:meu_financeiro/domain/models/ledger_entry.dart';

/// Fábricas de dados de teste (valores sintéticos).
int _seq = 0;
String newTestId() => 'id-${++_seq}';

Money brl(String v) => Money.parse(v);

Account account(String id, {String initial = '0', DateTime? on, bool inTotals = true, bool archived = false}) =>
    Account(
      id: id,
      name: 'Conta $id',
      type: AccountType.checking,
      initialBalance: brl(initial),
      initialBalanceOn: on ?? date(2026, 1, 1),
      includeInTotals: inTotals,
      isArchived: archived,
    );

CreditCard card(String id, {int closing = 25, int due = 5, String limit = '5.000,00'}) => CreditCard(
      id: id,
      name: 'Cartão $id',
      limit: brl(limit),
      closingDay: closing,
      dueDay: due,
    );

LedgerEntry income(String value, DateTime on, {String account = 'A', bool paid = true, String category = 'cat-sal'}) =>
    LedgerEntry(
      id: newTestId(),
      kind: EntryKind.income,
      status: paid ? EntryStatus.paid : EntryStatus.pending,
      description: 'Receita',
      amount: brl(value),
      occurredOn: on,
      dueOn: paid ? null : on,
      paidOn: paid ? on : null,
      accountId: account,
      categoryId: category,
    );

LedgerEntry expense(String value, DateTime on, {String? account = 'A', bool paid = true, String category = 'cat-ali'}) =>
    LedgerEntry(
      id: newTestId(),
      kind: EntryKind.expense,
      status: paid ? EntryStatus.paid : EntryStatus.pending,
      description: 'Despesa',
      amount: brl(value),
      occurredOn: on,
      dueOn: paid ? null : on,
      paidOn: paid ? on : null,
      accountId: account,
      categoryId: category,
    );

LedgerEntry transfer(String value, DateTime on, String from, String to) => LedgerEntry(
      id: newTestId(),
      kind: EntryKind.transfer,
      status: EntryStatus.paid,
      description: 'Transferência',
      amount: brl(value),
      occurredOn: on,
      paidOn: on,
      accountId: from,
      toAccountId: to,
    );

LedgerEntry cardPayment(String value, DateTime on, {required String cardId, required DateTime invoiceDue, String account = 'A'}) =>
    LedgerEntry(
      id: newTestId(),
      kind: EntryKind.cardPayment,
      status: EntryStatus.paid,
      description: 'Pagamento de fatura',
      amount: brl(value),
      occurredOn: on,
      paidOn: on,
      accountId: account,
      cardId: cardId,
      invoiceDueOn: invoiceDue,
    );

LedgerEntry invest(EntryKind kind, String value, DateTime on, {String? account = 'A', String investment = 'inv-1'}) =>
    LedgerEntry(
      id: newTestId(),
      kind: kind,
      status: EntryStatus.paid,
      description: kind.label,
      amount: brl(value),
      occurredOn: on,
      paidOn: on,
      accountId: account,
      investmentId: investment,
    );
