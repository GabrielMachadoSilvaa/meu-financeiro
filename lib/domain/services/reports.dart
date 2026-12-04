import '../../core/dates/dates.dart';
import '../../core/money/money.dart';
import '../models/entities.dart';
import '../models/enums.dart';
import '../models/ledger_entry.dart';
import '../models/report.dart';
import '../models/snapshot.dart';
import 'balances.dart';
import 'bills.dart';
import 'card_billing.dart';
import 'investments.dart';
import 'patrimony.dart';
import 'totals.dart';

/// Monta os relatórios da central a partir dos lançamentos.
///
/// Usa os mesmos serviços do Dashboard e das telas (totais por competência,
/// fluxo de caixa por pagamento, faturas, patrimônio, carteira), então um
/// número do relatório bate com o número da tela correspondente.
class ReportService {
  const ReportService._();

  static Report build(
    ReportKind kind,
    FinanceSnapshot s,
    ReportPeriod period, {
    required DateTime today,
    ComparisonMode compare = ComparisonMode.previousPeriod,
  }) {
    final b = _Builder(s, period, dateOf(today));
    return switch (kind) {
      ReportKind.monthlyIncome => b.monthly(income: true),
      ReportKind.monthlyExpense => b.monthly(income: false),
      ReportKind.expenseByCategory => b.byCategory(),
      ReportKind.cashFlow => b.cashFlow(),
      ReportKind.netWorth => b.netWorth(),
      ReportKind.investments => b.investments(),
      ReportKind.cards => b.cards(),
      ReportKind.pendingBills => b.pending(),
      ReportKind.comparison => b.comparison(compare),
    };
  }
}

const _money = ColumnType.money;
const _date = ColumnType.date;
const _percent = ColumnType.percent;
const _count = ColumnType.count;

const _competenceNote = 'Por competência: compras no cartão contam no mês de vencimento da fatura, e contas a '
    'pagar ou receber, no mês do vencimento.';
const _settlementNote = 'Pagamento de fatura não é despesa (só quita a dívida do cartão). Transferências entre '
    'suas contas, aportes e resgates também não entram.';

class _Builder {
  _Builder(this.s, this.p, this.today);

  final FinanceSnapshot s;
  final ReportPeriod p;
  final DateTime today;

  late final Map<String, Investment> _investments = {for (final i in s.investments) i.id: i};

  Report _report(
    ReportKind kind, {
    List<ReportFact> facts = const [],
    String? barsTitle,
    List<ReportBar> bars = const [],
    List<ReportSection> sections = const [],
    List<String> notes = const [],
    ReportPeriod? comparedTo,
  }) =>
      Report(
        kind: kind,
        period: p,
        generatedOn: today,
        comparedTo: comparedTo,
        facts: facts,
        barsTitle: barsTitle,
        bars: bars,
        sections: sections,
        notes: notes,
      );

  DateTime _cap(DateTime d) => d.isAfter(today) ? today : d;

  String _category(String? id, {bool income = false}) =>
      s.category(id)?.name ?? (id == null && income ? 'Rendimentos de investimentos' : 'Sem categoria');

  String _where(LedgerEntry e) =>
      e.cardId != null ? (s.card(e.cardId)?.name ?? 'Cartão') : (s.account(e.accountId)?.name ?? '—');

  static String _describe(LedgerEntry e) => e.installmentNumber != null && e.installmentCount != null
      ? '${e.description} (${e.installmentNumber}/${e.installmentCount})'
      : e.description;

  String _status(LedgerEntry e) {
    final income = e.countsAsIncome;
    if (e.isPaid) return income ? 'Recebida' : 'Paga';
    if ((e.dueOn ?? e.occurredOn).isBefore(today)) return 'Atrasada';
    return income ? 'A receber' : 'A pagar';
  }

  static double? _share(Money part, Money total) => total.isZero ? null : part.cents / total.cents * 100;

