import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/finance_widgets.dart';
import '../../domain/services/dashboard.dart';
import '../../domain/services/totals.dart';

const double kChartHeight = 210;
const Duration _anim = Duration(milliseconds: 350);

/// Topo "redondo" para o eixo Y (1, 2, 2,5, 5 × 10ⁿ).
double niceCeil(double v) {
  if (v <= 0) return 1;
  final exp = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
  final f = v / exp;
  final nf = f <= 1 ? 1 : f <= 2 ? 2 : f <= 2.5 ? 2.5 : f <= 5 ? 5 : 10;
  return nf * exp;
}

String _axisMoney(double reais) => Money((reais * 100).round()).formatCompact();

TextStyle _axisStyle(BuildContext context) => Theme.of(context).textTheme.labelSmall!.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: kTabularFigures,
    );

TextStyle _tooltipStyle(BuildContext context) => Theme.of(context).textTheme.bodySmall!.copyWith(
      color: Theme.of(context).colorScheme.surface,
      fontWeight: FontWeight.w600,
      fontFeatures: kTabularFigures,
    );

FlGridData _grid(BuildContext context, double interval) => FlGridData(
      show: true,
      drawVerticalLine: false,
      horizontalInterval: interval,
      getDrawingHorizontalLine: (_) => FlLine(color: Theme.of(context).colorScheme.outline, strokeWidth: 1),
    );

FlTitlesData _titles(
  BuildContext context, {
  required double interval,
  required String Function(int index) bottomLabel,
  required int count,
}) {
  final style = _axisStyle(context);
  final step = count > 8 ? 2 : 1;
  return FlTitlesData(
    topTitles: const AxisTitles(),
    rightTitles: const AxisTitles(),
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 68,
        interval: interval,
        getTitlesWidget: (value, meta) => SideTitleWidget(
          meta: meta,
          child: Text(_axisMoney(value), style: style),
        ),
      ),
    ),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 26,
        interval: 1,
        getTitlesWidget: (value, meta) {
          final i = value.round();
          if (i < 0 || i >= count || (count - 1 - i) % step != 0) return const SizedBox.shrink();
          return SideTitleWidget(meta: meta, child: Text(bottomLabel(i), style: style));
        },
      ),
    ),
  );
}

/// Legenda simples: ● Receitas  ● Despesas.
class ChartLegend extends StatelessWidget {
  const ChartLegend({super.key, required this.items});

  final List<(String, Color)> items;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Wrap(
      spacing: 16,
      runSpacing: 4,
      children: [
        for (final (label, color) in items)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Text(label, style: style),
            ],
          ),
      ],
    );
  }
}

/// Barras agrupadas de receitas × despesas por mês.
class IncomeExpenseChart extends StatelessWidget {
  const IncomeExpenseChart({super.key, required this.data});

  final List<MonthlyTotals> data;

  static bool hasData(List<MonthlyTotals> data) =>
      data.any((m) => !m.totals.income.isZero || !m.totals.expense.isZero);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final incomeColor = scheme.onSurface;
    final expenseColor = context.finance.chart[2];
    final top = niceCeil(data.fold<double>(
      0,
      (m, e) => math.max(m, math.max(e.totals.income.toChartValue(), e.totals.expense.toChartValue())),
    ));
    const radius = BorderRadius.vertical(top: Radius.circular(3));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: kChartHeight,
          child: BarChart(
            BarChartData(
              minY: 0,
              maxY: top,
              alignment: BarChartAlignment.spaceAround,
              gridData: _grid(context, top / 4),
              borderData: FlBorderData(show: false),
              titlesData: _titles(
                context,
                interval: top / 4,
                count: data.length,
                bottomLabel: (i) => kMonthShortPt[data[i].month.month - 1],
              ),
              barGroups: [
                for (var i = 0; i < data.length; i++)
                  BarChartGroupData(x: i, barsSpace: 4, barRods: [
                    BarChartRodData(
                      toY: data[i].totals.income.toChartValue(),
                      color: incomeColor,
                      width: 10,
                      borderRadius: radius,
                    ),
                    BarChartRodData(
                      toY: data[i].totals.expense.toChartValue(),
                      color: expenseColor,
                      width: 10,
                      borderRadius: radius,
                    ),
                  ]),
              ],
              barTouchData: BarTouchData(
                touchTooltipData: BarTouchTooltipData(
                  getTooltipColor: (_) => scheme.onSurface,
                  getTooltipItem: (group, groupIndex, rod, rodIndex) {
                    final t = data[groupIndex].totals;
                    final label = rodIndex == 0 ? 'Receitas' : 'Despesas';
                    final value = rodIndex == 0 ? t.income : t.expense;
                    return BarTooltipItem(
                      '${formatMonthShort(data[groupIndex].month)} · $label\n${value.format()}',
                      _tooltipStyle(context),
                    );
                  },
                ),
              ),
            ),
            duration: _anim,
          ),
        ),
        const SizedBox(height: 12),
        ChartLegend(items: [('Receitas', incomeColor), ('Despesas', expenseColor)]),
      ],
    );
  }
}

/// Linha de evolução mensal (patrimônio, investimentos).
class MonthlyLineChart extends StatelessWidget {
  const MonthlyLineChart({super.key, required this.points});

  final List<MonthValue> points;

