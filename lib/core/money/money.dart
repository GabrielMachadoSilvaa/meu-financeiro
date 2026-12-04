import 'package:decimal/decimal.dart';
import 'package:meta/meta.dart';

/// Valor monetário em Reais, guardado em **centavos inteiros**.
///
/// Nunca usa `double`: somas, subtrações e divisões em parcelas são exatas.
/// Multiplicações por fatores decimais (ex.: quantidade × preço) passam por
/// [Decimal] e são arredondadas para o centavo com arredondamento bancário
/// (meio-para-par).
@immutable
class Money implements Comparable<Money> {
  const Money(this.cents);

  /// Valor em centavos (pode ser negativo).
  final int cents;

  static const Money zero = Money(0);

  /// Converte um valor vindo do banco (bigint em centavos).
  factory Money.fromJson(Object? value) {
    if (value is int) return Money(value);
    if (value is String) return Money(int.parse(value));
    if (value is num && value == value.truncate()) return Money(value.toInt());
    throw FormatException('Valor em centavos inválido: $value');
  }

  /// Cria a partir de um [Decimal] em reais, arredondando ao centavo (meio-para-par).
  factory Money.fromDecimal(Decimal reais) {
    final scaled = reais * Decimal.fromInt(100);
    return Money(_roundHalfEven(scaled));
  }

  /// Interpreta texto digitado no formato brasileiro.
  ///
  /// Aceita: `1.234,56`, `1234,56`, `1234`, `R$ 1.234,5`, `-10,00`, `0,07`.
  /// Rejeita mais de 2 casas decimais e qualquer caractere inesperado.
  static Money? tryParse(String input) {
    var s = input.trim().replaceAll('R\$', '').replaceAll(RegExp(r'\s'), '');
    if (s.isEmpty) return null;
    var negative = false;
    if (s.startsWith('-')) {
      negative = true;
      s = s.substring(1);
    }
    // Separador de milhar opcional (ponto em grupos de 3) e vírgula decimal.
    final match = RegExp(r'^(\d{1,3}(?:\.\d{3})+|\d+)(?:,(\d{1,2}))?$').firstMatch(s);
    if (match == null) return null;
    final intPart = match.group(1)!.replaceAll('.', '');
    final decPart = (match.group(2) ?? '').padRight(2, '0');
    if (intPart.length > 13) return null; // limite de R$ 9 trilhões
    final cents = int.tryParse(intPart + decPart);
    if (cents == null) return null;
    return Money(negative ? -cents : cents);
  }

  static Money parse(String input) {
    final value = tryParse(input);
    if (value == null) throw FormatException('Valor inválido: "$input"');
    return value;
  }

  Decimal toDecimal() => (Decimal.fromInt(cents) / Decimal.fromInt(100)).toDecimal();

  Object toJson() => cents;

  bool get isZero => cents == 0;
  bool get isNegative => cents < 0;
  bool get isPositive => cents > 0;

  Money operator +(Money other) => Money(cents + other.cents);
  Money operator -(Money other) => Money(cents - other.cents);
  Money operator -() => Money(-cents);
  bool operator <(Money other) => cents < other.cents;
  bool operator <=(Money other) => cents <= other.cents;
  bool operator >(Money other) => cents > other.cents;
  bool operator >=(Money other) => cents >= other.cents;

  Money abs() => Money(cents.abs());

  /// Multiplica por um fator decimal, arredondando ao centavo (meio-para-par).
  Money multiply(Decimal factor) {
    final product = Decimal.fromInt(cents) * factor;
    return Money(_roundHalfEven(product));
  }

  /// Divide em [parts] parcelas que somam exatamente o total.
  ///
  /// Os centavos que sobram da divisão vão para a **primeira** parcela, como
  /// fazem os bancos brasileiros (ex.: R$ 100,00 em 3x → 33,34 + 33,33 + 33,33).
  List<Money> split(int parts) {
    if (parts < 1) throw ArgumentError.value(parts, 'parts', 'deve ser >= 1');
    final sign = cents < 0 ? -1 : 1;
    final total = cents.abs();
    final base = total ~/ parts;
    final remainder = total - base * parts;
    return List<Money>.generate(
      parts,
      (i) => Money(sign * (i == 0 ? base + remainder : base)),
    );
  }

  /// Percentual deste valor sobre [total] (0 quando total é zero). Só para exibição.
  double percentOf(Money total) => total.cents == 0 ? 0 : cents / total.cents * 100;

  /// Formata em Real brasileiro: `R$ 1.234,56` / `-R$ 10,00`.
  String format({bool symbol = true, bool showPlus = false}) {
    final negative = cents < 0;
    final abs = cents.abs();
    final reais = abs ~/ 100;
    final centavos = (abs % 100).toString().padLeft(2, '0');
    final digits = reais.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
      buffer.write(digits[i]);
    }
    final body = '${symbol ? 'R\$ ' : ''}$buffer,$centavos';
    if (negative) return '-$body';
    if (showPlus && cents > 0) return '+$body';
    return body;
  }

  /// Formato curto para eixos de gráficos: `R$ 950`, `R$ 5,2 mil`, `R$ 1,3 mi`.
  /// Só para exibição — nunca usar em cálculos.
  String formatCompact() {
    final abs = cents.abs();
    final sign = cents < 0 ? '-' : '';
    if (abs < 100000) return '${sign}R\$ ${abs ~/ 100}';
    String n(double v) {
      final s = v.toStringAsFixed(v >= 100 ? 0 : 1).replaceAll('.', ',');
      return s.endsWith(',0') ? s.substring(0, s.length - 2) : s;
    }

    final reais = abs / 100;
    if (reais < 1e6) return '${sign}R\$ ${n(reais / 1e3)} mil';
    if (reais < 1e9) return '${sign}R\$ ${n(reais / 1e6)} mi';
    return '${sign}R\$ ${n(reais / 1e9)} bi';
  }

  /// Valor em reais como `double`, **apenas** para desenhar gráficos.
  double toChartValue() => cents / 100;

  /// Valor para preencher um campo de edição (`1234,56`), sem símbolo nem milhar.
  String toInputString() {
    final negative = cents < 0;
    final abs = cents.abs();
    final s = '${abs ~/ 100},${(abs % 100).toString().padLeft(2, '0')}';
    return negative ? '-$s' : s;
  }

  static Money sum(Iterable<Money> values) =>
      Money(values.fold<int>(0, (acc, m) => acc + m.cents));

  @override
  int compareTo(Money other) => cents.compareTo(other.cents);

  @override
  bool operator ==(Object other) => other is Money && other.cents == cents;

  @override
  int get hashCode => cents.hashCode;

  @override
  String toString() => format();

  static int _roundHalfEven(Decimal value) {
    final floor = value.floor();
    final diff = value - floor;
    final half = Decimal.parse('0.5');
    final floorInt = floor.toBigInt().toInt();
    if (diff < half) return floorInt;
    if (diff > half) return floorInt + 1;
    return floorInt.isEven ? floorInt : floorInt + 1;
  }
}