  static Money _average(Money total, int parts) => Money((total.cents / parts).round());

  static int _byDate(LedgerEntry a, LedgerEntry b) {
    final c = a.competenceOn.compareTo(b.competenceOn);
    return c != 0 ? c : a.occurredOn.compareTo(b.occurredOn);
  }

  // ── Categorias ────────────────────────────────────────────────────────────

  /// Categorias das [entries] em ordem decrescente de valor: (id, centavos, quantidade).
  List<(String?, int, int)> _categoryTotals(Iterable<LedgerEntry> entries, {bool income = false}) {
    final cents = <String?, int>{}, count = <String?, int>{};
    for (final e in entries) {
      cents[e.categoryId] = (cents[e.categoryId] ?? 0) + e.amount.cents;
      count[e.categoryId] = (count[e.categoryId] ?? 0) + 1;
    }
    final list = [for (final k in cents.keys) (k, cents[k]!, count[k]!)];
    list.sort((a, b) {
      final c = b.$2.compareTo(a.$2);
      return c != 0 ? c : _category(a.$1, income: income).compareTo(_category(b.$1, income: income));
    });
    return list;
  }

  ReportSection _categorySection(List<LedgerEntry> entries, {bool income = false, String title = 'Por categoria'}) {
    final total = Money.sum(entries.map((e) => e.amount));
    return ReportSection(
      title: title,
      columns: const [
        ReportColumn('Categoria'),
        ReportColumn('Lançamentos', _count),
        ReportColumn('Valor', _money),
        ReportColumn('% do total', _percent),
      ],
      rows: [
        for (final (id, cents, n) in _categoryTotals(entries, income: income))
          [_category(id, income: income), n, Money(cents), _share(Money(cents), total)],
      ],
      total: ['Total', entries.length, total, total.isZero ? null : 100.0],
    );
  }

  // ── Receitas mensais / Despesas mensais ───────────────────────────────────

  Report monthly({required bool income}) {
    final entries = s.entries
        .where((e) => (income ? e.countsAsIncome : e.countsAsExpense) && p.contains(e.competenceOn))
        .toList()
      ..sort(_byDate);
    final doneLabel = income ? 'Recebido' : 'Pago';
    final openLabel = income ? 'A receber' : 'A pagar';

    final rows = <List<Object?>>[];
    final bars = <ReportBar>[];
    var done = 0, open = 0;
    for (final m in p.months) {
      final (a, z) = p.clipMonth(m);
      final t = PeriodTotals.of(entries, from: a, to: z);
      final total = income ? t.income : t.expense;
      final pending = income ? t.incomePending : t.expensePending;
      rows.add([monthLabel(m), total - pending, pending, total]);
      bars.add(ReportBar(monthLabel(m), total));
      done += (total - pending).cents;
      open += pending.cents;
    }
    final total = Money(done + open);

    return _report(
      income ? ReportKind.monthlyIncome : ReportKind.monthlyExpense,
      facts: [
        ReportFact(income ? 'Total de receitas' : 'Total de despesas', total),
        ReportFact(doneLabel, Money(done)),
        ReportFact(openLabel, Money(open)),
        ReportFact('Média por mês', _average(total, p.monthCount)),
      ],
      barsTitle: income ? 'Receitas por mês' : 'Despesas por mês',
      bars: p.monthCount > 1 ? bars : const [],
      sections: [
        ReportSection(
          title: 'Por mês',
          columns: [
            const ReportColumn('Mês'),
            ReportColumn(doneLabel, _money),
            ReportColumn(openLabel, _money),
            const ReportColumn('Total', _money),
          ],
          rows: rows,
          total: ['Total', Money(done), Money(open), total],
        ),
        if (income) _categorySection(entries, income: true),
        ReportSection(
          title: 'Lançamentos',
          columns: [
            const ReportColumn('Data', _date),
            const ReportColumn('Competência'),
            const ReportColumn('Descrição'),
            const ReportColumn('Categoria'),
            ReportColumn(income ? 'Conta' : 'Conta/cartão'),
            const ReportColumn('Situação'),
            const ReportColumn('Valor', _money),
          ],
          rows: [
            for (final e in entries)
              [
                e.occurredOn,
                monthLabel(e.competenceOn),
                _describe(e),
                _category(e.categoryId, income: income),
                _where(e),
                _status(e),
                e.amount,
              ],
          ],
          total: ['Total', null, '${entries.length} lançamento${entries.length == 1 ? '' : 's'}', null, null, null, total],
          emptyText: income ? 'Nenhuma receita no período.' : 'Nenhuma despesa no período.',
        ),
      ],
      notes: [
        _competenceNote,
        if (!income) 'Compras parceladas entram uma parcela por fatura.',
        if (income) 'Rendimentos de investimentos creditados contam como receita.',
        _settlementNote,
      ],
    );
  }

