import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../app/auth_controller.dart';
import '../core/dates/clock.dart';
import '../domain/models/entities.dart';
import 'backup/backup_document.dart';
import '../domain/models/ledger_entry.dart';
import '../domain/models/snapshot.dart';
import '../domain/services/recurrence_sync.dart';
import 'finance_repository.dart';

/// "Hoje" no fuso de Brasília. Recalculado a cada recarga dos dados, para que
/// o app aberto de um dia para o outro passe a usar a data nova.
final todayProvider = Provider<DateTime>((ref) {
  ref.watch(financeStoreProvider);
  // À meia-noite de Brasília os dados são recarregados (gerando as recorrências
  // do novo dia) e "hoje" é recalculado, mesmo com o app aberto a noite toda.
  final timer = Timer(SaoPauloClock.untilNextDay() + const Duration(seconds: 1), () {
    ref.invalidate(financeStoreProvider);
  });
  ref.onDispose(timer.cancel);
  return SaoPauloClock.today();
});

final financeRepositoryProvider =
    Provider<FinanceRepository>((ref) => FinanceRepository(Supabase.instance.client));

/// Dados financeiros do proprietário em memória, com as ações de gravação.
///
/// Toda gravação vai ao Supabase e, em seguida, os dados são recarregados —
/// assim a tela sempre reflete o que está de fato salvo no banco.
final financeStoreProvider =
    AsyncNotifierProvider<FinanceStore, FinanceSnapshot>(FinanceStore.new);

class FinanceStore extends AsyncNotifier<FinanceSnapshot> {
  static const _uuid = Uuid();

  /// Novo identificador (UUID v4) gerado no app.
  static String newId() => _uuid.v4();

  FinanceRepository get _repo => ref.read(financeRepositoryProvider);

  @override
  Future<FinanceSnapshot> build() async {
    final userId = ref.watch(authUserIdProvider);
    if (userId == null) return FinanceSnapshot.empty;
    final repo = ref.read(financeRepositoryProvider);
    var snapshot = await repo.loadAll();
    try {
      final plan = planRecurrenceSync(snapshot, today: SaoPauloClock.today(), newId: newId);
      if (!plan.isEmpty) {
        await repo.applyRecurrenceSync(
          inserts: plan.inserts,
          settlements: plan.settlements,
          recurrences: plan.recurrences,
        );
        snapshot = await repo.loadAll();
      }
    } catch (_) {
      // Sem conexão ou conflito: a sincronização é refeita na próxima carga e
      // os dados já lidos continuam válidos.
    }
    return snapshot;
  }

  /// Backup completo dos dados salvos no banco.
  Future<BackupDocument> exportBackup() => _repo.exportBackup();

  /// Restaura um backup (tudo ou nada) e recarrega os dados.
  Future<Map<String, int>> restoreBackup(BackupDocument doc) async {
    final counts = await _repo.restoreBackup(doc);
    await _reloadQuietly();
    return counts;
  }

  Future<void> reload() async {
    ref.invalidateSelf();
    await future;
  }

  /// Grava e recarrega. Se só a recarga falhar, a gravação já foi feita: o erro
  /// não volta para o formulário (senão o usuário salvaria de novo e duplicaria);
  /// a tela mostra a falha de carga com "Tentar novamente".
  Future<void> _run(Future<void> Function(FinanceRepository repo) action) async {
    await action(_repo);
    await _reloadQuietly();
  }

  /// Espera a recarga por no máximo [reloadWait]: se a rede cair, o Riverpod
  /// continua tentando sozinho em segundo plano e o formulário não fica preso.
  Future<void> _reloadQuietly() async {
    try {
      await reload().timeout(reloadWait);
    } catch (_) {}
  }

  static const reloadWait = Duration(seconds: 10);

  static void _ensureValid(Iterable<LedgerEntry> entries) {
    for (final e in entries) {
      final errors = e.validate();
      if (errors.isNotEmpty) throw ArgumentError(errors.join(' '));
    }
  }

  Future<void> saveAccount(Account a) => _run((r) => r.upsertAccount(a));
  Future<void> deleteAccount(String id) => _run((r) => r.deleteAccount(id));

  Future<void> saveCard(CreditCard c) => _run((r) => r.upsertCard(c));
  Future<void> deleteCard(String id) => _run((r) => r.deleteCard(id));

  Future<void> saveSettings(AppSettings s) => _run((r) => r.updateSettings(s));

