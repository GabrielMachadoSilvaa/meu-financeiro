import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/money.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/finance_widgets.dart';
import '../../core/widgets/form_fields.dart';
import '../../data/finance_store.dart';
import '../../domain/models/report.dart';
import '../../domain/services/reports.dart';
import '../../core/files/file_providers.dart';
import 'report_export.dart';

/// Escolhas da central de relatórios (ficam guardadas enquanto o app está aberto).
@immutable
class ReportFilter {
  const ReportFilter({
    this.kind = ReportKind.monthlyExpense,
    this.preset = PeriodPreset.thisMonth,
    this.custom,
    this.compare = ComparisonMode.previousPeriod,
  });

  final ReportKind kind;
  final PeriodPreset preset;

  /// Intervalo escolhido no calendário (usado quando [preset] é personalizado).
  final ReportPeriod? custom;
  final ComparisonMode compare;

  ReportPeriod period(DateTime today) =>
      preset.resolve(today) ?? custom ?? PeriodPreset.thisMonth.resolve(today)!;

  ReportFilter copyWith({ReportKind? kind, PeriodPreset? preset, ReportPeriod? custom, ComparisonMode? compare}) =>
      ReportFilter(
        kind: kind ?? this.kind,
        preset: preset ?? this.preset,
        custom: custom ?? this.custom,
        compare: compare ?? this.compare,
      );
}

class ReportFilterController extends Notifier<ReportFilter> {
  @override
  ReportFilter build() => const ReportFilter();

  void change(ReportFilter filter) => state = filter;
}

final reportFilterProvider =
    NotifierProvider<ReportFilterController, ReportFilter>(ReportFilterController.new);

IconData reportIcon(ReportKind kind) => switch (kind) {
      ReportKind.monthlyIncome => Icons.south_west_rounded,
      ReportKind.monthlyExpense => Icons.north_east_rounded,
      ReportKind.expenseByCategory => Icons.pie_chart_outline_rounded,
      ReportKind.cashFlow => Icons.swap_vert_rounded,
      ReportKind.netWorth => Icons.account_balance_wallet_outlined,
      ReportKind.investments => Icons.show_chart_rounded,
      ReportKind.cards => Icons.credit_card_outlined,
      ReportKind.pendingBills => Icons.event_note_outlined,
      ReportKind.comparison => Icons.compare_arrows_rounded,
    };

/// Central de relatórios: escolha do relatório e do período, visualização e
/// exportação em PDF, Excel e CSV.
class ReportsPage extends ConsumerWidget {
  const ReportsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(financeStoreProvider);
    final today = ref.watch(todayProvider);
    final filter = ref.watch(reportFilterProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Relatórios')),
      body: store.when(
        loading: () => const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        error: (_, _) => Center(
          child: OutlinedButton(
            onPressed: () => ref.read(financeStoreProvider.notifier).reload(),
            child: const Text('Tentar novamente'),
          ),
        ),
        data: (s) {
          final report = ReportService.build(
            filter.kind,
            s,
            filter.period(today),
            today: today,
            compare: filter.compare,
          );
          return LayoutBuilder(builder: (context, c) {
            final wide = c.maxWidth >= 960;
            final view = _ReportView(report: report, filter: filter, showKindPicker: !wide);
            if (!wide) return view;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 280, child: _ReportMenu(selected: filter.kind)),
                Expanded(child: view),
              ],
            );
          });
        },
      ),
    );
  }
}

/// Lista dos relatórios (no computador, ao lado do relatório aberto).
class _ReportMenu extends ConsumerWidget {
  const _ReportMenu({required this.selected});