  // ── Despesas por categoria ────────────────────────────────────────────────

  Report byCategory() {
    final entries = s.entries.where((e) => e.countsAsExpense && p.contains(e.competenceOn)).toList();
    final total = Money.sum(entries.map((e) => e.amount));
    final ranking = _categoryTotals(entries);

    final sections = [_categorySection(entries)];
    if (p.monthCount >= 2 && p.monthCount <= 12 && entries.isNotEmpty) {
      final months = p.months;
      final cell = <String?, Map<DateTime, int>>{};
      for (final e in entries) {
        final m = monthStart(e.competenceOn);
        final row = cell[e.categoryId] ??= {};
        row[m] = (row[m] ?? 0) + e.amount.cents;
      }
      Money? nz(int cents) => cents == 0 ? null : Money(cents);
      sections.add(ReportSection(
        title: 'Categoria × mês',
        columns: [
          const ReportColumn('Categoria'),
          for (final m in months) ReportColumn(monthLabel(m), _money),
          const ReportColumn('Total', _money),
        ],
        rows: [
          for (final (id, cents, _) in ranking)
            [_category(id), for (final m in months) nz(cell[id]![m] ?? 0), Money(cents)],
        ],
        total: [
          'Total',
          for (final m in months) nz(cell.values.fold<int>(0, (acc, r) => acc + (r[m] ?? 0))),
          total,
        ],
      ));
    }

    final top = ranking.isEmpty ? null : ranking.first;
    return _report(
      ReportKind.expenseByCategory,
      facts: [
        ReportFact('Total de despesas', total),
        ReportFact('Categorias com gastos', ranking.length, _count),
        ReportFact(
          'Maior categoria',
          top == null ? null : '${_category(top.$1)} (${formatPercentBr(_share(Money(top.$2), total)!)})',
          ColumnType.text,
        ),
        ReportFact('Média por mês', _average(total, p.monthCount)),
      ],
      barsTitle: 'Maiores categorias',
      bars: [for (final (id, cents, _) in ranking.take(10)) ReportBar(_category(id), Money(cents))],
      sections: sections,
      notes: [_competenceNote, 'Compras parceladas entram uma parcela por fatura.', _settlementNote],
    );
  }

  // ── Fluxo de caixa ────────────────────────────────────────────────────────

  Money _accountsBalance(DateTime asOf) =>
      Money.sum(BalanceService.balances(s.accounts, s.entries, asOf: asOf).values);

