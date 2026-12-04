import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/models/entities.dart';
import 'backup/backup_document.dart';
import '../domain/models/ledger_entry.dart';
import '../domain/models/snapshot.dart';

/// Acesso às tabelas do Supabase.
///
/// Todas as consultas usam a sessão do proprietário; a RLS do banco garante
/// que só os dados dele voltam. Nenhuma chave secreta é usada aqui.
class FinanceRepository {
  FinanceRepository(this._db);

  final SupabaseClient _db;

  /// Limite padrão de linhas por requisição da API do Supabase.
  static const int pageSize = 1000;

  /// Lê a tabela inteira em páginas (ordem estável por id).
  Future<List<Map<String, dynamic>>> _fetchAll(String table) async {
    final rows = <Map<String, dynamic>>[];
    for (var from = 0;; from += pageSize) {
      final page = await _db.from(table).select().order('id').range(from, from + pageSize - 1);
      rows.addAll(page);
      if (page.length < pageSize) break;
    }
    return rows;
  }

  Future<List<T>> _load<T>(String table, T Function(Map<String, dynamic>) fromJson) async =>
      (await _fetchAll(table)).map(fromJson).toList();

  // ---------------------------------------------------------------------------
  // Escrita
  // ---------------------------------------------------------------------------

  Future<void> upsertAccount(Account a) => _db.from('accounts').upsert(a.toJson());
  Future<void> deleteAccount(String id) => _db.from('accounts').delete().eq('id', id);

  Future<void> upsertCard(CreditCard c) => _db.from('credit_cards').upsert(c.toJson());
  Future<void> deleteCard(String id) => _db.from('credit_cards').delete().eq('id', id);

  /// Preferências do proprietário (a linha é criada junto com o usuário).
  Future<void> updateSettings(AppSettings s) =>
      _db.from('settings').update(s.toJson()).eq('user_id', _db.auth.currentUser!.id);

  Future<void> upsertInvestment(Investment i) => _db.from('investments').upsert(i.toJson());
  Future<void> deleteInvestment(String id) => _db.from('investments').delete().eq('id', id);
  Future<void> upsertInvestmentValuation(InvestmentValuation v) =>
      _db.from('investment_valuations').upsert(v.toJson());
  Future<void> deleteInvestmentValuation(String id) => _db.from('investment_valuations').delete().eq('id', id);

  Future<void> upsertPatrimonyItem(PatrimonyItem i) => _db.from('patrimony_items').upsert(i.toJson());
  Future<void> deletePatrimonyItem(String id) => _db.from('patrimony_items').delete().eq('id', id);
  Future<void> upsertPatrimonyValuation(PatrimonyValuation v) => _db.from('patrimony_valuations').upsert(v.toJson());
  Future<void> deletePatrimonyValuation(String id) => _db.from('patrimony_valuations').delete().eq('id', id);

  Future<void> upsertBudgets(List<Budget> b) async {
    if (b.isEmpty) return;
    await _db.from('budgets').upsert([for (final x in b) x.toJson()]);
  }

  Future<void> deleteBudget(String id) => _db.from('budgets').delete().eq('id', id);
  Future<void> upsertGoal(Goal g) => _db.from('goals').upsert(g.toJson());
  Future<void> deleteGoal(String id) => _db.from('goals').delete().eq('id', id);
  Future<void> upsertGoalContribution(GoalContribution c) => _db.from('goal_contributions').upsert(c.toJson());
  Future<void> deleteGoalContribution(String id) => _db.from('goal_contributions').delete().eq('id', id);

  Future<void> upsertCategory(Category c) => _db.from('categories').upsert(c.toJson());
  Future<void> deleteCategory(String id) => _db.from('categories').delete().eq('id', id);

  Future<void> insertEntries(List<LedgerEntry> entries) async {
    if (entries.isEmpty) return;
    await _db.from('transactions').insert([for (final e in entries) e.toJson()]);
  }

  Future<void> updateEntry(LedgerEntry e) => _db.from('transactions').update(e.toJson()).eq('id', e.id);

  Future<void> deleteEntries(List<String> ids) async {
    if (ids.isEmpty) return;
    await _db.from('transactions').delete().inFilter('id', ids);
  }

  Future<void> upsertRecurrence(Recurrence r) => _db.from('recurrences').upsert(r.toJson());

