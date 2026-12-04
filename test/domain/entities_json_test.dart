import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meu_financeiro/core/dates/dates.dart';
import 'package:meu_financeiro/core/money/money.dart';
import 'package:meu_financeiro/domain/models/entities.dart';
import 'package:meu_financeiro/domain/models/enums.dart';
import 'package:meu_financeiro/domain/models/ledger_entry.dart';

/// Colunas de cada tabela, lidas das próprias migrações SQL do projeto.
Map<String, Set<String>> _schema() {
  final columns = <String, Set<String>>{};
  final colLine = RegExp(r'^\s*([a-z_]+)\s+(uuid|text|bigint|date|boolean|smallint|integer|numeric|timestamptz)\b');
  for (final f in Directory('supabase/migrations').listSync().whereType<File>().where((f) => f.path.endsWith('.sql'))) {
    final sql = f.readAsStringSync();
    for (final m in RegExp(r'create table public\.(\w+) \((.*?)\n\);', dotAll: true).allMatches(sql)) {
      columns[m.group(1)!] = {
        for (final line in m.group(2)!.split('\n'))
          if (colLine.firstMatch(line) case final c?) c.group(1)!,
      };
    }
    for (final m in RegExp(r'alter table public\.(\w+)\s+add column if not exists ([a-z_]+)').allMatches(sql)) {
      columns[m.group(1)]!.add(m.group(2)!);
    }
  }
  return columns;
}

/// Uma amostra de cada cadastro, com todos os campos opcionais preenchidos.
final _samples = <String, (Map<String, dynamic> Function(), Map<String, dynamic> Function(Map<String, dynamic>))>{
  'accounts': (
    () => Account(
          id: 'a1',
          name: '  Conta Corrente  ',
          type: AccountType.savings,
          institution: 'Banco',
          initialBalance: const Money(123456),
          initialBalanceOn: date(2026, 1, 31),
          color: '#112233',
          includeInTotals: false,
          isArchived: true,
          sortOrder: 3,
          notes: 'obs',
        ).toJson(),
    (j) => Account.fromJson(j).toJson(),
  ),
  'credit_cards': (
    () => const CreditCard(
          id: 'c1',
          name: 'Cartão',
          institution: 'Banco',
          limit: Money(500000),
          closingDay: 29,
          dueDay: 8,
          paymentAccountId: 'a1',
          color: '#445566',
          isArchived: true,
          notes: 'obs',
        ).toJson(),
    (j) => CreditCard.fromJson(j).toJson(),
  ),
  'categories': (
    () => const Category(id: 'k1', kind: CategoryKind.income, name: 'Bônus', icon: 'star', color: '#000000', isArchived: true, sortOrder: 7)
        .toJson(),
    (j) => Category.fromJson(j).toJson(),
  ),
  'recurrences': (
    () => Recurrence(
          id: 'r1',
          kind: CategoryKind.expense,
          description: 'Academia',
          amount: const Money(9990),
          categoryId: 'k1',
          frequency: Frequency.quarterly,
          startOn: date(2026, 2, 28),
          accountId: 'a1',
          cardId: 'c1',
          paymentMethod: PaymentMethod.autoDebit,
          incomeType: IncomeType.fixed,
          endOn: date(2027, 2, 28),
          maxOccurrences: 12,
          autoSettle: true,
          isActive: false,
          notes: 'obs',
          generatedThrough: 4,
        ).toJson(),
    (j) => Recurrence.fromJson(j).toJson(),
  ),
  'investments': (
    () => const Investment(id: 'i1', name: 'Ações', type: InvestmentType.stock, institution: 'Corretora', ticker: 'abcd3', isArchived: true, notes: 'obs')
        .toJson(),
    (j) => Investment.fromJson(j).toJson(),
  ),
  'investment_valuations': (
    () => InvestmentValuation(id: 'v1', investmentId: 'i1', valuedOn: date(2026, 12, 1), marketValue: const Money(99999), notes: 'obs')
        .toJson(),
    (j) => InvestmentValuation.fromJson(j).toJson(),
  ),
  'patrimony_items': (
    () => const PatrimonyItem(id: 'p1', type: PatrimonyType.financing, name: 'Carro', institution: 'Banco', notes: 'obs', isArchived: true)
        .toJson(),
    (j) => PatrimonyItem.fromJson(j).toJson(),
  ),
  'patrimony_valuations': (
    () => PatrimonyValuation(id: 'pv1', itemId: 'p1', valuedOn: date(2026, 6, 30), value: const Money(4500000), notes: 'obs').toJson(),
    (j) => PatrimonyValuation.fromJson(j).toJson(),
  ),
  'budgets': (
    () => Budget(id: 'b1', month: date(2026, 12, 1), categoryId: 'k1', limit: const Money(80000)).toJson(),
    (j) => Budget.fromJson(j).toJson(),
  ),
  'goals': (
    () => Goal(
          id: 'g1',
          kind: GoalKind.emergencyFund,
          name: 'Reserva',
          target: const Money(3000000),
          targetOn: date(2027, 12, 31),
          accountId: 'a1',
          isArchived: true,
          notes: 'obs',
        ).toJson(),
    (j) => Goal.fromJson(j).toJson(),
  ),
  'goal_contributions': (
    () => GoalContribution(id: 'gc1', goalId: 'g1', contributedOn: date(2026, 11, 10), amount: const Money(-5000), notes: 'retirada')
        .toJson(),
    (j) => GoalContribution.fromJson(j).toJson(),
  ),
  'settings': (
    () => const AppSettings(displayName: 'Dono', budgetAlertPercent: 90, billReminderDays: 7, theme: ThemePreference.dark).toJson(),
    (j) => AppSettings.fromJson(j).toJson(),
  ),
  'transactions': (
    () => LedgerEntry(
          id: 't1',
          kind: EntryKind.investContribution,
          status: EntryStatus.paid,
          description: 'Compra de cotas',
          amount: const Money(150075),
          occurredOn: date(2026, 12, 2),
          dueOn: date(2026, 12, 3),
          paidOn: date(2026, 12, 2),
          accountId: 'a1',
          toAccountId: 'a2',
          cardId: 'c1',
          invoiceDueOn: date(2027, 1, 8),
          categoryId: 'k1',
          investmentId: 'i1',
          quantity: Decimal.parse('12.3456789012'),
          paymentMethod: PaymentMethod.pix,
          incomeType: IncomeType.variable,
          installmentGroupId: 'grp',
          installmentNumber: 2,
          installmentCount: 10,
          recurrenceId: 'r1',
          recurrenceSeq: 5,
          notes: 'obs',
        ).toJson(),
    (j) => LedgerEntry.fromJson(j).toJson(),
  ),
};