  Report cashFlow() {
    final rows = <List<Object?>>[];
    final bars = <ReportBar>[];
    for (final m in p.months) {
      final (a, z) = p.clipMonth(m);
      final c = CashFlow.of(s.entries, from: a, to: z);
      rows.add([monthLabel(m), c.totalIn, c.totalOut, c.net, a.isAfter(today) ? null : _accountsBalance(_cap(z))]);
      bars.add(ReportBar(monthLabel(m), c.net));
    }
    final cf = CashFlow.of(s.entries, from: p.from, to: p.to);
    final end = _cap(p.to);

    return _report(
      ReportKind.cashFlow,
      facts: [
        ReportFact('Entradas', cf.totalIn),
        ReportFact('Saídas', cf.totalOut),
        ReportFact('Resultado', cf.net),
        ReportFact('Saldo nas contas em ${formatDateBr(end)}', _accountsBalance(end)),
      ],
      barsTitle: 'Resultado por mês',
      bars: p.monthCount > 1 ? bars : const [],
      sections: [
        ReportSection(
          title: 'Por mês',
          columns: const [
            ReportColumn('Mês'),
            ReportColumn('Entradas', _money),
            ReportColumn('Saídas', _money),
            ReportColumn('Resultado', _money),
            ReportColumn('Saldo no fim', _money),
          ],
          rows: rows,
          total: ['Total', cf.totalIn, cf.totalOut, cf.net, null],
        ),
        ReportSection(
          title: 'Composição do período',
          columns: const [ReportColumn('Movimento'), ReportColumn('Valor', _money)],
          rows: [
            ['Receitas recebidas em conta', cf.operatingIn],
            ['Resgates de investimentos', cf.investedIn],
            ['Despesas pagas em conta', -cf.operatingOut],
            ['Faturas de cartão pagas', -cf.cardPayments],
            ['Aportes em investimentos', -cf.investedOut],
          ],
          total: ['Resultado do período', cf.net],
        ),
      ],
      notes: const [
        'Pela data de pagamento: só entra o que já foi efetivado em alguma conta.',
        'Compras no cartão aparecem quando a fatura é paga. Transferências entre suas contas não alteram o caixa.',
        'Saldo no fim soma todas as contas cadastradas (no mês atual, o saldo de hoje).',
      ],
    );
  }

  // ── Evolução patrimonial ──────────────────────────────────────────────────

  Report netWorth() {
    const columns = [
      ReportColumn('Mês'),
      ReportColumn('Contas', _money),
      ReportColumn('Investimentos', _money),
      ReportColumn('Bens', _money),
      ReportColumn('Dívidas de cartão', _money),
      ReportColumn('Outras dívidas', _money),
      ReportColumn('Patrimônio líquido', _money),
      ReportColumn('Variação no mês', _money),
    ];
    const notes = [
      'Valores no último dia de cada mês (no mês atual, hoje).',
      'Patrimônio líquido = contas + investimentos + bens − dívidas de cartão − outras dívidas.',
      'Investimentos pelo último valor de mercado informado; sem avaliação, pelo valor aplicado. '
          'Nenhuma cotação é inventada.',
    ];
    if (p.from.isAfter(today)) {
      return _report(
        ReportKind.netWorth,
        sections: [
          const ReportSection(
            title: 'Mês a mês',
            columns: columns,
            rows: [],
            emptyText: 'O período escolhido ainda não começou.',
          ),
        ],
        notes: notes,
      );
    }

    final start = PatrimonyService.at(s, p.from.subtract(const Duration(days: 1)));
    final rows = <List<Object?>>[];
    final bars = <ReportBar>[];
    var previous = start.netWorth;
    var end = start;
    for (final m in p.months) {
      final (a, z) = p.clipMonth(m);
      if (a.isAfter(today)) break;
      final nw = PatrimonyService.at(s, _cap(z));
      rows.add([
        monthLabel(m),
        nw.accounts,
        nw.investments,
        nw.otherAssets,
        nw.cardDebt,
        nw.otherLiabilities,
        nw.netWorth,
        nw.netWorth - previous,
      ]);
      bars.add(ReportBar(monthLabel(m), nw.netWorth));
      previous = nw.netWorth;
      end = nw;
    }

    return _report(
      ReportKind.netWorth,
      facts: [
        ReportFact('Patrimônio em ${formatDateBr(start.date)}', start.netWorth),
        ReportFact('Patrimônio em ${formatDateBr(end.date)}', end.netWorth),
        ReportFact('Variação no período', end.netWorth - start.netWorth),
        ReportFact('Variação (%)', percentChange(start.netWorth, end.netWorth), _percent),
        ReportFact('Ativos em ${formatDateBr(end.date)}', end.assets),
        ReportFact('Passivos em ${formatDateBr(end.date)}', end.liabilities),
      ],
      barsTitle: 'Patrimônio líquido no fim do mês',
      bars: rows.length > 1 ? bars : const [],
      sections: [ReportSection(title: 'Mês a mês', columns: columns, rows: rows)],
      notes: notes,
    );
  }

