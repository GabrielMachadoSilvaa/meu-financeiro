import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_financeiro/core/dates/dates.dart';
import 'package:meu_financeiro/core/theme/app_theme.dart';
import 'package:meu_financeiro/data/finance_store.dart';
import 'package:meu_financeiro/domain/models/report.dart';
import 'package:meu_financeiro/domain/models/snapshot.dart';
import 'package:meu_financeiro/core/files/file_providers.dart';
import 'package:meu_financeiro/features/reports/reports_page.dart';

import '../domain/helpers.dart';
import '../domain/report_scenario.dart';

class _FakeStore extends FinanceStore {
  _FakeStore(this.snapshot);
  final FinanceSnapshot snapshot;

  @override
  Future<FinanceSnapshot> build() async => snapshot;
}

class _Saved {
  _Saved(this.bytes, this.fileName, this.mimeType);
  final Uint8List bytes;
  final String fileName;
  final String mimeType;
}

/// A lista vertical do relatório aberto (no computador, a do menu vem antes).
final _reportList =
    find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last;

Future<(ProviderContainer, List<_Saved>)> _pump(
  WidgetTester tester,
  Size size, {
  FinanceSnapshot? snapshot,
  ReportFilter? filter,
  bool fakeSaver = true,
  double dpr = 2,
}) async {
  tester.view.physicalSize = size * dpr;
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
  final saved = <_Saved>[];
  await tester.pumpWidget(ProviderScope(
    overrides: [
      financeStoreProvider.overrideWith(() => _FakeStore(snapshot ?? scenario())),
      todayProvider.overrideWithValue(today),
      if (fakeSaver)
        fileSaverProvider.overrideWithValue((bytes, {required fileName, required mimeType}) async {
          saved.add(_Saved(bytes, fileName, mimeType));
        }),
    ],
    child: MaterialApp(theme: AppTheme.light(), home: const ReportsPage()),
  ));
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(tester.element(find.byType(ReportsPage)));
  if (filter != null) {
    container.read(reportFilterProvider.notifier).change(filter);
    await tester.pumpAndSettle();
  }
  return (container, saved);
}

/// Rola o relatório inteiro, para montar (e checar) todas as tabelas.
Future<void> _scrollAll(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.drag(_reportList, const Offset(0, -500));
    await tester.pump();
    expect(tester.takeException(), isNull);
  }
}

final _threeMonths = ReportPeriod(date(2026, 11, 1), date(2027, 1, 31));

