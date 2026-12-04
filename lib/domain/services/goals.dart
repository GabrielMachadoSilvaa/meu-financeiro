import 'dart:math' as math;

import '../../core/money/money.dart';
import '../models/entities.dart';

/// Andamento de uma meta financeira.
class GoalProgress {
  const GoalProgress({
    required this.goal,
    required this.current,
    this.monthsLeft,
    this.monthlyNeeded,
  });

  final Goal goal;

  /// Quanto já foi acumulado (saldo da conta vinculada ou soma dos aportes).
  final Money current;

  /// Meses até a data-alvo (null sem data ou com prazo vencido).
  final int? monthsLeft;

  /// Quanto guardar por mês para chegar na data-alvo (arredondado para cima).
  final Money? monthlyNeeded;

  Money get target => goal.target;
  Money get remaining => current >= target ? Money.zero : target - current;
  bool get isCompleted => current >= target;

  /// Fração concluída entre 0 e 1.
  double get fraction =>
      target.isZero ? 0 : (current.cents / target.cents).clamp(0, 1).toDouble();
}

class GoalService {
  const GoalService._();

  static GoalProgress progress(
    Goal goal, {
    required Iterable<GoalContribution> contributions,
    required Map<String, Money> accountBalances,
    required DateTime today,
  }) {
    final Money current;
    if (goal.accountId != null && accountBalances.containsKey(goal.accountId)) {
      current = accountBalances[goal.accountId]!;
    } else {
      current = Money.sum(contributions.where((c) => c.goalId == goal.id).map((c) => c.amount));
    }

    int? monthsLeft;
    Money? monthlyNeeded;
    final targetOn = goal.targetOn;
    if (targetOn != null && targetOn.isAfter(today)) {
      monthsLeft = math.max(1, (targetOn.year - today.year) * 12 + targetOn.month - today.month);
      final remaining = current >= goal.target ? 0 : (goal.target - current).cents;
      monthlyNeeded = Money((remaining + monthsLeft - 1) ~/ monthsLeft);
    }
    return GoalProgress(
      goal: goal,
      current: current,
      monthsLeft: monthsLeft,
      monthlyNeeded: monthlyNeeded,
    );
  }
}