  // ── Investimentos ─────────────────────────────────────────────────────────

  Report investments() {
    final asOf = _cap(p.to);
    final positions = InvestmentService.positions(
      s.investments,
      s.entries,
      s.investmentValuations,
      asOf: asOf,
    )
        .where((x) => !x.contributed.isZero || !x.currentValue.isZero || !x.redeemed.isZero || !x.totalYields.isZero)
        .toList()
      ..sort((a, b) => b.currentValue.compareTo(a.currentValue));

    final value = InvestmentService.totalValue(positions);
    final contributed = Money.sum(positions.map((x) => x.contributed));
    final profit = Money.sum(positions.map((x) => x.profit));
    final withoutValuation = positions.where((x) => !x.hasValuation && x.currentValue.isPositive).length;

    final allocation = InvestmentService.allocation(positions).entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final moves = s.entries.where((e) => e.kind.isInvestment && p.contains(e.occurredOn)).toList()
      ..sort((a, b) => a.occurredOn.compareTo(b.occurredOn));
    Money movedOf(EntryKind k) => Money.sum(moves.where((e) => e.kind == k).map((e) => e.amount));

    return _report(
      ReportKind.investments,
      facts: [
        ReportFact('Carteira em ${formatDateBr(asOf)}', value),
        ReportFact('Aportes no período', movedOf(EntryKind.investContribution)),
        ReportFact('Resgates no período', movedOf(EntryKind.investRedemption)),
        ReportFact('Rendimentos no período', movedOf(EntryKind.investYield)),
        ReportFact('Lucro acumulado', profit),
        if (withoutValuation > 0)
          ReportFact(
            'Sem valor de mercado informado',
            '$withoutValuation investimento${withoutValuation == 1 ? '' : 's'}',
            ColumnType.text,
          ),
      ],
      barsTitle: 'Valor atual por investimento',
      bars: [
        for (final x in positions.where((x) => x.currentValue.isPositive).take(12))
          ReportBar(x.investment.name, x.currentValue),
      ],
      sections: [
        ReportSection(
          title: 'Carteira em ${formatDateBr(asOf)}',
          columns: const [
            ReportColumn('Investimento'),
            ReportColumn('Tipo'),
            ReportColumn('Aportado', _money),
            ReportColumn('Resgatado', _money),
            ReportColumn('Rendimentos', _money),
            ReportColumn('Valor atual', _money),
            ReportColumn('Lucro', _money),
            ReportColumn('Rentabilidade', _percent),
            ReportColumn('Última avaliação', _date),
          ],
          rows: [
            for (final x in positions)
              [
                x.investment.name,
                x.investment.type.label,
                x.contributed,
                x.redeemed,
                x.totalYields,
                x.currentValue,
                x.profit,
                x.returnPercent,
                x.lastValuationOn,
              ],
          ],
          total: [
            'Total',
            null,
            contributed,
            Money.sum(positions.map((x) => x.redeemed)),
            Money.sum(positions.map((x) => x.totalYields)),
            value,
            profit,
            _share(profit, contributed),
            null,
          ],
          emptyText: 'Nenhum investimento com movimentação até a data final.',
        ),
        ReportSection(
          title: 'Por tipo',
          columns: const [
            ReportColumn('Tipo'),
            ReportColumn('Valor atual', _money),
            ReportColumn('% da carteira', _percent),
          ],
          rows: [for (final a in allocation) [a.key.label, a.value, _share(a.value, value)]],
          total: ['Total', value, value.isZero ? null : 100.0],
        ),
        ReportSection(
          title: 'Movimentações no período',
          columns: const [
            ReportColumn('Data', _date),
            ReportColumn('Investimento'),
            ReportColumn('Movimento'),
            ReportColumn('Conta'),
            ReportColumn('Valor', _money),
          ],
          rows: [
            for (final e in moves)
              [
                e.occurredOn,
                _investments[e.investmentId]?.name ?? '—',
                e.kind.label,
                e.accountId != null
                    ? (s.account(e.accountId)?.name ?? '—')
                    : (e.kind == EntryKind.investYield ? 'No próprio investimento' : '—'),
                e.amount,
              ],
          ],
          emptyText: 'Nenhum aporte, resgate ou rendimento no período.',
        ),
      ],
      notes: const [
        'Carteira na data final do período (ou hoje, se o período termina depois de hoje).',
        'Valor atual = último valor de mercado informado, ajustado pelas movimentações seguintes. '
            '"—" em Última avaliação: nenhum valor informado, então o valor atual é o valor aplicado.',
        'Lucro = valor atual + resgates + rendimentos pagos em conta − aportes. Rentabilidade = lucro ÷ aportes.',
      ],
    );
  }

