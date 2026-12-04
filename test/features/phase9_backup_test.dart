import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:meu_financeiro/core/files/file_providers.dart';
import 'package:meu_financeiro/core/theme/app_theme.dart';
import 'package:meu_financeiro/data/backup/backup_document.dart';
import 'package:meu_financeiro/data/finance_store.dart';
import 'package:meu_financeiro/domain/models/snapshot.dart';
import 'package:meu_financeiro/features/settings/backup_section.dart';

import '../data/backup_fixture.dart';

class _FakeStore extends FinanceStore {
  final restored = <BackupDocument>[];
  Object? failRestore;

  @override
  Future<FinanceSnapshot> build() async => FinanceSnapshot.empty;

  @override
  Future<BackupDocument> exportBackup() async => BackupDocument.fromJson(sampleBackup());

  @override
  Future<Map<String, int>> restoreBackup(BackupDocument doc) async {
    if (failRestore != null) throw failRestore!;
    restored.add(doc);
    return doc.counts;
  }
}

class _Saved {
  _Saved(this.bytes, this.fileName, this.mimeType);
  final Uint8List bytes;
  final String fileName;
  final String mimeType;
}

class _Harness {
  final store = _FakeStore();
  final saved = <_Saved>[];
}

Future<_Harness> _pump(WidgetTester tester, {Future<PickedTextFile?> Function()? pick}) async {
  tester.view.physicalSize = const Size(375, 812) * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final h = _Harness();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      financeStoreProvider.overrideWith(() => h.store),
      fileSaverProvider.overrideWithValue((bytes, {required fileName, required mimeType}) async {
        h.saved.add(_Saved(bytes, fileName, mimeType));
      }),
      textFilePickerProvider.overrideWithValue(
        ({required accept}) => pick?.call() ?? Future.value(PickedTextFile('backup.json', jsonEncode(sampleBackup()))),
      ),
    ],
    child: MaterialApp(
      theme: AppTheme.light(),
      home: const Scaffold(body: SingleChildScrollView(child: Card(child: BackupCard()))),
    ),
  ));
  await tester.pumpAndSettle();
  return h;
}

void main() {
  test('nome do arquivo e data no horário de Brasília', () {
    final utc = DateTime.utc(2026, 12, 3, 17, 30);
    expect(backupFileName(utc), 'meu-financeiro_backup_2026-12-03_1430.json');
    expect(backupFileName(utc, suffix: '_x'), 'meu-financeiro_backup_2026-12-03_1430_x.json');
    expect(formatBackupInstant(utc), '03/12/2026 às 14:30');
    // 01h UTC ainda é o dia anterior em Brasília.
    expect(formatBackupInstant(DateTime.utc(2027, 1, 1, 1, 5)), '31/12/2026 às 22:05');
  });

  testWidgets('baixar backup entrega o JSON completo', (tester) async {
    final h = await _pump(tester);
    await tester.tap(find.text('Baixar backup'));
    await tester.pumpAndSettle();
    final file = h.saved.single;
    expect(file.fileName, 'meu-financeiro_backup_2026-12-03_1430.json');
    expect(file.mimeType, 'application/json');
    expect(BackupDocument.parse(utf8.decode(file.bytes)).totalRecords, 9);
    expect(find.textContaining('Backup salvo: meu-financeiro_backup_2026-12-03_1430.json (9 registros)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('restaurar: mostra o resumo, baixa os dados atuais antes e restaura', (tester) async {
    final h = await _pump(tester);
    await tester.tap(find.text('Restaurar backup'));
    await tester.pumpAndSettle();
    expect(find.text('Restaurar backup?'), findsOneWidget);
    expect(find.text('Gerado em 03/12/2026 às 14:30'), findsOneWidget);
    expect(find.text('Lançamentos'), findsOneWidget);
    expect(find.text('Recorrências'), findsNothing, reason: 'tabelas vazias não aparecem');
    expect(find.textContaining('não pode ser desfeito'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'diálogo cabe no celular');

    await tester.tap(find.widgetWithText(FilledButton, 'Restaurar'));
    await tester.pumpAndSettle();
    expect(h.saved.single.fileName, 'meu-financeiro_backup_2026-12-03_1430_antes-da-restauracao.json');
    expect(h.store.restored.single.totalRecords, 9);
    expect(find.text('Backup restaurado: 9 registros no banco.'), findsOneWidget);
  });

  testWidgets('desmarcar "Baixar antes" restaura sem baixar nada', (tester) async {
    final h = await _pump(tester);
    await tester.tap(find.text('Restaurar backup'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Baixar antes um backup dos dados atuais'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Restaurar'));
    await tester.pumpAndSettle();
    expect(h.saved, isEmpty);
    expect(h.store.restored, hasLength(1));
  });

  testWidgets('cancelar no diálogo ou no seletor não altera nada', (tester) async {
    final h = await _pump(tester);
    await tester.tap(find.text('Restaurar backup'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(h.saved, isEmpty);
    expect(h.store.restored, isEmpty);

    final h2 = await _pump(tester, pick: () async => null);
    await tester.tap(find.text('Restaurar backup'));
    await tester.pumpAndSettle();
    expect(find.text('Restaurar backup?'), findsNothing);
    expect(h2.store.restored, isEmpty);
  });

  testWidgets('arquivo que não é backup: explica o motivo e não restaura', (tester) async {
    final h = await _pump(tester, pick: () async => const PickedTextFile('planilha.json', '{"nome": "outra coisa"}'));
    await tester.tap(find.text('Restaurar backup'));
    await tester.pumpAndSettle();
    expect(find.text('Este arquivo não pode ser restaurado'), findsOneWidget);
    expect(find.text('Este arquivo não é um backup do Meu Financeiro.'), findsOneWidget);
    expect(h.store.restored, isEmpty);
  });

  testWidgets('falha no banco: avisa que nada foi alterado', (tester) async {
    final h = await _pump(tester);
    h.store.failRestore = Exception('rede caiu');
    await tester.tap(find.text('Restaurar backup'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Restaurar'));
    await tester.pumpAndSettle();
    expect(find.text('A restauração não foi feita'), findsOneWidget);
    expect(find.textContaining('Nada foi alterado'), findsOneWidget);
  });

  testWidgets('fora da Web, escolher arquivo avisa que só funciona na Web', (tester) async {
    await _pump(tester, pick: () async => throw UnsupportedError('Escolher arquivos só funciona na versão Web do app.'));
    await tester.tap(find.text('Restaurar backup'));
    await tester.pumpAndSettle();
    expect(find.textContaining('só funciona na versão Web'), findsOneWidget);
  });
}
