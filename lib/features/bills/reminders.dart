import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../../core/notifications/browser_notifier.dart';
import '../../data/finance_store.dart';
import '../../domain/models/snapshot.dart';
import '../../domain/services/bills.dart';
import '../../domain/services/totals.dart';

/// Quantos compromissos pedem atenção (atrasados, hoje ou dentro do prazo de lembrete).
final attentionCountProvider = Provider<int>((ref) {
  final s = ref.watch(financeStoreProvider).value;
  if (s == null) return 0;
  return attentionCount(s, today: ref.watch(todayProvider), reminderDays: s.settings.billReminderDays);
});

/// Texto do lembrete diário (null quando não há nada a avisar).
(String, String)? reminderMessage(FinanceSnapshot s, DateTime today) {
  final days = s.settings.billReminderDays;
  final pay = payables(s, today: today, reminderDays: days).where((c) => c.needsAttention).toList();
  final rec = receivables(s, today: today, reminderDays: days).where((c) => c.needsAttention).toList();
  if (pay.isEmpty && rec.isEmpty) return null;
  final overdue = pay.where((c) => c.state == BillState.overdue).toList();
  final soon = pay.where((c) => c.state != BillState.overdue).toList();
  String sum(List<Commitment> l) => Money.sum(l.map((c) => c.amount)).format();
  final lines = [
    if (overdue.isNotEmpty) 'Atrasadas: ${overdue.length} (${sum(overdue)})',
    if (soon.isNotEmpty) 'A pagar em até $days dias: ${soon.length} (${sum(soon)})',
    if (rec.isNotEmpty) 'A receber: ${rec.length} (${sum(rec)})',
  ];
  final n = pay.length + rec.length;
  return ('Meu Financeiro: $n ${n == 1 ? 'conta pede' : 'contas pedem'} atenção', lines.join('\n'));
}

/// Mostra, uma vez por dia e só se autorizado, o lembrete no navegador.
class ReminderWatcher extends ConsumerStatefulWidget {
  const ReminderWatcher({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<ReminderWatcher> createState() => _ReminderWatcherState();
}

class _ReminderWatcherState extends ConsumerState<ReminderWatcher> {
  @override
  void initState() {
    super.initState();
    ref.listenManual(financeStoreProvider, (_, next) {
      final s = next.value;
      if (s == null) return;
      final today = ref.read(todayProvider);
      final key = toDbDate(today);
      if (!BrowserNotifier.enabled || BrowserNotifier.permission != 'granted') return;
      if (BrowserNotifier.lastNotifiedDay == key) return;
      final message = reminderMessage(s, today);
      if (message == null) return;
      BrowserNotifier.show(message.$1, message.$2);
      BrowserNotifier.lastNotifiedDay = key;
    }, fireImmediately: true);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