  // ── Cartões de crédito ────────────────────────────────────────────────────

  Report cards() {
    final invoices = <(CreditCard, Invoice)>[
      for (final c in s.cards)
        for (final inv in CardService.invoices(c, s.entries))
          if (p.contains(inv.dueOn)) (c, inv),
    ]..sort((a, b) {
        final d = a.$2.dueOn.compareTo(b.$2.dueOn);
        return d != 0 ? d : a.$1.name.compareTo(b.$1.name);
      });
    final purchases = [
      for (final (c, inv) in invoices)
        for (final e in inv.purchases) (c, e),
    ]..sort((a, b) => a.$2.occurredOn.compareTo(b.$2.occurredOn));

    final total = Money.sum(invoices.map((x) => x.$2.total));
    final paid = Money.sum(invoices.map((x) => x.$2.paid));
    final open = Money.sum(invoices.map((x) => x.$2.remaining).where((m) => m.isPositive));

    final byMonth = <DateTime, int>{};
    for (final (_, inv) in invoices) {
      final m = monthStart(inv.dueOn);
      byMonth[m] = (byMonth[m] ?? 0) + inv.total.cents;
    }
    final active = s.cards.where((c) => !c.isArchived).toList();

    return _report(
      ReportKind.cards,
      facts: [
        ReportFact('Total das faturas', total),
        ReportFact('Pago', paid),
        ReportFact('Em aberto', open),
        ReportFact('Compras', purchases.length, _count),
      ],
      barsTitle: 'Faturas por mês de vencimento',
      bars: byMonth.length > 1
          ? [for (final m in byMonth.keys.toList()..sort()) ReportBar(monthLabel(m), Money(byMonth[m]!))]
          : const [],
      sections: [
        ReportSection(
          title: 'Faturas',
          columns: const [
            ReportColumn('Cartão'),
            ReportColumn('Fechamento', _date),
            ReportColumn('Vencimento', _date),
            ReportColumn('Total', _money),
            ReportColumn('Pago', _money),
            ReportColumn('Falta pagar', _money),
            ReportColumn('Situação'),
          ],
          rows: [
            for (final (c, inv) in invoices)
              [c.name, inv.closingOn, inv.dueOn, inv.total, inv.paid, inv.remaining, inv.statusOn(today).label],
          ],
          total: ['Total', null, null, total, paid, total - paid, null],
          emptyText: 'Nenhuma fatura vence no período.',
        ),
        _categorySection([for (final (_, e) in purchases) e], title: 'Compras por categoria'),
        ReportSection(
          title: 'Compras',
          columns: const [
            ReportColumn('Data', _date),
            ReportColumn('Cartão'),
            ReportColumn('Descrição'),
            ReportColumn('Categoria'),
            ReportColumn('Fatura', _date),
            ReportColumn('Valor', _money),
          ],
          rows: [
            for (final (c, e) in purchases)
              [e.occurredOn, c.name, _describe(e), _category(e.categoryId), e.invoiceDueOn, e.amount],
          ],
          total: ['Total', null, '${purchases.length} compra${purchases.length == 1 ? '' : 's'}', null, null, total],
          emptyText: 'Nenhuma compra nas faturas do período.',
        ),
        ReportSection(
          title: 'Limites hoje (${formatDateBr(today)})',
          columns: const [
            ReportColumn('Cartão'),
            ReportColumn('Limite', _money),
            ReportColumn('Utilizado', _money),
            ReportColumn('Disponível', _money),
          ],
          rows: [
            for (final c in active)
              [c.name, c.limit, CardService.usedLimit(c.id, s.entries), CardService.availableLimit(c, s.entries)],
          ],
          emptyText: 'Nenhum cartão ativo.',
        ),
      ],
      notes: const [
        'Faturas com vencimento dentro do período. Cada compra é despesa uma única vez, na fatura em que entra.',
        'O pagamento da fatura só quita a dívida: reduz o saldo da conta e o limite utilizado, mas não é despesa.',
        'Limites: situação de hoje, contando todas as parcelas futuras.',
      ],
    );
  }