  Future<void> saveBudgets(List<Budget> b) => _run((r) => r.upsertBudgets(b));
  Future<void> deleteBudget(String id) => _run((r) => r.deleteBudget(id));

  /// Cria/edita a meta; [firstContribution] registra o valor já guardado.
  Future<void> saveGoal(Goal g, {GoalContribution? firstContribution}) => _run((r) async {
        await r.upsertGoal(g);
        if (firstContribution != null) await r.upsertGoalContribution(firstContribution);
      });

  /// Exclui a meta (os aportes caem junto, em cascata no banco).
  Future<void> deleteGoal(String id) => _run((r) => r.deleteGoal(id));
  Future<void> saveGoalContribution(GoalContribution c) => _run((r) => r.upsertGoalContribution(c));
  Future<void> deleteGoalContribution(String id) => _run((r) => r.deleteGoalContribution(id));

  Future<void> saveInvestment(Investment i) => _run((r) => r.upsertInvestment(i));

  /// Exclui o investimento (as avaliações caem junto, em cascata no banco).
  Future<void> deleteInvestment(String id) => _run((r) => r.deleteInvestment(id));
  Future<void> saveInvestmentValuation(InvestmentValuation v) => _run((r) => r.upsertInvestmentValuation(v));
  Future<void> deleteInvestmentValuation(String id) => _run((r) => r.deleteInvestmentValuation(id));

  /// Cria/edita um bem ou dívida; [firstValue] registra o valor inicial.
  Future<void> savePatrimonyItem(PatrimonyItem i, {PatrimonyValuation? firstValue}) => _run((r) async {
        await r.upsertPatrimonyItem(i);
        if (firstValue != null) await r.upsertPatrimonyValuation(firstValue);
      });
  Future<void> deletePatrimonyItem(String id) => _run((r) => r.deletePatrimonyItem(id));
  Future<void> savePatrimonyValuation(PatrimonyValuation v) => _run((r) => r.upsertPatrimonyValuation(v));
  Future<void> deletePatrimonyValuation(String id) => _run((r) => r.deletePatrimonyValuation(id));

  /// Atualiza a regra recorrente e as ocorrências pendentes afetadas.
  Future<void> updateRecurrence(Recurrence recurrence, List<LedgerEntry> pendingUpdates) {
    _ensureValid(pendingUpdates);
    return _run((r) async {
      await r.updateRecurrenceRule(recurrence);
      for (final e in pendingUpdates) {
        await r.updateEntry(e);
      }
    });
  }

  Future<void> saveCategory(Category c) => _run((r) => r.upsertCategory(c));
  Future<void> deleteCategory(String id) => _run((r) => r.deleteCategory(id));

  Future<void> addEntries(List<LedgerEntry> entries) {
    _ensureValid(entries);
    return _run((r) => r.insertEntries(entries));
  }

  Future<void> updateEntry(LedgerEntry entry) {
    _ensureValid([entry]);
    return _run((r) => r.updateEntry(entry));
  }

  Future<void> deleteEntries(List<String> ids) => _run((r) => r.deleteEntries(ids));

  /// Cria a regra; as ocorrências são geradas pela sincronização na recarga.
  Future<void> addRecurrence(Recurrence recurrence) => _run((r) => r.upsertRecurrence(recurrence));

  /// Cria a regra já com a 1ª ocorrência (ex.: lançada como paga); as
  /// seguintes são geradas pela sincronização.
  Future<void> addRecurrenceWithFirst(Recurrence recurrence, LedgerEntry first) {
    final linked = first.withRecurrence(recurrence.id, 1);
    _ensureValid([linked]);
    return _run((r) async {
      await r.upsertRecurrence(recurrence.copyWith(generatedThrough: 1));
      try {
        await r.insertEntries([linked]);
      } catch (_) {
        // Sem a 1ª ocorrência a regra ficaria órfã (e outra seria criada ao
        // tentar de novo): desfaz a regra antes de devolver o erro.
        try {
          await r.deleteRecurrence(recurrence.id);
        } catch (_) {}
        rethrow;
      }
    });
  }

  /// Encerra uma recorrência e exclui as ocorrências indicadas (as futuras).
  Future<void> endRecurrence(Recurrence recurrence, {required List<String> deleteEntryIds}) => _run((r) async {
        await r.updateRecurrenceRule(recurrence.copyWith(isActive: false));
        await r.deleteEntries(deleteEntryIds);
      });
}
