import 'package:material_ui/material_ui.dart';

import '../money/money.dart';
import '../theme/app_theme.dart';

/// Algarismos de largura fixa: valores alinham em colunas e não "pulam".
const List<FontFeature> kTabularFigures = [FontFeature.tabularFigures()];

/// `12,3%` (pt-BR).
String formatPercent(double value, {int decimals = 1}) =>
    '${value.toStringAsFixed(decimals).replaceAll('.', ',')}%';

/// Valor em R$ com algarismos tabulares e, opcionalmente, cor por sinal.
class MoneyText extends StatelessWidget {
  const MoneyText(
    this.value, {
    super.key,
    this.style,
    this.colorize = false,
    this.showPlus = false,
    this.textAlign,
  });

  final Money value;
  final TextStyle? style;

  /// Verde para positivo, vermelho para negativo.
  final bool colorize;
  final bool showPlus;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final base = style ?? DefaultTextStyle.of(context).style;
    Color? color;
    if (colorize && !value.isZero) {
      color = value.isNegative ? context.finance.negative : context.finance.positive;
    }
    return Text(
      value.format(showPlus: showPlus),
      textAlign: textAlign,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: base.copyWith(color: color, fontFeatures: kTabularFigures),
    );
  }
}

/// Bloco com título, usado para agrupar conteúdo no dashboard.
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(20, 18, 20, 20),
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleSmall),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 16),
            child,
          ],
        ),
      ),
    );
  }
}

/// Variação percentual com seta. [goodWhenUp] define a cor (receita subir é
/// bom; despesa subir é ruim). Sem base de comparação, mostra "—".
class DeltaChip extends StatelessWidget {
  const DeltaChip({super.key, required this.percent, this.goodWhenUp = true});

  final double? percent;
  final bool goodWhenUp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = percent;
    if (p == null || p.isNaN || p.isInfinite) {
      return Text('— sem base no mês anterior',
          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant));
    }
    final up = p > 0;
    final flat = p.abs() < 0.05;
    final good = flat ? null : (up == goodWhenUp);
    final color = good == null
        ? theme.colorScheme.onSurfaceVariant
        : (good ? context.finance.positive : context.finance.negative);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          flat ? Icons.remove_rounded : (up ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded),
          size: 14,
          color: color,
        ),
        const SizedBox(width: 2),
        Flexible(
          child: Text(
            '${formatPercent(p.abs())} vs. mês anterior',
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: color, fontFeatures: kTabularFigures),
          ),
        ),
      ],
    );
  }
}

/// Indicador principal (KPI) do dashboard.
class KpiTile extends StatelessWidget {
  const KpiTile({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.footer,
    this.colorize = false,
  });

  final String label;
  final Money value;
  final IconData icon;
  final Widget? footer;
  final bool colorize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: LayoutBuilder(builder: (context, c) {
        // Em cartões estreitos (celular) o ícone sai para o rótulo caber inteiro.
        final showIcon = c.maxWidth >= 200;
        return Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (showIcon) ...[
                  Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TweenAnimationBuilder<double>(
              key: ValueKey(value.cents),
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutCubic,
              builder: (context, t, child) => Opacity(
                opacity: t,
                child: Transform.translate(offset: Offset(0, (1 - t) * 4), child: child),
              ),
              child: MoneyText(
                value,
                colorize: colorize,
                style: theme.textTheme.headlineSmall?.copyWith(letterSpacing: -0.6),
              ),
            ),
            if (footer != null) ...[
              const SizedBox(height: 8),
              DefaultTextStyle.merge(
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                child: footer!,
              ),
            ],
          ],
        ),
        );
      }),
    );
  }
}

/// Mensagem discreta quando não há dados para mostrar.
class EmptyHint extends StatelessWidget {
  const EmptyHint({super.key, required this.text, this.icon = Icons.inbox_outlined, this.height = 160});

  final String text;
  final IconData icon;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: height,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 8),
            Text(
              text,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