  // ── Contas pendentes ──────────────────────────────────────────────────────

  Report pending() {
    final days = s.settings.billReminderDays;
    bool inScope(Commitment c) =>
        !c.dueOn.isAfter(p.to) && (!c.dueOn.isBefore(p.from) || c.state == BillState.overdue);
    final pay = payables(s, today: today, reminderDays: days).where(inScope).toList();
    final receive = receivables(s, today: today, reminderDays: days).where(inScope).toList();

    List<Object?> row(Commitment c) => c.isInvoice
        ? [
            c.dueOn,
            'Fatura ${c.card!.name}',
            'Cartão de crédito',
            s.account(c.card!.paymentAccountId)?.name ?? '—',
            c.state.label,
            c.amount,
          ]
        : [
            c.dueOn,
            _describe(c.entry!),
            _category(c.entry!.categoryId, income: c.isIncome),
            _where(c.entry!),
            c.state.label,
            c.amount,
          ];
    ReportSection section(String title, List<Commitment> items, String empty) => ReportSection(
          title: title,
          columns: const [
            ReportColumn('Vencimento', _date),
            ReportColumn('Descrição'),
            ReportColumn('Categoria'),
            ReportColumn('Conta/cartão'),
            ReportColumn('Situação'),
            ReportColumn('Valor', _money),
          ],
          rows: [for (final c in items) row(c)],
          total: ['Total', '${items.length} conta${items.length == 1 ? '' : 's'}', null, null, null, _sum(items)],
          emptyText: empty,
        );

    final toPay = _sum(pay);
    final toReceive = _sum(receive);
    return _report(
      ReportKind.pendingBills,
      facts: [
        ReportFact('A pagar', toPay),
        ReportFact('A receber', toReceive),
        ReportFact('Saldo previsto', toReceive - toPay),
        ReportFact('A pagar em atraso', _sum(pay.where((c) => c.state == BillState.overdue))),
        ReportFact('A receber em atraso', _sum(receive.where((c) => c.state == BillState.overdue))),
      ],
      sections: [
        section('A pagar', pay, 'Nenhuma conta a pagar em aberto no período.'),
        section('A receber', receive, 'Nenhuma conta a receber em aberto no período.'),
      ],
      notes: [
        'Inclui as contas atrasadas de antes do período, porque continuam em aberto.',
        'Faturas de cartão entram depois do fechamento, pelo valor que falta pagar.',
        'Situação em ${formatDateBr(today)}. "Próxima do vencimento" usa o aviso de '
            '$days dia${days == 1 ? '' : 's'} das Configurações.',
      ],
    );
  }

