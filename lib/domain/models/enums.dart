/// Enumerações do domínio, com o valor gravado no banco (`db`) e o rótulo em pt-BR.
library;

/// Contrato comum: valor no banco + rótulo para a interface.
abstract interface class DbEnum {
  String get db;
  String get label;
}

T enumFromDb<T extends DbEnum>(List<T> values, Object? raw) {
  for (final v in values) {
    if (v.db == raw) return v;
  }
  throw FormatException('Valor desconhecido "$raw" para ${T.toString()}');
}

T? enumFromDbOrNull<T extends DbEnum>(List<T> values, Object? raw) =>
    raw == null ? null : enumFromDb(values, raw);

enum AccountType implements DbEnum {
  checking('checking', 'Conta corrente'),
  savings('savings', 'Conta poupança'),
  cash('cash', 'Dinheiro em espécie'),
  digitalWallet('digital_wallet', 'Carteira digital'),
  investment('investment', 'Conta de investimentos'),
  other('other', 'Outra');

  const AccountType(this.db, this.label);
  @override
  final String db;
  @override
  final String label;
}

enum CategoryKind implements DbEnum {
  income('income', 'Receita'),
  expense('expense', 'Despesa');

  const CategoryKind(this.db, this.label);
  @override
  final String db;
  @override
  final String label;
}

/// Tipo de lançamento no razão. Ver tabela em docs/ARQUITETURA.md.
enum EntryKind implements DbEnum {
  income('income', 'Receita'),
  expense('expense', 'Despesa'),
  transfer('transfer', 'Transferência'),
  cardPayment('card_payment', 'Pagamento de fatura'),
  investContribution('invest_contribution', 'Aporte'),
  investRedemption('invest_redemption', 'Resgate'),
  investYield('invest_yield', 'Rendimento');

  const EntryKind(this.db, this.label);
  @override
  final String db;
  @override
  final String label;

  bool get isInvestment =>
      this == investContribution || this == investRedemption || this == investYield;
}

enum EntryStatus implements DbEnum {
  pending('pending', 'Pendente'),
  paid('paid', 'Efetivado');

  const EntryStatus(this.db, this.label);
  @override
  final String db;
  @override
  final String label;
}

enum PaymentMethod implements DbEnum {
  pix('pix', 'Pix'),
  debit('debit', 'Cartão de débito'),
  credit('credit', 'Cartão de crédito'),
  cash('cash', 'Dinheiro'),
  boleto('boleto', 'Boleto'),
  transfer('transfer', 'Transferência'),
  autoDebit('auto_debit', 'Débito automático'),
  other('other', 'Outro');

  const PaymentMethod(this.db, this.label);
  @override
  final String db;
  @override
  final String label;
}

enum IncomeType implements DbEnum {
  fixed('fixed', 'Fixa'),
  variable('variable', 'Variável');

  const IncomeType(this.db, this.label);
  @override
  final String db;
  @override
  final String label;
}

enum Frequency implements DbEnum {
  weekly('weekly', 'Semanal', 0),
  monthly('monthly', 'Mensal', 1),
  bimonthly('bimonthly', 'Bimestral', 2),
  quarterly('quarterly', 'Trimestral', 3),
  semiannual('semiannual', 'Semestral', 6),
  yearly('yearly', 'Anual', 12);

  const Frequency(this.db, this.label, this.months);
  @override
  final String db;
  @override
  final String label;

  /// Intervalo em meses (0 para semanal).
  final int months;
}

enum InvestmentType implements DbEnum {
  cdb('cdb', 'CDB'),
  treasury('treasury', 'Tesouro Direto'),
  lciLca('lci_lca', 'LCI e LCA'),
  stock('stock', 'Ações'),
  reit('reit', 'Fundos imobiliários'),
  etf('etf', 'ETFs'),
  fund('fund', 'Fundos de investimento'),
  crypto('crypto', 'Criptomoedas'),
  other('other', 'Outros ativos');

  const InvestmentType(this.db, this.label);
  @override
  final String db;
  @override
  final String label;
}

enum PatrimonyNature implements DbEnum {
  asset('asset', 'Bem'),
  liability('liability', 'Dívida');

  const PatrimonyNature(this.db, this.label);
  @override
  final String db;
  @override
  final String label;
}

enum PatrimonyType implements DbEnum {
  vehicle('vehicle', 'Veículo', PatrimonyNature.asset),
  realEstate('real_estate', 'Imóvel', PatrimonyNature.asset),
  otherAsset('other_asset', 'Outro bem', PatrimonyNature.asset),
  financing('financing', 'Financiamento', PatrimonyNature.liability),
  loan('loan', 'Empréstimo', PatrimonyNature.liability),
  otherLiability('other_liability', 'Outra dívida', PatrimonyNature.liability);

  const PatrimonyType(this.db, this.label, this.nature);
  @override
  final String db;
  @override
  final String label;
  final PatrimonyNature nature;
}

enum GoalKind implements DbEnum {
  saving('saving', 'Meta de economia'),
  emergencyFund('emergency_fund', 'Reserva de emergência'),
  objective('objective', 'Objetivo financeiro');

  const GoalKind(this.db, this.label);
  @override
  final String db;
  @override
  final String label;
}

enum ThemePreference implements DbEnum {
  system('system', 'Automático'),
  light('light', 'Claro'),
  dark('dark', 'Escuro');

  const ThemePreference(this.db, this.label);
  @override
  final String db;
  @override
  final String label;
}
