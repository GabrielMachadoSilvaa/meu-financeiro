import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meu_financeiro/core/dates/dates.dart';
import 'package:meu_financeiro/core/money/money.dart';

void main() {
  group('Money — leitura do formato brasileiro', () {
    test('formatos aceitos', () {
      expect(Money.tryParse('1.234,56')?.cents, 123456);
      expect(Money.tryParse('1234,56')?.cents, 123456);
      expect(Money.tryParse('1234,5')?.cents, 123450);
      expect(Money.tryParse('1234')?.cents, 123400);
      expect(Money.tryParse('R\$ 0,07')?.cents, 7);
      expect(Money.tryParse(' -10,00 ')?.cents, -1000);
      expect(Money.tryParse('1.000.000,00')?.cents, 100000000);
    });

    test('formatos recusados', () {
      for (final s in ['', 'abc', '12,345', '1,234.56', '1.23,00', '10.5', '--1', '1,', ',50']) {
        expect(Money.tryParse(s), isNull, reason: '"$s"');
      }
    });
  });

  group('Money — exibição', () {
    test('formata em Real', () {
      expect(const Money(123456).format(), 'R\$ 1.234,56');
      expect(const Money(-1000).format(), '-R\$ 10,00');
      expect(const Money(5).format(), 'R\$ 0,05');
      expect(const Money(100000000).format(), 'R\$ 1.000.000,00');
      expect(const Money(1500).format(showPlus: true), '+R\$ 15,00');
      expect(const Money(123456).format(symbol: false), '1.234,56');
      expect(const Money(123456).toInputString(), '1234,56');
    });
  });

  group('Money — aritmética exata', () {
    test('0,10 + 0,20 = 0,30 sem erro de ponto flutuante', () {
      expect(Money.parse('0,10') + Money.parse('0,20'), Money.parse('0,30'));
    });

    test('divisão em parcelas preserva o total', () {
      expect(const Money(10000).split(3).map((m) => m.cents), [3334, 3333, 3333]);
      expect(const Money(1).split(3).map((m) => m.cents), [1, 0, 0]);
      expect(const Money(-10000).split(3).map((m) => m.cents), [-3334, -3333, -3333]);
      for (var total = 1; total < 2000; total += 37) {
        for (var n = 1; n <= 12; n++) {
          expect(Money.sum(Money(total).split(n)).cents, total);
        }
      }
    });

    test('multiplicação arredonda meio-para-par', () {
      expect(const Money(1).multiply(Decimal.parse('0.5')).cents, 0);
      expect(const Money(3).multiply(Decimal.parse('0.5')).cents, 2);
      expect(const Money(5).multiply(Decimal.parse('0.5')).cents, 2);
      expect(Money.fromDecimal(Decimal.parse('10.005')).cents, 1000);
      expect(Money.fromDecimal(Decimal.parse('10.015')).cents, 1002);
      expect(Money.fromDecimal(Decimal.parse('0.0123456')).cents, 1);
    });

    test('lê centavos vindos do banco', () {
      expect(Money.fromJson(123).cents, 123);
      expect(Money.fromJson('456').cents, 456);
      expect(() => Money.fromJson(1.5), throwsFormatException);
    });
  });

  group('Datas', () {
    test('ajuste ao fim do mês e anos bissextos', () {
      expect(clampedDate(2026, 2, 31), date(2026, 2, 28));
      expect(clampedDate(2028, 2, 31), date(2028, 2, 29));
      expect(clampedDate(2026, 13, 5), date(2027, 1, 5));
      expect(clampedDate(2026, 0, 31), date(2025, 12, 31));
    });

    test('soma de meses mantém o dia âncora', () {
      expect(addMonths(date(2026, 1, 31), 1), date(2026, 2, 28));
      expect(addMonths(date(2026, 2, 28), 1, anchorDay: 31), date(2026, 3, 31));
      expect(addMonths(date(2026, 11, 15), 3), date(2027, 2, 15));
    });

    test('formatos DD/MM/AAAA e do banco', () {
      expect(formatDateBr(date(2026, 12, 3)), '03/12/2026');
      expect(tryParseDateBr('03/12/2026'), date(2026, 12, 3));
      expect(tryParseDateBr('31/02/2026'), isNull);
      expect(tryParseDateBr('2026-12-03'), isNull);
      expect(toDbDate(date(2026, 1, 9)), '2026-01-09');
      expect(parseDbDate('2026-01-09'), date(2026, 1, 9));
      expect(formatMonthYear(date(2026, 3, 1)), 'março de 2026');
      expect(formatMonthShort(date(2026, 12, 1)), 'dez/26');
    });

    test('dias entre datas e limites do mês', () {
      expect(daysBetween(date(2026, 12, 10), date(2026, 12, 8)), -2);
      expect(daysBetween(date(2026, 12, 31), date(2027, 1, 1)), 1);
      expect(monthEnd(date(2026, 2, 10)), date(2026, 2, 28));
      expect(monthStart(date(2026, 2, 10)), date(2026, 2, 1));
    });
  });
}
