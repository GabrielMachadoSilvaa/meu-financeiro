import 'package:meta/meta.dart';

import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import 'enums.dart';

String? _trimOrNull(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();

// -----------------------------------------------------------------------------
// Contas
// -----------------------------------------------------------------------------
@immutable
class Account {
  const Account({
    required this.id,
    required this.name,
    required this.type,
    required this.initialBalance,
    required this.initialBalanceOn,
    this.institution,
    this.color,
    this.includeInTotals = true,
    this.isArchived = false,
    this.sortOrder = 0,
    this.notes,
  });

  final String id;
  final String name;
  final AccountType type;
  final String? institution;

  /// Saldo na data [initialBalanceOn] (pode ser negativo, ex.: cheque especial).
  final Money initialBalance;
  final DateTime initialBalanceOn;
  final String? color;

  /// Entra no "saldo total disponível" do dashboard.
  final bool includeInTotals;
  final bool isArchived;
  final int sortOrder;
  final String? notes;

  factory Account.fromJson(Map<String, dynamic> j) => Account(
        id: j['id'] as String,
        name: j['name'] as String,
        type: enumFromDb(AccountType.values, j['type']),
        institution: j['institution'] as String?,
        initialBalance: Money.fromJson(j['initial_balance_cents']),
        initialBalanceOn: parseDbDate(j['initial_balance_on'] as String),
        color: j['color'] as String?,
        includeInTotals: j['include_in_totals'] as bool? ?? true,
        isArchived: j['is_archived'] as bool? ?? false,
        sortOrder: j['sort_order'] as int? ?? 0,
        notes: j['notes'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name.trim(),
        'type': type.db,
        'institution': _trimOrNull(institution),
        'initial_balance_cents': initialBalance.cents,
        'initial_balance_on': toDbDate(initialBalanceOn),
        'color': color,
        'include_in_totals': includeInTotals,
        'is_archived': isArchived,
        'sort_order': sortOrder,
        'notes': _trimOrNull(notes),
      };
}

// -----------------------------------------------------------------------------
// Cartões de crédito
// -----------------------------------------------------------------------------
@immutable
class CreditCard {
  const CreditCard({
    required this.id,
    required this.name,
    required this.limit,
    required this.closingDay,
    required this.dueDay,
    this.institution,
    this.paymentAccountId,
    this.color,
    this.isArchived = false,
    this.notes,
  });

  final String id;
  final String name;
  final String? institution;
  final Money limit;
  final int closingDay;
  final int dueDay;

  /// Conta usada por padrão para pagar a fatura.
  final String? paymentAccountId;
  final String? color;
  final bool isArchived;
  final String? notes;

  /// Compras feitas no dia do fechamento já entram na fatura seguinte,
  /// por isso este é o dia que dá o maior prazo para pagar.
  int get bestPurchaseDay => closingDay;

  factory CreditCard.fromJson(Map<String, dynamic> j) => CreditCard(
        id: j['id'] as String,
        name: j['name'] as String,
        institution: j['institution'] as String?,
        limit: Money.fromJson(j['limit_cents']),
        closingDay: j['closing_day'] as int,
        dueDay: j['due_day'] as int,
        paymentAccountId: j['payment_account_id'] as String?,
        color: j['color'] as String?,
        isArchived: j['is_archived'] as bool? ?? false,
        notes: j['notes'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name.trim(),
        'institution': _trimOrNull(institution),
        'limit_cents': limit.cents,
        'closing_day': closingDay,
        'due_day': dueDay,
        'payment_account_id': paymentAccountId,
        'color': color,
        'is_archived': isArchived,
        'notes': _trimOrNull(notes),
      };
}

// -----------------------------------------------------------------------------
// Categorias
// -----------------------------------------------------------------------------
@immutable
class Category {
  const Category({
    required this.id,
    required this.kind,
    required this.name,
    this.icon,
    this.color,
    this.isArchived = false,
    this.sortOrder = 0,
  });

  final String id;
  final CategoryKind kind;
  final String name;
  final String? icon;
  final String? color;
  final bool isArchived;
  final int sortOrder;

  factory Category.fromJson(Map<String, dynamic> j) => Category(
        id: j['id'] as String,
        kind: enumFromDb(CategoryKind.values, j['kind']),
        name: j['name'] as String,
        icon: j['icon'] as String?,
        color: j['color'] as String?,
        isArchived: j['is_archived'] as bool? ?? false,
        sortOrder: j['sort_order'] as int? ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.db,
        'name': name.trim(),
        'icon': icon,
        'color': color,
        'is_archived': isArchived,
        'sort_order': sortOrder,
      };
}

// -----------------------------------------------------------------------------
// Recorrências
// -----------------------------------------------------------------------------
@immutable
class Recurrence {
  const Recurrence({
    required this.id,
    required this.kind,
    required this.description,
    required this.amount,
    required this.categoryId,
    required this.frequency,
    required this.startOn,
    this.accountId,
    this.cardId,
    this.paymentMethod,
    this.incomeType,
    this.endOn,
    this.maxOccurrences,
    this.autoSettle = false,
    this.isActive = true,
    this.notes,
    this.generatedThrough = 0,
  });

  /// Última ocorrência (`recurrence_seq`) já gerada. Ocorrências excluídas
  /// pelo usuário não voltam, porque a geração só avança a partir daqui.
  final int generatedThrough;

  Recurrence copyWith({
    bool? isActive,
    DateTime? Function()? endOn,
    int? generatedThrough,
    String? description,
    Money? amount,
    String? categoryId,
    String? Function()? accountId,
    bool? autoSettle,
    String? Function()? notes,
  }) =>
      Recurrence(
        id: id,
        kind: kind,
        description: description ?? this.description,
        amount: amount ?? this.amount,
        categoryId: categoryId ?? this.categoryId,
        frequency: frequency,
        startOn: startOn,
        accountId: accountId != null ? accountId() : this.accountId,
        cardId: cardId,
        paymentMethod: paymentMethod,
        incomeType: incomeType,
        endOn: endOn != null ? endOn() : this.endOn,
        maxOccurrences: maxOccurrences,
        autoSettle: autoSettle ?? this.autoSettle,
        isActive: isActive ?? this.isActive,
        notes: notes != null ? notes() : this.notes,
        generatedThrough: generatedThrough ?? this.generatedThrough,
      );

  final String id;

  /// Apenas receita ou despesa.
  final CategoryKind kind;
  final String description;
  final Money amount;
  final String categoryId;
  final String? accountId;
  final String? cardId;
  final PaymentMethod? paymentMethod;
  final IncomeType? incomeType;
  final Frequency frequency;
  final DateTime startOn;
  final DateTime? endOn;
  final int? maxOccurrences;

  /// Gera as ocorrências já como pagas (ex.: débito automático).
  final bool autoSettle;
  final bool isActive;
  final String? notes;

  factory Recurrence.fromJson(Map<String, dynamic> j) => Recurrence(
        id: j['id'] as String,
        kind: enumFromDb(CategoryKind.values, j['kind']),
        description: j['description'] as String,
        amount: Money.fromJson(j['amount_cents']),
        categoryId: j['category_id'] as String,
        accountId: j['account_id'] as String?,
        cardId: j['card_id'] as String?,
        paymentMethod: enumFromDbOrNull(PaymentMethod.values, j['payment_method']),
        incomeType: enumFromDbOrNull(IncomeType.values, j['income_type']),
        frequency: enumFromDb(Frequency.values, j['frequency']),
        startOn: parseDbDate(j['start_on'] as String),
        endOn: parseDbDateOrNull(j['end_on']),
        maxOccurrences: j['max_occurrences'] as int?,
        autoSettle: j['auto_settle'] as bool? ?? false,
        isActive: j['is_active'] as bool? ?? true,
        generatedThrough: j['generated_through'] as int? ?? 0,
        notes: j['notes'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.db,
        'description': description.trim(),
        'amount_cents': amount.cents,
        'category_id': categoryId,
        'account_id': accountId,
        'card_id': cardId,
        'payment_method': paymentMethod?.db,
        'income_type': incomeType?.db,
        'frequency': frequency.db,
        'start_on': toDbDate(startOn),
        'end_on': endOn == null ? null : toDbDate(endOn!),
        'max_occurrences': maxOccurrences,
        'auto_settle': autoSettle,
        'is_active': isActive,
        'generated_through': generatedThrough,
        'notes': _trimOrNull(notes),
      };
}

// -----------------------------------------------------------------------------
// Investimentos
// -----------------------------------------------------------------------------
@immutable
class Investment {
  const Investment({
    required this.id,
    required this.name,
    required this.type,
    this.institution,
    this.ticker,
    this.isArchived = false,
    this.notes,
  });

  final String id;
  final String name;
  final InvestmentType type;
  final String? institution;
  final String? ticker;
  final bool isArchived;
  final String? notes;

  factory Investment.fromJson(Map<String, dynamic> j) => Investment(
        id: j['id'] as String,
        name: j['name'] as String,
        type: enumFromDb(InvestmentType.values, j['type']),
        institution: j['institution'] as String?,
        ticker: j['ticker'] as String?,
        isArchived: j['is_archived'] as bool? ?? false,
        notes: j['notes'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name.trim(),
        'type': type.db,
        'institution': _trimOrNull(institution),
        'ticker': _trimOrNull(ticker)?.toUpperCase(),
        'is_archived': isArchived,
        'notes': _trimOrNull(notes),
      };
}

/// Valor de mercado total de uma posição, informado manualmente numa data.
@immutable
class InvestmentValuation {
  const InvestmentValuation({
    required this.id,
    required this.investmentId,
    required this.valuedOn,
    required this.marketValue,
    this.notes,
  });

  final String id;
  final String investmentId;
  final DateTime valuedOn;
  final Money marketValue;
  final String? notes;

  factory InvestmentValuation.fromJson(Map<String, dynamic> j) => InvestmentValuation(
        id: j['id'] as String,
        investmentId: j['investment_id'] as String,
        valuedOn: parseDbDate(j['valued_on'] as String),
        marketValue: Money.fromJson(j['market_value_cents']),
        notes: j['notes'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'investment_id': investmentId,
        'valued_on': toDbDate(valuedOn),
        'market_value_cents': marketValue.cents,
        'notes': _trimOrNull(notes),
      };
}

// -----------------------------------------------------------------------------
// Patrimônio (bens e dívidas cadastrados à mão)
// -----------------------------------------------------------------------------
@immutable
class PatrimonyItem {
  const PatrimonyItem({
    required this.id,
    required this.type,
    required this.name,
    this.institution,
    this.notes,
    this.isArchived = false,
  });

  final String id;
  final PatrimonyType type;
  final String name;
  final String? institution;
  final String? notes;
  final bool isArchived;

  PatrimonyNature get nature => type.nature;

  factory PatrimonyItem.fromJson(Map<String, dynamic> j) => PatrimonyItem(
        id: j['id'] as String,
        type: enumFromDb(PatrimonyType.values, j['type']),
        name: j['name'] as String,
        institution: j['institution'] as String?,
        notes: j['notes'] as String?,
        isArchived: j['is_archived'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'nature': nature.db,
        'type': type.db,
        'name': name.trim(),
        'institution': _trimOrNull(institution),
        'notes': _trimOrNull(notes),
        'is_archived': isArchived,
      };
}

/// Valor de um bem ou saldo devedor de uma dívida numa data.
@immutable
class PatrimonyValuation {
  const PatrimonyValuation({
    required this.id,
    required this.itemId,
    required this.valuedOn,
    required this.value,
    this.notes,
  });

  final String id;
  final String itemId;
  final DateTime valuedOn;
  final Money value;
  final String? notes;

  factory PatrimonyValuation.fromJson(Map<String, dynamic> j) => PatrimonyValuation(
        id: j['id'] as String,
        itemId: j['item_id'] as String,
        valuedOn: parseDbDate(j['valued_on'] as String),
        value: Money.fromJson(j['value_cents']),
        notes: j['notes'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'item_id': itemId,
        'valued_on': toDbDate(valuedOn),
        'value_cents': value.cents,
        'notes': _trimOrNull(notes),
      };
}

// -----------------------------------------------------------------------------
// Planejamento
// -----------------------------------------------------------------------------
@immutable
class Budget {
  const Budget({
    required this.id,
    required this.month,
    required this.limit,
    this.categoryId,
  });

  final String id;

  /// Primeiro dia do mês.
  final DateTime month;

  /// Nulo = orçamento total do mês.
  final String? categoryId;
  final Money limit;

  factory Budget.fromJson(Map<String, dynamic> j) => Budget(
        id: j['id'] as String,
        month: parseDbDate(j['month'] as String),
        categoryId: j['category_id'] as String?,
        limit: Money.fromJson(j['limit_cents']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'month': toDbDate(monthStart(month)),
        'category_id': categoryId,
        'limit_cents': limit.cents,
      };
}

@immutable
class Goal {
  const Goal({
    required this.id,
    required this.kind,
    required this.name,
    required this.target,
    this.targetOn,
    this.accountId,
    this.isArchived = false,
    this.notes,
  });

  final String id;
  final GoalKind kind;
  final String name;
  final Money target;
  final DateTime? targetOn;

  /// Quando vinculada a uma conta, o progresso é o saldo dessa conta.
  final String? accountId;
  final bool isArchived;
  final String? notes;

  factory Goal.fromJson(Map<String, dynamic> j) => Goal(
        id: j['id'] as String,
        kind: enumFromDb(GoalKind.values, j['kind']),
        name: j['name'] as String,
        target: Money.fromJson(j['target_cents']),
        targetOn: parseDbDateOrNull(j['target_on']),
        accountId: j['account_id'] as String?,
        isArchived: j['is_archived'] as bool? ?? false,
        notes: j['notes'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.db,
        'name': name.trim(),
        'target_cents': target.cents,
        'target_on': targetOn == null ? null : toDbDate(targetOn!),
        'account_id': accountId,
        'is_archived': isArchived,
        'notes': _trimOrNull(notes),
      };
}

@immutable
class GoalContribution {
  const GoalContribution({
    required this.id,
    required this.goalId,
    required this.contributedOn,
    required this.amount,
    this.notes,
  });

  final String id;
  final String goalId;
  final DateTime contributedOn;

  /// Negativo = retirada.
  final Money amount;
  final String? notes;

  factory GoalContribution.fromJson(Map<String, dynamic> j) => GoalContribution(
        id: j['id'] as String,
        goalId: j['goal_id'] as String,
        contributedOn: parseDbDate(j['contributed_on'] as String),
        amount: Money.fromJson(j['amount_cents']),
        notes: j['notes'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'goal_id': goalId,
        'contributed_on': toDbDate(contributedOn),
        'amount_cents': amount.cents,
        'notes': _trimOrNull(notes),
      };
}

// -----------------------------------------------------------------------------
// Preferências
// -----------------------------------------------------------------------------
@immutable
class AppSettings {
  const AppSettings({
    this.displayName,
    this.budgetAlertPercent = 80,
    this.billReminderDays = 3,
    this.theme = ThemePreference.system,
  });

  final String? displayName;

  /// Percentual do orçamento a partir do qual o app alerta.
  final int budgetAlertPercent;

  /// Quantos dias antes do vencimento as contas aparecem como "próximas".
  final int billReminderDays;
  final ThemePreference theme;

  factory AppSettings.fromJson(Map<String, dynamic> j) => AppSettings(
        displayName: j['display_name'] as String?,
        budgetAlertPercent: j['budget_alert_percent'] as int? ?? 80,
        billReminderDays: j['bill_reminder_days'] as int? ?? 3,
        theme: enumFromDb(ThemePreference.values, j['theme_mode'] ?? 'system'),
      );

  Map<String, dynamic> toJson() => {
        'display_name': _trimOrNull(displayName),
        'budget_alert_percent': budgetAlertPercent,
        'bill_reminder_days': billReminderDays,
        'theme_mode': theme.db,
      };
}
