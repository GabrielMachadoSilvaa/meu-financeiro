import 'package:material_ui/material_ui.dart';

/// Identidade visual: preto, branco e tons de cinza, com verde/vermelho
/// discretos apenas para indicar entradas e saídas.
abstract final class AppColors {
  // Escala de cinzas (neutra).
  static const black = Color(0xFF0A0A0A);
  static const gray950 = Color(0xFF111111);
  static const gray900 = Color(0xFF171717);
  static const gray800 = Color(0xFF262626);
  static const gray700 = Color(0xFF404040);
  static const gray500 = Color(0xFF737373);
  static const gray400 = Color(0xFFA3A3A3);
  static const gray200 = Color(0xFFE5E5E5);
  static const gray100 = Color(0xFFF2F2F2);
  static const gray50 = Color(0xFFFAFAFA);
  static const white = Color(0xFFFFFFFF);

  // Semânticas (uso pontual em valores).
  static const positiveLight = Color(0xFF15803D);
  static const negativeLight = Color(0xFFB91C1C);
  static const positiveDark = Color(0xFF4ADE80);
  static const negativeDark = Color(0xFFF87171);
  static const warning = Color(0xFFB45309);
}

/// Cores semânticas acessíveis pelo tema (`context.finance`).
@immutable
class FinanceColors extends ThemeExtension<FinanceColors> {
  const FinanceColors({
    required this.positive,
    required this.negative,
    required this.warning,
    required this.muted,
    required this.chart,
  });

  final Color positive;
  final Color negative;
  final Color warning;
  final Color muted;

  /// Paleta monocromática para gráficos (do mais forte ao mais claro).
  final List<Color> chart;

  @override
  FinanceColors copyWith({Color? positive, Color? negative, Color? warning, Color? muted, List<Color>? chart}) =>
      FinanceColors(
        positive: positive ?? this.positive,
        negative: negative ?? this.negative,
        warning: warning ?? this.warning,
        muted: muted ?? this.muted,
        chart: chart ?? this.chart,
      );

  @override
  FinanceColors lerp(FinanceColors? other, double t) {
    if (other == null) return this;
    return FinanceColors(
      positive: Color.lerp(positive, other.positive, t)!,
      negative: Color.lerp(negative, other.negative, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      chart: t < 0.5 ? chart : other.chart,
    );
  }
}

extension FinanceColorsX on BuildContext {
  FinanceColors get finance => Theme.of(this).extension<FinanceColors>()!;
}

abstract final class AppTheme {
  static const double radius = 12;

  static ThemeData light() => _build(
        brightness: Brightness.light,
        scheme: const ColorScheme(
          brightness: Brightness.light,
          primary: AppColors.black,
          onPrimary: AppColors.white,
          secondary: AppColors.gray700,
          onSecondary: AppColors.white,
          error: AppColors.negativeLight,
          onError: AppColors.white,
          surface: AppColors.white,
          onSurface: AppColors.black,
          onSurfaceVariant: AppColors.gray500,
          surfaceContainerLowest: AppColors.white,
          surfaceContainerLow: AppColors.gray50,
          surfaceContainer: AppColors.gray100,
          surfaceContainerHigh: AppColors.gray100,
          surfaceContainerHighest: AppColors.gray200,
          outline: AppColors.gray200,
          outlineVariant: AppColors.gray100,
        ),
        background: AppColors.gray50,
        finance: const FinanceColors(
          positive: AppColors.positiveLight,
          negative: AppColors.negativeLight,
          warning: AppColors.warning,
          muted: AppColors.gray500,
          chart: [AppColors.black, AppColors.gray700, AppColors.gray500, AppColors.gray400, AppColors.gray200],
        ),
      );

  static ThemeData dark() => _build(
        brightness: Brightness.dark,
        scheme: const ColorScheme(
          brightness: Brightness.dark,
          primary: AppColors.gray50,
          onPrimary: AppColors.black,
          secondary: AppColors.gray400,
          onSecondary: AppColors.black,
          error: AppColors.negativeDark,
          onError: AppColors.black,
          surface: AppColors.gray950,
          onSurface: AppColors.gray50,
          onSurfaceVariant: AppColors.gray400,
          surfaceContainerLowest: AppColors.black,
          surfaceContainerLow: AppColors.gray950,
          surfaceContainer: AppColors.gray900,
          surfaceContainerHigh: AppColors.gray900,
          surfaceContainerHighest: AppColors.gray800,
          outline: AppColors.gray800,
          outlineVariant: AppColors.gray900,
        ),
        background: AppColors.black,
        finance: const FinanceColors(
          positive: AppColors.positiveDark,
          negative: AppColors.negativeDark,
          warning: Color(0xFFFBBF24),
          muted: AppColors.gray400,
          chart: [AppColors.gray50, AppColors.gray400, AppColors.gray500, AppColors.gray700, AppColors.gray800],
        ),
      );

  static ThemeData _build({
    required Brightness brightness,
    required ColorScheme scheme,
    required Color background,
    required FinanceColors finance,
  }) {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: brightness,
      fontFamily: 'Inter',
    );
    final text = base.textTheme.apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
    return base.copyWith(
      scaffoldBackgroundColor: background,
      extensions: [finance],
      textTheme: text.copyWith(
        headlineMedium: text.headlineMedium?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.5),
        headlineSmall: text.headlineSmall?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.3),
        titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.2),
        titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        labelLarge: text.labelLarge?.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.1),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleLarge,
      ),
      cardTheme: CardThemeData(
        color: scheme.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: shape.copyWith(side: BorderSide(color: scheme.outline)),
      ),
      dividerTheme: DividerThemeData(color: scheme.outline, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: scheme.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: scheme.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(radius),
          borderSide: BorderSide(color: scheme.onSurface, width: 1.4),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 48),
          shape: shape,
          textStyle: text.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 48),
          shape: shape,
          side: BorderSide(color: scheme.outline),
          foregroundColor: scheme.onSurface,
          textStyle: text.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: scheme.onSurface, textStyle: text.labelLarge),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: scheme.surfaceContainerHighest,
        elevation: 0,
        height: 68,
        labelTextStyle: WidgetStatePropertyAll(text.labelSmall?.copyWith(fontWeight: FontWeight.w500)),
      ),
      listTileTheme: ListTileThemeData(
        shape: shape,
        iconColor: scheme.onSurfaceVariant,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: shape,
        backgroundColor: scheme.onSurface,
        contentTextStyle: text.bodyMedium?.copyWith(color: scheme.surface),
      ),
    );
  }
}
