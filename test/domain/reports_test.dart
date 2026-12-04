import 'package:flutter_test/flutter_test.dart';
import 'package:meu_financeiro/core/dates/dates.dart';
import 'package:meu_financeiro/core/money/money.dart';
import 'package:meu_financeiro/domain/models/report.dart';
import 'package:meu_financeiro/domain/models/snapshot.dart';
import 'package:meu_financeiro/domain/services/reports.dart';

import 'helpers.dart';
import 'report_scenario.dart';

ReportSection section(Report r, String title) => r.sections.firstWhere((s) => s.title == title);
Object? fact(Report r, String label) => r.facts.firstWhere((f) => f.label == label).value;

Report build(ReportKind kind, ReportPeriod p, {ComparisonMode compare = ComparisonMode.previousPeriod}) =>
    ReportService.build(kind, scenario(), p, today: today, compare: compare);

final december = ReportPeriod.month(date(2026, 12, 1));

void main() {
  group('Período', () {
    test('atalhos em relação a hoje (03/12/2026)', () {
      expect(PeriodPreset.thisMonth.resolve(today), december);
      expect(PeriodPreset.lastMonth.resolve(today), ReportPeriod.month(date(2026, 11, 1)));
      expect(PeriodPreset.last3Months.resolve(today), ReportPeriod(date(2026, 10, 1), date(2026, 12, 31)));
      expect(PeriodPreset.last12Months.resolve(today), ReportPeriod(date(2026, 1, 1), date(2026, 12, 31)));
      expect(PeriodPreset.thisYear.resolve(today), ReportPeriod(date(2026, 1, 1), date(2026, 12, 31)));
      expect(PeriodPreset.lastYear.resolve(today), ReportPeriod(date(2025, 1, 1), date(2025, 12, 31)));
      expect(PeriodPreset.custom.resolve(today), isNull);
    });

    test('período anterior: meses inteiros ou mesmo número de dias', () {
      expect(december.previous(), ReportPeriod.month(date(2026, 11, 1)));
      expect(
        ReportPeriod(date(2026, 10, 1), date(2026, 12, 31)).previous(),
        ReportPeriod(date(2026, 7, 1), date(2026, 9, 30)),
      );
      // 10 dias: 10/12 a 19/12 → 30/11 a 09/12.
      expect(
        ReportPeriod(date(2026, 12, 10), date(2026, 12, 19)).previous(),
        ReportPeriod(date(2026, 11, 30), date(2026, 12, 9)),
      );
      // Março inteiro → fevereiro inteiro (28 dias).
      expect(ReportPeriod.month(date(2027, 3, 1)).previous(), ReportPeriod(date(2027, 2, 1), date(2027, 2, 28)));
    });

    test('mesmo período do ano anterior ajusta 29/02', () {
      expect(ReportPeriod.month(date(2028, 2, 1)).sameLastYear(), ReportPeriod(date(2027, 2, 1), date(2027, 2, 28)));
      expect(
        ReportPeriod(date(2028, 2, 29), date(2028, 3, 15)).sameLastYear(),
        ReportPeriod(date(2027, 2, 28), date(2027, 3, 15)),
      );
    });

    test('meses tocados, recorte do mês e nome de arquivo', () {
      final p = ReportPeriod(date(2026, 11, 15), date(2027, 1, 10));
      expect(p.months, [date(2026, 11, 1), date(2026, 12, 1), date(2027, 1, 1)]);
      expect(p.clipMonth(date(2026, 11, 1)), (date(2026, 11, 15), date(2026, 11, 30)));
      expect(p.clipMonth(date(2027, 1, 1)), (date(2027, 1, 1), date(2027, 1, 10)));
      expect(december.fileSlug, '2026-12');
      expect(PeriodPreset.thisYear.resolve(today)!.fileSlug, '2026');
      expect(p.fileSlug, '2026-11-15_a_2027-01-10');
      expect(build(ReportKind.expenseByCategory, december).fileName('pdf'),
          'meu-financeiro_despesas-por-categoria_2026-12.pdf');
      expect(() => ReportPeriod(date(2026, 12, 2), date(2026, 12, 1)), throwsArgumentError);
    });
  });

  group('Receitas e despesas mensais', () {
    test('despesas de dezembro: compra no cartão na fatura, pagamento de fatura e transferência fora', () {
      final r = build(ReportKind.monthlyExpense, december);
      // 300 (paga) + 200 (1ª parcela, fatura 05/12) + 1.200 (a pagar, vence 10/12).
      expect(fact(r, 'Total de despesas'), brl('1.700,00'));
      expect(fact(r, 'Pago'), brl('500,00'));
      expect(fact(r, 'A pagar'), brl('1.200,00'));
      final porMes = section(r, 'Por mês');
      expect(porMes.rows.single, ['dez/2026', brl('500,00'), brl('1.200,00'), brl('1.700,00')]);
      final lanc = section(r, 'Lançamentos');
      expect(lanc.rows.length, 3);
      final fone = lanc.rows.firstWhere((row) => row[2] == 'Fone (1/2)');
      expect(fone, [date(2026, 11, 10), 'dez/2026', 'Fone (1/2)', 'Lazer', 'Cartão C1', 'Paga', brl('200,00')]);
      expect(lanc.rows.map((row) => row[5]), containsAll(['Paga', 'A pagar']));
      expect(lanc.total!.last, brl('1.700,00'));
      expect(r.bars, isEmpty, reason: 'um mês só não precisa de gráfico por mês');
    });

    test('receitas de dezembro: rendimento conta como receita, salário pendente a receber', () {
      final r = build(ReportKind.monthlyIncome, december);
      expect(fact(r, 'Total de receitas'), brl('5.010,00'));
      expect(fact(r, 'Recebido'), brl('10,00'));
      expect(fact(r, 'A receber'), brl('5.000,00'));
      final cat = section(r, 'Por categoria');
      expect(cat.rows.first.take(3), ['Salário', 1, brl('5.000,00')]);
      expect(cat.rows.last.take(3), ['Rendimentos de investimentos', 1, brl('10,00')]);
      expect(cat.total, ['Total', 2, brl('5.010,00'), 100.0]);
    });

    test('dois meses: uma linha por mês, média e atrasada no mês de competência', () {
      final r = build(ReportKind.monthlyExpense, ReportPeriod(date(2026, 11, 1), date(2026, 12, 31)));
      final rows = section(r, 'Por mês').rows;
      // Novembro: 1.200 paga + 80 atrasada (pendente).
      expect(rows[0], ['nov/2026', brl('1.200,00'), brl('80,00'), brl('1.280,00')]);
      expect(rows[1], ['dez/2026', brl('500,00'), brl('1.200,00'), brl('1.700,00')]);
      expect(fact(r, 'Média por mês'), brl('1.490,00'));
      expect(r.bars.map((b) => b.value), [brl('1.280,00'), brl('1.700,00')]);
      final atrasada = section(r, 'Lançamentos').rows.firstWhere((row) => row[6] == brl('80,00'));
      expect(atrasada[5], 'Atrasada');
    });

    test('período parcial corta o mês: 01/12 a 05/12', () {
      final r = build(ReportKind.monthlyExpense, ReportPeriod(date(2026, 12, 1), date(2026, 12, 5)));
      expect(fact(r, 'Total de despesas'), brl('500,00'));
      expect(section(r, 'Lançamentos').rows.length, 2);
    });
  });

  test('despesas por categoria em dois meses, com percentuais e cruzamento por mês', () {
    final r = build(ReportKind.expenseByCategory, ReportPeriod(date(2026, 11, 1), date(2026, 12, 31)));
    expect(fact(r, 'Total de despesas'), brl('2.980,00'));
    expect(fact(r, 'Categorias com gastos'), 3);
    expect(fact(r, 'Maior categoria'), 'Moradia (80,5%)');
    final cat = section(r, 'Por categoria');
    expect(cat.rows.map((row) => row.take(3).toList()), [
      ['Moradia', 2, brl('2.400,00')],
      ['Alimentação', 2, brl('380,00')],
      ['Lazer', 1, brl('200,00')],
    ]);
    final pct = cat.rows.map((row) => row[3] as double).toList();
    expect(pct[0], closeTo(80.54, 0.01));
    expect(pct.reduce((a, b) => a + b), closeTo(100, 1e-9));
    final matrix = section(r, 'Categoria × mês');
    expect(matrix.columns.map((c) => c.label), ['Categoria', 'nov/2026', 'dez/2026', 'Total']);
    expect(matrix.rows[2], ['Lazer', null, brl('200,00'), brl('200,00')]);
    expect(matrix.total, ['Total', brl('1.280,00'), brl('1.700,00'), brl('2.980,00')]);
  });

  test('fluxo de caixa: pela data de pagamento, fatura paga sai do caixa, transferência não', () {
    final r = build(ReportKind.cashFlow, ReportPeriod(date(2026, 11, 1), date(2026, 12, 31)));
    final rows = section(r, 'Por mês').rows;
    // Nov: +5.000 salário; −1.200 aluguel; −1.000 aporte.  Saldo: 1.000 + 2.800.
    expect(rows[0], ['nov/2026', brl('5.000,00'), brl('2.200,00'), brl('2.800,00'), brl('3.800,00')]);
    // Dez: +10 rendimento; −300 mercado; −200 fatura. Saldo hoje: A 2.810 + B 500.
    expect(rows[1], ['dez/2026', brl('10,00'), brl('500,00'), brl('-490,00'), brl('3.310,00')]);
    expect(fact(r, 'Resultado'), brl('2.310,00'));
    expect(fact(r, 'Saldo nas contas em 03/12/2026'), brl('3.310,00'));
    final comp = section(r, 'Composição do período');
    expect(comp.rows[3], ['Faturas de cartão pagas', brl('-200,00')]);
    expect(comp.total, ['Resultado do período', brl('2.310,00')]);
  });

  test('evolução patrimonial: contas + investimento − dívida do cartão', () {
    final r = build(ReportKind.netWorth, december);
    // 30/11: contas 3.800 + CDB 1.020 − cartão 1.000 = 3.820.
    expect(fact(r, 'Patrimônio em 30/11/2026'), brl('3.820,00'));
    // Hoje: contas 3.310 + CDB 1.020 − cartão 800 = 3.530 (variação = +10 − 300).
    expect(fact(r, 'Patrimônio em 03/12/2026'), brl('3.530,00'));
    expect(fact(r, 'Variação no período'), brl('-290,00'));
    expect(section(r, 'Mês a mês').rows.single, [
      'dez/2026', brl('3.310,00'), brl('1.020,00'), brl('0,00'), brl('800,00'), brl('0,00'), brl('3.530,00'), brl('-290,00'),
    ]);
    final futuro = build(ReportKind.netWorth, ReportPeriod.month(date(2027, 2, 1)));
    expect(futuro.hasRows, isFalse);
    expect(futuro.sections.single.emptyText, contains('ainda não começou'));
  });

  test('investimentos: carteira na data final, lucro e movimentações do período', () {
    final r = build(ReportKind.investments, december);
    expect(fact(r, 'Carteira em 03/12/2026'), brl('1.020,00'));
    expect(fact(r, 'Rendimentos no período'), brl('10,00'));
    expect(fact(r, 'Aportes no período'), brl('0,00'));
    // Lucro = 1.020 + 0 + 10 − 1.000 = 30 (3%).
    expect(fact(r, 'Lucro acumulado'), brl('30,00'));
    final row = section(r, 'Carteira em 03/12/2026').rows.single;
    expect(row, [
      'CDB Banco', 'CDB', brl('1.000,00'), brl('0,00'), brl('10,00'), brl('1.020,00'), brl('30,00'), 3.0, date(2026, 11, 30),
    ]);
    expect(section(r, 'Movimentações no período').rows.single,
        [date(2026, 12, 1), 'CDB Banco', 'Rendimento', 'Conta A', brl('10,00')]);
    expect(section(r, 'Por tipo').rows.single, ['CDB', brl('1.020,00'), 100.0]);
  });

  test('cartões: fatura de dezembro paga, compras na fatura e limite de hoje', () {
    final r = build(ReportKind.cards, december);
    expect(section(r, 'Faturas').rows.single, [
      'Cartão C1', date(2026, 11, 25), date(2026, 12, 5), brl('200,00'), brl('200,00'), brl('0,00'), 'Paga',
    ]);
    expect(fact(r, 'Em aberto'), brl('0,00'));
    expect(section(r, 'Compras').rows.single[2], 'Fone (1/2)');
    // Limite: compras 1.000 (inclui parcelas futuras) − pagamento 200.
    expect(section(r, 'Limites hoje (03/12/2026)').rows.single,
        ['Cartão C1', brl('5.000,00'), brl('800,00'), brl('4.200,00')]);

    final jan = build(ReportKind.cards, ReportPeriod.month(date(2027, 1, 1)));
    expect(fact(jan, 'Total das faturas'), brl('800,00'));
    expect(fact(jan, 'Em aberto'), brl('800,00'));
    expect(section(jan, 'Faturas').rows.single.last, 'Aberta');
    expect(section(jan, 'Compras por categoria').rows.map((row) => row.first), ['Alimentação', 'Lazer']);
  });

  test('contas pendentes: período + atrasadas de antes, sem a fatura ainda aberta', () {
    final r = build(ReportKind.pendingBills, december);
    final pagar = section(r, 'A pagar').rows;
    expect(pagar.map((row) => (row[0], row[4], row[5])), [
      (date(2026, 11, 20), 'Atrasada', brl('80,00')),
      (date(2026, 12, 10), 'A vencer', brl('1.200,00')),
    ]);
    expect(section(r, 'A receber').rows.single[4], 'Próxima do vencimento');
    expect(fact(r, 'A pagar'), brl('1.280,00'));
    expect(fact(r, 'A receber'), brl('5.000,00'));
    expect(fact(r, 'Saldo previsto'), brl('3.720,00'));
    expect(fact(r, 'A pagar em atraso'), brl('80,00'));

    // Em janeiro só a atrasada continua (a de 10/12 ainda não venceu e está fora do período).
    final jan = build(ReportKind.pendingBills, ReportPeriod.month(date(2027, 1, 1)));
    expect(section(jan, 'A pagar').rows.single.last, brl('80,00'));
    expect(section(jan, 'A receber').rows, isEmpty);
  });

  test('comparativo: dezembro × novembro e × dezembro do ano anterior', () {
    final r = build(ReportKind.comparison, december);
    expect(r.comparedTo, ReportPeriod.month(date(2026, 11, 1)));
    final resumo = section(r, 'Visão geral').rows;
    expect(resumo[0].take(4), ['Receitas', brl('5.010,00'), brl('5.000,00'), brl('10,00')]);
    expect(resumo[1].take(4), ['Despesas', brl('1.700,00'), brl('1.280,00'), brl('420,00')]);
    expect(resumo[1][4] as double, closeTo(32.8125, 1e-9));
    final cats = section(r, 'Despesas por categoria').rows;
    expect(cats.map((row) => row.first), ['Moradia', 'Alimentação', 'Lazer']);
    expect(cats[1][4] as double, closeTo(275, 1e-9));
    expect(cats[2][4], isNull, reason: 'sem gasto em novembro: variação indefinida');

    final ano = build(ReportKind.comparison, december, compare: ComparisonMode.lastYear);
    expect(ano.comparedTo, ReportPeriod.month(date(2025, 12, 1)));
    expect(fact(ano, 'Variação das despesas'), isNull);
  });

  test('sem dados: todos os relatórios montam, vazios e sem erro', () {
    for (final kind in ReportKind.values) {
      final r = ReportService.build(kind, FinanceSnapshot.empty, december, today: today);
      expect(r.kind, kind);
      expect(r.sections, isNotEmpty);
      for (final s in r.sections) {
        for (final row in [...s.rows, ?s.total]) {
          expect(row.length, s.columns.length, reason: '${kind.title} › ${s.title}');
        }
      }
    }
  });

  test('todas as linhas têm o número de colunas e os tipos declarados', () {
    final s = scenario();
    final p = ReportPeriod(date(2026, 11, 1), date(2027, 1, 31));
    for (final kind in ReportKind.values) {
      final r = ReportService.build(kind, s, p, today: today);
      for (final sec in r.sections) {
        for (final row in [...sec.rows, ?sec.total]) {
          expect(row.length, sec.columns.length, reason: '${kind.title} › ${sec.title}');
          for (var i = 0; i < row.length; i++) {
            final v = row[i];
            if (v == null) continue;
            // A linha de total leva o rótulo ("Total") na primeira coluna, mesmo que seja de data.
            if (identical(row, sec.total) && i == 0 && v is String) continue;
            final ok = switch (sec.columns[i].type) {
              ColumnType.text => v is String,
              ColumnType.date => v is DateTime,
              ColumnType.money => v is Money,
              ColumnType.percent => v is double,
              ColumnType.count => v is int,
            };
            expect(ok, isTrue, reason: '${kind.title} › ${sec.title} › ${sec.columns[i].label}: $v');
          }
        }
      }
    }
  });
}