  final ReportKind selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 0, 32),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Text(
            'Central de relatórios',
            style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
        Card(
          child: Column(
            children: [
              for (final k in ReportKind.values)
                ListTile(
                  leading: Icon(reportIcon(k), size: 20),
                  title: Text(k.title),
                  selected: k == selected,
                  onTap: () {
                    final n = ref.read(reportFilterProvider.notifier);
                    n.change(ref.read(reportFilterProvider).copyWith(kind: k));
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ReportView extends ConsumerStatefulWidget {
  const _ReportView({required this.report, required this.filter, required this.showKindPicker});

  final Report report;
  final ReportFilter filter;
  final bool showKindPicker;

  @override
  ConsumerState<_ReportView> createState() => _ReportViewState();
}

class _ReportViewState extends ConsumerState<_ReportView> {
  ExportFormat? _busy;

  ReportFilterController get _filters => ref.read(reportFilterProvider.notifier);

  Future<void> _export(ExportFormat format) async {
    setState(() => _busy = format);
    try {
      final name = await exportReport(ref.read(fileSaverProvider), widget.report, format);
      if (mounted) showMessage(context, 'Arquivo gerado: $name');
    } on UnsupportedError catch (e) {
      if (mounted) showMessage(context, e.message ?? 'Exportação indisponível neste aparelho.');
    } catch (e) {
      debugPrint('Falha ao exportar ${format.label}: $e');
      if (mounted) showMessage(context, 'Não foi possível gerar o arquivo ${format.label}. Tente de novo.');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _pickRange(ReportPeriod current) async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
      initialDateRange: DateTimeRange(
        start: DateTime(current.from.year, current.from.month, current.from.day),
        end: DateTime(current.to.year, current.to.month, current.to.day),
      ),
      locale: const Locale('pt', 'BR'),
      helpText: 'Período do relatório',
      saveText: 'Aplicar',
    );
    if (picked == null) return;
    _filters.change(widget.filter.copyWith(
      preset: PeriodPreset.custom,
      custom: ReportPeriod(picked.start, picked.end),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = widget.report;
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        _filtersCard(context),
        const SizedBox(height: 20),
        Text(r.title, style: theme.textTheme.titleLarge),
        const SizedBox(height: 2),
        Text(r.kind.description, style: muted),
        const SizedBox(height: 6),
        Text(
          'Período: ${r.period.label}${r.comparedTo == null ? '' : ' · comparado com ${r.comparedTo!.label}'}',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
        if (r.facts.isNotEmpty) ...[_FactsGrid(facts: r.facts), const SizedBox(height: 12)],
        if (r.bars.isNotEmpty) ...[
          SectionCard(title: r.barsTitle ?? 'Gráfico', child: _Bars(bars: r.bars)),
          const SizedBox(height: 12),
        ],
        for (final s in r.sections) ...[
          SectionCard(
            title: s.title,
            child: s.rows.isEmpty ? EmptyHint(text: s.emptyText, height: 72) : _ReportTable(section: s),
          ),
          const SizedBox(height: 12),
        ],
        if (r.notes.isNotEmpty) _Notes(notes: r.notes),
      ],
    );
  }

  Widget _filtersCard(BuildContext context) {
    final theme = Theme.of(context);
    final f = widget.filter;
    final period = f.period(ref.watch(todayProvider));
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(builder: (context, c) {
          final fieldWidth = math.min(300.0, c.maxWidth);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (widget.showKindPicker)
                    SizedBox(
                      width: fieldWidth,
                      child: DropdownButtonFormField<ReportKind>(
                        key: ValueKey('relatorio-${f.kind.name}'),
                        initialValue: f.kind,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Relatório'),
                        items: [
                          for (final k in ReportKind.values)
                            DropdownMenuItem(value: k, child: Text(k.title, overflow: TextOverflow.ellipsis)),
                        ],
                        onChanged: (k) => k == null ? null : _filters.change(f.copyWith(kind: k)),
                      ),
                    ),
                  SizedBox(
                    width: fieldWidth,
                    child: DropdownButtonFormField<PeriodPreset>(
                      key: ValueKey('periodo-${f.preset.name}'),
                      initialValue: f.preset,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Período'),
                      items: [for (final p in PeriodPreset.values) DropdownMenuItem(value: p, child: Text(p.label))],
                      onChanged: (p) {
                        if (p == null) return;
                        _filters.change(p == PeriodPreset.custom
                            ? f.copyWith(preset: p, custom: f.custom ?? period)
                            : f.copyWith(preset: p));
                      },
                    ),
                  ),
                  if (f.preset == PeriodPreset.custom)
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: fieldWidth),
                      child: OutlinedButton.icon(
                        onPressed: () => _pickRange(period),
                        icon: const Icon(Icons.date_range_rounded, size: 18),
                        label: Text(period.label, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  if (f.kind == ReportKind.comparison)
                    SizedBox(
                      width: fieldWidth,
                      child: DropdownButtonFormField<ComparisonMode>(
                        key: ValueKey('comparar-${f.compare.name}'),
                        initialValue: f.compare,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Comparar com'),
                        items: [
                          for (final m in ComparisonMode.values)
                            DropdownMenuItem(value: m, child: Text(m.label, overflow: TextOverflow.ellipsis)),
                        ],
                        onChanged: (m) => m == null ? null : _filters.change(f.copyWith(compare: m)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text(
                      'Exportar',
                      style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                  for (final x in ExportFormat.values)
                    OutlinedButton.icon(
                      onPressed: _busy == null ? () => _export(x) : null,
                      icon: _busy == x
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : Icon(x.icon, size: 18),
                      label: Text(x.label),
                    ),
                ],
              ),
            ],
          );
        }),
      ),
    );
  }
}

/// Indicadores do topo, em grade (2 colunas no celular, até 4 no computador).
class _FactsGrid extends StatelessWidget {
  const _FactsGrid({required this.facts});

  final List<ReportFact> facts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(builder: (context, c) {
      final columns = c.maxWidth >= 900 ? 4 : (c.maxWidth >= 560 ? 3 : 2);
      const gap = 12.0;
      final width = (c.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final f in facts)
            SizedBox(
              width: width,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        f.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        formatReportValue(f.value, f.type),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontFeatures: kTabularFigures,
                          color: f.value is Money && (f.value as Money).isNegative ? context.finance.negative : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    });
  }
}

/// Barras horizontais simples: rótulo e valor em cima, barra embaixo.
class _Bars extends StatelessWidget {
  const _Bars({required this.bars});

  final List<ReportBar> bars;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final max = bars.fold<int>(0, (m, b) => math.max(m, b.value.cents.abs()));
    return Column(
      children: [
        for (final b in bars)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(b.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
                    ),
                    const SizedBox(width: 8),
                    MoneyText(b.value, colorize: b.value.isNegative, style: theme.textTheme.bodySmall),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: max == 0 ? 0 : b.value.cents.abs() / max,
                    minHeight: 8,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                    color: b.value.isNegative ? context.finance.negative : theme.colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Tabela do relatório. Rola na horizontal no celular; mostra até 100 linhas
/// (o arquivo exportado traz todas).
class _ReportTable extends StatelessWidget {
  const _ReportTable({required this.section});

  final ReportSection section;

  static const maxRows = 100;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cols = section.columns;

    Widget cell(Object? value, ReportColumn col, {bool bold = false}) => ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: Text(
            formatReportValue(value, col.type),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: bold ? FontWeight.w600 : null,
              fontFeatures: kTabularFigures,
              color: value is Money && value.isNegative ? context.finance.negative : null,
            ),
          ),
        );

    final table = DataTable(
      columnSpacing: 24,
      horizontalMargin: 4,
      headingRowHeight: 40,
      dataRowMinHeight: 36,
      dataRowMaxHeight: 40,
      headingTextStyle: theme.textTheme.labelMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w600,
      ),
      dataTextStyle: theme.textTheme.bodyMedium,
      columns: [for (final c in cols) DataColumn(label: Text(c.label), numeric: c.isNumeric)],
      rows: [
        for (final row in section.rows.take(maxRows))
          DataRow(cells: [for (var i = 0; i < cols.length; i++) DataCell(cell(row[i], cols[i]))]),
        if (section.total != null)
          DataRow(
            color: WidgetStatePropertyAll(theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6)),
            cells: [for (var i = 0; i < cols.length; i++) DataCell(cell(section.total![i], cols[i], bold: true))],
          ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: table),
        if (section.rows.length > maxRows)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Mostrando as primeiras $maxRows de ${section.rows.length} linhas. O arquivo exportado traz todas.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

class _Notes extends StatelessWidget {
  const _Notes({required this.notes});

  final List<String> notes;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final n in notes)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline_rounded, size: 14, color: theme.colorScheme.onSurfaceVariant),
                  const SizedBox(width: 6),
                  Expanded(child: Text(n, style: style)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
