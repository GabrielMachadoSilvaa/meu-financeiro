import 'entities.dart';
import 'ledger_entry.dart';

/// Todos os dados financeiros do proprietário, carregados de uma vez.
///
/// Os serviços de domínio calculam saldos, faturas, patrimônio e relatórios a
/// partir deste retrato — assim os números da tela vêm sempre dos lançamentos.
class FinanceSnapshot {
  FinanceSnapshot({
    this.accounts = const [],
    this.cards = const [],
    this.categories = const [],
    this.entries = const [],
    this.recurrences = const [],
    this.investments = const [],
    this.investmentValuations = const [],
    this.patrimonyItems = const [],
    this.patrimonyValuations = const [],
    this.budgets = const [],
    this.goals = const [],
    this.goalContributions = const [],
    this.settings = const AppSettings(),
  });

  static final FinanceSnapshot empty = FinanceSnapshot();

  final List<Account> accounts;
  final List<CreditCard> cards;
  final List<Category> categories;
  final List<LedgerEntry> entries;
  final List<Recurrence> recurrences;
  final List<Investment> investments;
  final List<InvestmentValuation> investmentValuations;
  final List<PatrimonyItem> patrimonyItems;
  final List<PatrimonyValuation> patrimonyValuations;
  final List<Budget> budgets;
  final List<Goal> goals;
  final List<GoalContribution> goalContributions;
  final AppSettings settings;

  late final Map<String, Category> _categoriesById = {for (final c in categories) c.id: c};
  late final Map<String, Account> _accountsById = {for (final a in accounts) a.id: a};
  late final Map<String, CreditCard> _cardsById = {for (final c in cards) c.id: c};

  Category? category(String? id) => id == null ? null : _categoriesById[id];
  Account? account(String? id) => id == null ? null : _accountsById[id];
  CreditCard? card(String? id) => id == null ? null : _cardsById[id];

  /// Nada cadastrado ainda (além das categorias padrão).
  bool get hasNoFinancialData =>
      accounts.isEmpty &&
      cards.isEmpty &&
      entries.isEmpty &&
      investments.isEmpty &&
      patrimonyItems.isEmpty &&
      goals.isEmpty;
}