void main() {
  for (final (name, size) in [('celular', const Size(375, 812)), ('computador', const Size(1280, 900))]) {
    testWidgets('os 9 relatórios abrem sem transbordar ($name)', (tester) async {
      final (container, _) = await _pump(tester, size);
      for (final kind in ReportKind.values) {
        container.read(reportFilterProvider.notifier).change(
              ReportFilter(kind: kind, preset: PeriodPreset.custom, custom: _threeMonths),
            );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: kind.title);
        expect(find.text(kind.description), findsOneWidget);
        expect(find.textContaining('Período: 01/11/2026 a 31/01/2027'), findsOneWidget);
        await _scrollAll(tester);
        await tester.drag(_reportList, const Offset(0, 30000));
        await tester.pumpAndSettle();
      }
    });
  }

  testWidgets('padrão: despesas do mês atual, com os números do cenário', (tester) async {
    await _pump(tester, const Size(1280, 900));
    expect(find.text('Despesas mensais'), findsWidgets);
    expect(find.text('Período: 01/12/2026 a 31/12/2026'), findsOneWidget);
    expect(find.text('Total de despesas'), findsOneWidget);
    expect(find.text('R\$ 1.700,00'), findsWidgets);
    expect(find.text('Fone (1/2)'), findsOneWidget);
  });

  testWidgets('celular: escolher relatório e período pelos campos', (tester) async {
    await _pump(tester, const Size(375, 812));
    await tester.tap(find.byType(DropdownButtonFormField<ReportKind>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fluxo de caixa').last);
    await tester.pumpAndSettle();
    expect(find.text('O que entrou e saiu das contas, pela data de pagamento.'), findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<PeriodPreset>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mês passado').last);
    await tester.pumpAndSettle();
    expect(find.text('Período: 01/11/2026 a 30/11/2026'), findsOneWidget);

    // Personalizado parte do período atual e mostra o botão do calendário.
    await tester.tap(find.byType(DropdownButtonFormField<PeriodPreset>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Personalizado').last);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(OutlinedButton, '01/11/2026 a 30/11/2026'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('computador: menu lateral troca o relatório; comparativo mostra "Comparar com"', (tester) async {
    await _pump(tester, const Size(1280, 900));
    expect(find.byType(DropdownButtonFormField<ReportKind>), findsNothing, reason: 'no computador o menu fica ao lado');
    expect(find.text('Comparar com'), findsNothing);
    await tester.tap(find.widgetWithText(ListTile, 'Comparativo entre períodos'));
    await tester.pumpAndSettle();
    expect(find.text('Comparar com'), findsOneWidget);
    expect(find.text('Período: 01/12/2026 a 31/12/2026 · comparado com 01/11/2026 a 30/11/2026'), findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<ComparisonMode>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mesmo período do ano anterior').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('comparado com 01/12/2025 a 31/12/2025'), findsOneWidget);
  });

  testWidgets('exportar CSV e Excel entrega o arquivo com nome e tipo certos', (tester) async {
    final (_, saved) = await _pump(tester, const Size(1280, 900));
    await tester.tap(find.widgetWithText(OutlinedButton, 'CSV'));
    await tester.pumpAndSettle();
    expect(saved.single.fileName, 'meu-financeiro_despesas-mensais_2026-12.csv');
    expect(saved.single.mimeType, startsWith('text/csv'));
    expect(utf8.decode(saved.single.bytes.sublist(3)), contains('Total de despesas;1700,00'));
    expect(find.text('Arquivo gerado: meu-financeiro_despesas-mensais_2026-12.csv'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Excel'));
    await tester.pumpAndSettle();
    expect(saved.last.fileName, 'meu-financeiro_despesas-mensais_2026-12.xlsx');
    expect(saved.last.bytes.take(2), [0x50, 0x4B]);
  });

  testWidgets('exportar PDF carrega a fonte do app e gera o arquivo', (tester) async {
    final (_, saved) = await _pump(tester, const Size(1280, 900));
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(OutlinedButton, 'PDF'));
      for (var i = 0; i < 50 && saved.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    });
    await tester.pumpAndSettle();
    expect(saved.single.fileName, 'meu-financeiro_despesas-mensais_2026-12.pdf');
    expect(latin1.decode(saved.single.bytes.sublist(0, 5)), '%PDF-');
    expect(find.text('Arquivo gerado: meu-financeiro_despesas-mensais_2026-12.pdf'), findsOneWidget);
  });

  testWidgets('fora da Web, exportar avisa que só funciona na Web', (tester) async {
    await _pump(tester, const Size(1280, 900), fakeSaver: false);
    await tester.tap(find.widgetWithText(OutlinedButton, 'CSV'));
    await tester.pumpAndSettle();
    expect(find.textContaining('só funciona na versão Web'), findsOneWidget);
  });

  testWidgets('tabela longa mostra 100 linhas e avisa que o arquivo traz todas', (tester) async {
    final snapshot = FinanceSnapshot(
      accounts: [account('A')],
      entries: [for (var i = 0; i < 130; i++) expense('${i + 1},00', date(2026, 12, 1 + i % 28))],
    );
    await _pump(tester, const Size(1280, 900), snapshot: snapshot);
    await tester.scrollUntilVisible(
      find.text('Mostrando as primeiras 100 de 130 linhas. O arquivo exportado traz todas.'),
      600,
      scrollable: _reportList,
    );
    expect(tester.takeException(), isNull);
  });
}