  static Money _sum(Iterable<Commitment> items) => Money.sum(items.map((c) => c.amount));

  // ── Comparativo entre períodos ────────────────────────────────────────────

  Report comparison(ComparisonMode mode) {
    final q = mode.apply(p);
    final a = PeriodTotals.of(s.entries, from: p.from, to: p.to);
    final b = PeriodTotals.of(s.entries, from: q.from, to: q.to);
    final ca = CashFlow.of(s.entries, from: p.from, to: p.to);
    final cb = CashFlow.of(s.entries, from: q.from, to: q.to);
    final na = PatrimonyService.at(s, _cap(p.to));
    final nb = PatrimonyService.at(s, _cap(q.to));

    List<Object?> line(String label, Money x, Money y) => [label, x, y, x - y, percentChange(y, x)];
    const columns = [
      ReportColumn('Item'),
      ReportColumn('Período atual', _money),
      ReportColumn('Comparação', _money),
      ReportColumn('Diferença', _money),
      ReportColumn('Variação', _percent),
    ];

    ReportSection categories(CategoryKind kind, String title) {
      final income = kind == CategoryKind.income;
      final ma = totalsByCategory(s.entries, kind: kind, from: p.from, to: p.to);
      final mb = totalsByCategory(s.entries, kind: kind, from: q.from, to: q.to);
      final keys = {...ma.keys, ...mb.keys}.toList()
        ..sort((x, y) {
          final c = (ma[y] ?? Money.zero).compareTo(ma[x] ?? Money.zero);
          if (c != 0) return c;
          final d = (mb[y] ?? Money.zero).compareTo(mb[x] ?? Money.zero);
          return d != 0 ? d : _category(x, income: income).compareTo(_category(y, income: income));
        });
      final ta = Money.sum(ma.values), tb = Money.sum(mb.values);
      return ReportSection(
        title: title,
        columns: [const ReportColumn('Categoria'), ...columns.skip(1)],
        rows: [
          for (final k in keys) line(_category(k, income: income), ma[k] ?? Money.zero, mb[k] ?? Money.zero),
        ],
        total: line('Total', ta, tb),
        emptyText: income ? 'Nenhuma receita nos dois períodos.' : 'Nenhuma despesa nos dois períodos.',
      );
    }

    return _report(
      ReportKind.comparison,
      comparedTo: q,
      facts: [
        ReportFact('Receitas', a.income),
        ReportFact('Variação das receitas', percentChange(b.income, a.income), _percent),
        ReportFact('Despesas', a.expense),
        ReportFact('Variação das despesas', percentChange(b.expense, a.expense), _percent),
      ],
      sections: [
        ReportSection(
          title: 'Visão geral',
          columns: columns,
          rows: [
            line('Receitas', a.income, b.income),
            line('Despesas', a.expense, b.expense),
            line('Resultado (receitas − despesas)', a.result, b.result),
            line('Entradas nas contas', ca.totalIn, cb.totalIn),
            line('Saídas das contas', ca.totalOut, cb.totalOut),
            line('Patrimônio líquido no fim', na.netWorth, nb.netWorth),
          ],
        ),
        categories(CategoryKind.expense, 'Despesas por categoria'),
        categories(CategoryKind.income, 'Receitas por categoria'),
      ],
      notes: [
        'Período atual: ${p.label}. Comparação (${mode.label.toLowerCase()}): ${q.label}.',
        'Receitas e despesas por competência; entradas e saídas das contas pela data de pagamento.',
        'Variação = (atual − comparação) ÷ comparação. "—" quando a comparação é zero.',
      ],
    );
  }
}
