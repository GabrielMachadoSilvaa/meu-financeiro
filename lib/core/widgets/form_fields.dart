import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../dates/dates.dart';
import '../money/money.dart';
import 'finance_widgets.dart';

/// Digitação de valores "estilo calculadora": os dígitos entram pela direita
/// como centavos (1 → 0,01; 12 → 0,12; 1234 → 12,34) e o milhar é formatado.
class CentsInputFormatter extends TextInputFormatter {
  CentsInputFormatter({this.allowNegative = false});

  final bool allowNegative;

  /// Até R$ 999.999.999.999,99.
  static const int maxDigits = 14;

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final negative = allowNegative && newValue.text.contains('-');
    var digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length > maxDigits) digits = digits.substring(0, maxDigits);
    if (digits.isEmpty) {
      final t = negative ? '-' : '';
      return TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
    }
    final text = (negative ? '-' : '') + Money(int.parse(digits)).format(symbol: false);
    return TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
  }
}

/// Campo de valor em R$.
class MoneyFormField extends StatelessWidget {
  const MoneyFormField({
    super.key,
    required this.controller,
    this.label = 'Valor',
    this.allowNegative = false,
    this.allowZero = false,
    this.optional = false,
    this.enabled = true,
    this.helperText,
  });

  final TextEditingController controller;
  final String label;
  final bool allowNegative;
  final bool allowZero;

  /// Aceita o campo vazio (o valor lido fica null).
  final bool optional;
  final bool enabled;
  final String? helperText;

  /// Texto inicial para o controller a partir de um valor.
  static String initialText(Money? value) => value == null
      ? ''
      : (value.isNegative ? '-' : '') + value.abs().format(symbol: false);

  static Money? read(TextEditingController c) => Money.tryParse(c.text);

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        enabled: enabled,
        decoration: InputDecoration(labelText: label, prefixText: 'R\$ ', helperText: helperText),
        keyboardType: TextInputType.numberWithOptions(signed: allowNegative),
        inputFormatters: [CentsInputFormatter(allowNegative: allowNegative)],
        style: const TextStyle(fontFeatures: kTabularFigures),
        validator: (v) {
          if (optional && (v ?? '').trim().isEmpty) return null;
          final m = Money.tryParse(v ?? '');
          if (m == null) return 'Informe o valor.';
          if (!allowZero && m.isZero) return 'O valor não pode ser zero.';
          if (!allowNegative && m.isNegative) return 'O valor não pode ser negativo.';
          return null;
        },
      );
}

/// Campo de data (DD/MM/AAAA) com calendário em português.
class DateFormField extends FormField<DateTime> {
  DateFormField({
    super.key,
    required String label,
    required DateTime? value,
    required ValueChanged<DateTime> onChanged,
    bool required = true,
    String? helperText,
    DateTime? firstDate,
    DateTime? lastDate,
  }) : super(
          initialValue: value,
          validator: (v) => required && v == null ? 'Informe a data.' : null,
          builder: (state) {
            final context = state.context;
            Future<void> pick() async {
              final current = state.value ?? DateTime.now();
              final picked = await showDatePicker(
                context: context,
                initialDate: DateTime(current.year, current.month, current.day),
                firstDate: firstDate ?? DateTime(2000),
                lastDate: lastDate ?? DateTime(2100),
                locale: const Locale('pt', 'BR'),
              );
              if (picked == null) return;
              final d = DateTime.utc(picked.year, picked.month, picked.day);
              state.didChange(d);
              onChanged(d);
            }

            return InkWell(
              onTap: pick,
              borderRadius: BorderRadius.circular(12),
              child: InputDecorator(
                decoration: InputDecoration(
                  labelText: label,
                  helperText: helperText,
                  errorText: state.errorText,
                  suffixIcon: const Icon(Icons.calendar_today_outlined, size: 18),
                ),
                isEmpty: state.value == null,
                child: Text(state.value == null ? '' : formatDateBr(state.value!)),
              ),
            );
          },
        );
}

/// Abre um formulário como caixa (telas largas) ou tela cheia (celular).
Future<T?> showAdaptiveForm<T>(BuildContext context, {required WidgetBuilder builder}) {
  final wide = MediaQuery.sizeOf(context).width >= 720;
  if (wide) {
    return showDialog<T>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560, maxHeight: MediaQuery.sizeOf(ctx).height * 0.9),
          child: builder(ctx),
        ),
      ),
    );
  }
  return Navigator.of(context).push<T>(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (ctx) => Scaffold(body: SafeArea(child: builder(ctx))),
  ));
}

/// Moldura de formulário: título, conteúdo rolável, erro e botões.
class FormSheet extends StatelessWidget {
  const FormSheet({
    super.key,
    required this.title,
    required this.children,
    required this.onSave,
    this.busy = false,
    this.error,
    this.saveLabel = 'Salvar',
    this.extraAction,
  });

  final String title;
  final List<Widget> children;
  final VoidCallback onSave;
  final bool busy;
  final String? error;
  final String saveLabel;

  /// Ação secundária à esquerda (ex.: Excluir).
  final Widget? extraAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 8, 4),
          child: Row(
            children: [
              Expanded(child: Text(title, style: theme.textTheme.titleLarge)),
              IconButton(
                tooltip: 'Fechar',
                icon: const Icon(Icons.close_rounded),
                onPressed: busy ? null : () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const SizedBox(height: 14),
                  children[i],
                ],
              ],
            ),
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
            child: Text(error!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Row(
            children: [
              ?extraAction,
              const Spacer(),
              TextButton(
                onPressed: busy ? null : () => Navigator.of(context).maybePop(),
                child: const Text('Cancelar'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: busy ? null : onSave,
                child: busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(saveLabel),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Pergunta simples de confirmação.
Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirmar',
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancelar')),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(
                  backgroundColor: Theme.of(ctx).colorScheme.error,
                  foregroundColor: Theme.of(ctx).colorScheme.onError,
                )
              : null,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Escolha entre opções (ex.: excluir só esta parcela ou todas).
Future<T?> choiceDialog<T>(
  BuildContext context, {
  required String title,
  String? message,
  required List<(T, String)> options,
}) =>
    showDialog<T>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(title),
        children: [
          if (message != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(message, style: Theme.of(ctx).textTheme.bodyMedium),
            ),
          for (final (value, label) in options)
            SimpleDialogOption(onPressed: () => Navigator.of(ctx).pop(value), child: Text(label)),
          SimpleDialogOption(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('Cancelar', style: TextStyle(color: Theme.of(ctx).colorScheme.onSurfaceVariant)),
          ),
        ],
      ),
    );

void showMessage(BuildContext context, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