  static bool hasData(List<MonthValue> points) => points.any((p) => !p.value.isZero);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = scheme.onSurface;
    final values = [for (final p in points) p.value.toChartValue()];
    final maxV = values.fold<double>(0, math.max);
    final minV = values.fold<double>(0, math.min);
    final top = maxV <= 0 ? 0.0 : niceCeil(maxV);
    final bottom = minV >= 0 ? 0.0 : -niceCeil(-minV);
    final span = (top - bottom) == 0 ? 1.0 : top - bottom;
    return SizedBox(
      height: kChartHeight,
      child: LineChart(
        LineChartData(
          minY: bottom,
          maxY: top == bottom ? bottom + 1 : top,
          minX: 0,
          maxX: math.max(1, points.length - 1).toDouble(),
          gridData: _grid(context, span / 4),
          borderData: FlBorderData(show: false),
          titlesData: _titles(
            context,
            interval: span / 4,
            count: points.length,
            bottomLabel: (i) => kMonthShortPt[points[i].month.month - 1],
          ),
          lineBarsData: [
            LineChartBarData(
              spots: [for (var i = 0; i < values.length; i++) FlSpot(i.toDouble(), values[i])],
              isCurved: true,
              curveSmoothness: 0.18,
              preventCurveOverShooting: true,
              color: color,
              barWidth: 2,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [color.withValues(alpha: 0.10), color.withValues(alpha: 0)],
                ),
              ),
            ),
          ],
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => scheme.onSurface,
              getTooltipItems: (spots) => [
                for (final s in spots)
                  LineTooltipItem(
                    '${formatMonthShort(points[s.x.round()].month)}\n${points[s.x.round()].value.format()}',
                    _tooltipStyle(context),
                  ),
              ],
            ),
          ),
        ),
        duration: _anim,
      ),
    );
  }
}

/// Barras do fluxo de caixa líquido por mês (positivo escuro, negativo vermelho).
class CashFlowChart extends StatelessWidget {
  const CashFlowChart({super.key, required this.points});

  final List<MonthValue> points;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final values = [for (final p in points) p.value.toChartValue()];
    final maxV = values.fold<double>(0, math.max);
    final minV = values.fold<double>(0, math.min);
    final top = maxV <= 0 ? 0.0 : niceCeil(maxV);
    final bottom = minV >= 0 ? 0.0 : -niceCeil(-minV);
    final span = (top - bottom) == 0 ? 1.0 : top - bottom;
    return SizedBox(
      height: kChartHeight,
      child: BarChart(
        BarChartData(
          minY: bottom,
          maxY: top == bottom ? bottom + 1 : top,
          alignment: BarChartAlignment.spaceAround,
          gridData: _grid(context, span / 4),
          borderData: FlBorderData(show: false),
          titlesData: _titles(
            context,
            interval: span / 4,
            count: points.length,
            bottomLabel: (i) => kMonthShortPt[points[i].month.month - 1],
          ),
          barGroups: [
            for (var i = 0; i < values.length; i++)
              BarChartGroupData(x: i, barRods: [
                BarChartRodData(
                  toY: values[i],
                  color: values[i] < 0 ? context.finance.negative : scheme.onSurface,
                  width: 14,
                  borderRadius: BorderRadius.circular(3),
                ),
              ]),
          ],
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => scheme.onSurface,
              getTooltipItem: (group, groupIndex, rod, rodIndex) => BarTooltipItem(
                '${formatMonthShort(points[groupIndex].month)}\n${points[groupIndex].value.format(showPlus: true)}',
                _tooltipStyle(context),
              ),
            ),
          ),
        ),
        duration: _anim,
      ),
    );
  }
}

/// Rosca de despesas por categoria, com legenda e percentuais.
class CategoryDonut extends StatelessWidget {
  const CategoryDonut({super.key, required this.slices});

  final List<CategorySlice> slices;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = [...context.finance.chart, theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.35)];
    final total = Money.sum(slices.map((s) => s.amount));
    final donut = SizedBox(
      width: 168,
      height: 168,
      child: Stack(
        alignment: Alignment.center,
        children: [
          PieChart(
            PieChartData(
              sectionsSpace: 2,
              centerSpaceRadius: 56,
              startDegreeOffset: -90,
              sections: [
                for (var i = 0; i < slices.length; i++)
                  PieChartSectionData(
                    value: slices[i].amount.toChartValue(),
                    color: palette[i % palette.length],
                    radius: 20,
                    showTitle: false,
                  ),
              ],
            ),
            duration: _anim,
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Total', style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              Text(
                total.formatCompact(),
                style: theme.textTheme.titleSmall?.copyWith(fontFeatures: kTabularFigures),
              ),
            ],
          ),
        ],
      ),
    );
    final legend = Column(
      children: [
        for (var i = 0; i < slices.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: palette[i % palette.length], shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(slices[i].label, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
                ),
                Text(
                  formatPercent(slices[i].amount.cents / total.cents * 100, decimals: 0),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontFeatures: kTabularFigures,
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 96,
                  child: MoneyText(slices[i].amount, textAlign: TextAlign.right, style: theme.textTheme.bodySmall),
                ),
              ],
            ),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, c) => c.maxWidth >= 440
          ? Row(children: [donut, const SizedBox(width: 24), Expanded(child: legend)])
          : Column(children: [donut, const SizedBox(height: 16), legend]),
    );
  }
}