  /// Atualiza uma regra existente sem mexer em `generated_through`, que só a
  /// sincronização avança (um formulário aberto há tempo traria um valor velho).
  Future<void> updateRecurrenceRule(Recurrence r) =>
      _db.from('recurrences').update(r.toJson()..remove('generated_through')).eq('id', r.id);

  Future<void> deleteRecurrence(String id) => _db.from('recurrences').delete().eq('id', id);

  /// Grava o resultado da sincronização de recorrências.
  ///
  /// As inserções ignoram duplicatas pela chave única (recorrência, sequência):
  /// se dois aparelhos sincronizarem ao mesmo tempo, nada é duplicado.
  Future<void> applyRecurrenceSync({
    required List<LedgerEntry> inserts,
    required List<LedgerEntry> settlements,
    required List<Recurrence> recurrences,
  }) async {
    if (inserts.isNotEmpty) {
      await _db.from('transactions').upsert(
        [for (final e in inserts) e.toJson()],
        onConflict: 'recurrence_id,recurrence_seq',
        ignoreDuplicates: true,
      );
    }
    for (final e in settlements) {
      await updateEntry(e);
    }
    for (final r in recurrences) {
      await _db.from('recurrences').update({'generated_through': r.generatedThrough}).eq('id', r.id);
    }
  }

  // ---------------------------------------------------------------------------
  // Backup e restauração (funções no banco; ver migração 3)
  // ---------------------------------------------------------------------------

  /// Todos os dados do proprietário, lidos de uma vez pelo banco.
  Future<BackupDocument> exportBackup() async =>
      BackupDocument.fromJson(await _db.rpc<dynamic>('export_backup'));

  /// Substitui todos os dados pelos do backup, numa única transação no banco.
  /// Devolve quantos registros ficaram em cada tabela.
  Future<Map<String, int>> restoreBackup(BackupDocument doc) async {
    final result = await _db.rpc<dynamic>('restore_backup', params: {'payload': doc.json});
    return {
      for (final e in (result as Map<String, dynamic>).entries) e.key: (e.value as num).round(),
    };
  }

  /// Carrega todos os dados do proprietário em paralelo.
  Future<FinanceSnapshot> loadAll() async {
    final r = await Future.wait<Object?>([
      _load('accounts', Account.fromJson),
      _load('credit_cards', CreditCard.fromJson),
      _load('categories', Category.fromJson),
      _load('transactions', LedgerEntry.fromJson),
      _load('recurrences', Recurrence.fromJson),
      _load('investments', Investment.fromJson),
      _load('investment_valuations', InvestmentValuation.fromJson),
      _load('patrimony_items', PatrimonyItem.fromJson),
      _load('patrimony_valuations', PatrimonyValuation.fromJson),
      _load('budgets', Budget.fromJson),
      _load('goals', Goal.fromJson),
      _load('goal_contributions', GoalContribution.fromJson),
      _db.from('settings').select().maybeSingle(),
    ]);

    int byOrderThenName(int a, int b, String na, String nb) =>
        a != b ? a.compareTo(b) : na.toLowerCase().compareTo(nb.toLowerCase());
    final settingsRow = r[12] as Map<String, dynamic>?;

    return FinanceSnapshot(
      accounts: (r[0] as List<Account>)
        ..sort((a, b) => byOrderThenName(a.sortOrder, b.sortOrder, a.name, b.name)),
      cards: (r[1] as List<CreditCard>)..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
      categories: (r[2] as List<Category>)
        ..sort((a, b) => byOrderThenName(a.sortOrder, b.sortOrder, a.name, b.name)),
      entries: (r[3] as List<LedgerEntry>)..sort((a, b) => b.occurredOn.compareTo(a.occurredOn)),
      recurrences: r[4] as List<Recurrence>,
      investments: (r[5] as List<Investment>)
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
      investmentValuations: r[6] as List<InvestmentValuation>,
      patrimonyItems: r[7] as List<PatrimonyItem>,
      patrimonyValuations: r[8] as List<PatrimonyValuation>,
      budgets: r[9] as List<Budget>,
      goals: r[10] as List<Goal>,
      goalContributions: r[11] as List<GoalContribution>,
      settings: settingsRow == null ? const AppSettings() : AppSettings.fromJson(settingsRow),
    );
  }
}
