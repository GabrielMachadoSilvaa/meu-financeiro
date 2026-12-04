import 'package:material_ui/material_ui.dart';

import '../dates/dates.dart';

/// ‹ Dezembro de 2026 › com atalho para voltar ao mês atual.
class MonthNavigator extends StatelessWidget {
  const MonthNavigator({
    super.key,
    required this.month,
    required this.currentMonth,
    required this.onChanged,
  });

  final DateTime month;
  final DateTime currentMonth;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final label = formatMonthYear(month);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Mês anterior',
          icon: const Icon(Icons.chevron_left_rounded),
          onPressed: () => onChanged(addMonths(month, -1, anchorDay: 1)),
        ),
        Flexible(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Text(
              '${label[0].toUpperCase()}${label.substring(1)}',
              key: ValueKey(month),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Próximo mês',
          icon: const Icon(Icons.chevron_right_rounded),
          onPressed: () => onChanged(addMonths(month, 1, anchorDay: 1)),
        ),
        if (month != currentMonth)
          TextButton(onPressed: () => onChanged(currentMonth), child: const Text('Mês atual')),
      ],
    );
  }
}