void main() {
  final schema = _schema();

  test('as migrações declaram as 13 tabelas', () {
    expect(schema.keys, containsAll(_samples.keys));
    expect(schema['recurrences'], contains('generated_through'), reason: 'coluna da migração 2');
  });

  for (final MapEntry(key: table, value: (toJson, roundTrip)) in _samples.entries) {
    test('$table: todo campo enviado existe no banco e ida e volta não perde nada', () {
      final json = toJson();
      expect(json.keys.toSet().difference(schema[table]!), isEmpty, reason: 'campo que o banco não tem');
      expect(json.containsKey('user_id'), isFalse, reason: 'o dono é definido pelo banco');
      expect(roundTrip(json), json);
      // Linha como a API devolve: com dono e datas de controle a mais.
      final fromDb = {...json, 'user_id': 'u1', 'created_at': '2026-12-03T10:00:00Z', 'updated_at': '2026-12-03T10:00:00Z'};
      expect(roundTrip(fromDb), json);
    });
  }

  test('textos são gravados sem espaços nas pontas e vazios viram null', () {
    final j = Account(
      id: 'a',
      name: '  Nubank  ',
      type: AccountType.checking,
      initialBalance: Money.zero,
      initialBalanceOn: date(2026, 1, 1),
      institution: '   ',
      notes: '  ok ',
    ).toJson();
    expect((j['name'], j['institution'], j['notes']), ('Nubank', null, 'ok'));
    expect(const Investment(id: 'i', name: 'x', type: InvestmentType.stock, ticker: ' petr4 ').toJson()['ticker'], 'PETR4');
    expect(Budget(id: 'b', month: date(2026, 12, 17), limit: Money.zero).toJson()['month'], '2026-12-01',
        reason: 'orçamento é sempre do mês inteiro');
  });

  test('quantidade de investimento vai como texto exato e volta igual', () {
    final j = LedgerEntry(
      id: 'q',
      kind: EntryKind.investRedemption,
      status: EntryStatus.paid,
      description: 'Venda',
      amount: const Money(1),
      occurredOn: date(2026, 1, 1),
      paidOn: date(2026, 1, 1),
      investmentId: 'i1',
      quantity: Decimal.parse('0.0000000001'),
    ).toJson();
    expect(j['quantity'], '0.0000000001');
    expect(LedgerEntry.fromJson({...j, 'quantity': 1e-10}).quantity, Decimal.parse('0.0000000001'),
        reason: 'a API pode devolver número em notação científica');
  });
}
