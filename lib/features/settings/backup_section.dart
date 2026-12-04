import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates/clock.dart';
import '../../core/files/file_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/form_fields.dart';
import '../../data/backup/backup_document.dart';
import '../../data/db_errors.dart';
import '../../data/finance_store.dart';

String _two(int v) => v.toString().padLeft(2, '0');

/// `03/12/2026 às 14:30` (horário de Brasília).
String formatBackupInstant(DateTime utc) {
  final t = SaoPauloClock.at(utc);
  return '${_two(t.day)}/${_two(t.month)}/${t.year} às ${_two(t.hour)}:${_two(t.minute)}';
}

/// `meu-financeiro_backup_2026-12-03_1430.json` (horário de Brasília).
String backupFileName(DateTime utc, {String suffix = ''}) {
  final t = SaoPauloClock.at(utc);
  return 'meu-financeiro_backup_${t.year}-${_two(t.month)}-${_two(t.day)}_${_two(t.hour)}${_two(t.minute)}$suffix.json';
}

String _errorText(Object e) => switch (e) {
      BackupFormatException(:final message) => message,
      FilePickException(:final message) => message,
      UnsupportedError(:final message) => message ?? 'Indisponível neste aparelho.',
      _ => dbErrorMessage(e),
    };

/// Backup completo em JSON e restauração (tudo ou nada).
class BackupCard extends ConsumerStatefulWidget {
  const BackupCard({super.key});

  @override
  ConsumerState<BackupCard> createState() => _BackupCardState();
}

class _BackupCardState extends ConsumerState<BackupCard> {
  /// 'backup' ou 'restore' enquanto trabalha.
  String? _busy;

  FinanceStore get _store => ref.read(financeStoreProvider.notifier);

  /// Gera o backup no banco e entrega o arquivo para salvar.
  Future<(BackupDocument, String)> _saveBackup({String suffix = ''}) async {
    final doc = await _store.exportBackup();
    final name = backupFileName(doc.createdAt, suffix: suffix);
    await ref.read(fileSaverProvider)(doc.toBytes(), fileName: name, mimeType: 'application/json');
    return (doc, name);
  }

  Future<void> _backup() async {
    setState(() => _busy = 'backup');
    try {
      final (doc, name) = await _saveBackup();
      if (mounted) {
        showMessage(context, 'Backup salvo: $name (${doc.totalRecords} registros). Guarde-o em local seguro.');
      }
    } catch (e) {
      if (mounted) showMessage(context, 'Não foi possível gerar o backup. ${_errorText(e)}');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _restore() async {
    final PickedTextFile? file;
    try {
      file = await ref.read(textFilePickerProvider)(accept: '.json,application/json');
    } catch (e) {
      if (mounted) showMessage(context, _errorText(e));
      return;
    }
    if (file == null || !mounted) return;

    final BackupDocument doc;
    try {
      doc = BackupDocument.parse(file.text);
    } on BackupFormatException catch (e) {
      await _alert('Este arquivo não pode ser restaurado', e.message);
      return;
    }
    if (!mounted) return;

    final saveCurrentFirst = await _confirm(file.name, doc);
    if (saveCurrentFirst == null || !mounted) return;

    setState(() => _busy = 'restore');
    Object? failure;
    Map<String, int>? counts;
    try {
      if (saveCurrentFirst) await _saveBackup(suffix: '_antes-da-restauracao');
      counts = await _store.restoreBackup(doc);
    } catch (e) {
      failure = e;
    }
    if (!mounted) return;
    setState(() => _busy = null);
    if (failure != null) {
      await _alert(
        'A restauração não foi feita',
        '${_errorText(failure)}\n\nNada foi alterado: seus dados continuam como estavam.',
      );
    } else {
      final total = counts!.values.fold(0, (a, b) => a + b);
      showMessage(context, 'Backup restaurado: $total ${total == 1 ? 'registro' : 'registros'} no banco.');
    }
  }

  Future<void> _alert(String title, String message) => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Entendi'))],
        ),
      );

  /// Pede confirmação. Devolve null se cancelar; senão, se deve salvar antes
  /// um backup dos dados atuais.
  Future<bool?> _confirm(String fileName, BackupDocument doc) => showDialog<bool>(
        context: context,
        builder: (context) {
          var saveFirst = true;
          final theme = Theme.of(context);
          final counts = doc.counts;
          return StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
              title: const Text('Restaurar backup?'),
              content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Arquivo: $fileName', style: theme.textTheme.bodySmall),
                      Text('Gerado em ${formatBackupInstant(doc.createdAt)}', style: theme.textTheme.bodySmall),
                      const SizedBox(height: 12),
                      for (final t in BackupDocument.tableNames)
                        if (counts[t]! > 0)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              children: [
                                Expanded(child: Text(BackupDocument.tableLabels[t]!)),
                                Text('${counts[t]}', style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
                              ],
                            ),
                          ),
                      const SizedBox(height: 12),
                      Text(
                        'Todos os dados atuais serão substituídos pelos do arquivo. '
                        'Isto não pode ser desfeito.',
                        style: theme.textTheme.bodyMedium?.copyWith(color: context.finance.negative),
                      ),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: saveFirst,
                        onChanged: (v) => setDialogState(() => saveFirst = v ?? true),
                        title: const Text('Baixar antes um backup dos dados atuais'),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
                FilledButton(
                  // Par de cores de erro do tema: contraste certo no claro e no escuro.
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.colorScheme.error,
                    foregroundColor: theme.colorScheme.onError,
                  ),
                  onPressed: () => Navigator.of(context).pop(saveFirst),
                  child: const Text('Restaurar'),
                ),
              ],
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    const spinner = SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2));
    final idle = _busy == null;
    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.download_rounded),
          title: const Text('Baixar backup'),
          subtitle: const Text(
            'Todos os seus dados num arquivo JSON. O plano gratuito do Supabase não faz backup '
            'automático: guarde o arquivo num lugar seguro (ele não é criptografado).',
          ),
          trailing: _busy == 'backup' ? spinner : const Icon(Icons.chevron_right),
          onTap: idle ? _backup : null,
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.settings_backup_restore_rounded),
          title: const Text('Restaurar backup'),
          subtitle: const Text(
            'Substitui todos os dados atuais pelos de um arquivo de backup. '
            'É tudo ou nada: se algo falhar, nada muda.',
          ),
          trailing: _busy == 'restore' ? spinner : const Icon(Icons.chevron_right),
          onTap: idle ? _restore : null,
        ),
      ],
    );
  }
}
