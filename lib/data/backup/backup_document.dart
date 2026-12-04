import 'dart:convert';
import 'dart:typed_data';

/// Arquivo de backup do Meu Financeiro (JSON, formato versão 1).
///
/// O conteúdo é montado pelo banco (`public.export_backup`) e devolvido como
/// está para `public.restore_backup`. Aqui ele é conferido antes de qualquer
/// coisa ser apagada: formato, versão, tabelas e as ligações entre registros
/// (um lançamento não pode apontar para uma conta que não está no arquivo).
class BackupDocument {
  BackupDocument._(this.json, this.createdAt, this.tables, this.settings);

  static const format = 'meu-financeiro-backup';
  static const version = 1;

  /// Tabelas na ordem em que a restauração grava.
  static const tableNames = [
    'categories',
    'accounts',
    'credit_cards',
    'investments',
    'investment_valuations',
    'patrimony_items',
    'patrimony_valuations',
    'recurrences',
    'transactions',
    'budgets',
    'goals',
    'goal_contributions',
  ];

  static const tableLabels = {
    'categories': 'Categorias',
    'accounts': 'Contas',
    'credit_cards': 'Cartões',
    'investments': 'Investimentos',
    'investment_valuations': 'Avaliações de investimentos',
    'patrimony_items': 'Bens e dívidas',
    'patrimony_valuations': 'Valores de bens e dívidas',
    'recurrences': 'Recorrências',
    'transactions': 'Lançamentos',
    'budgets': 'Limites de orçamento',
    'goals': 'Metas',
    'goal_contributions': 'Aportes em metas',
  };

  /// Ligações conferidas: tabela → (coluna → tabela de destino).
  static const _references = {
    'credit_cards': {'payment_account_id': 'accounts'},
    'investment_valuations': {'investment_id': 'investments'},
    'patrimony_valuations': {'item_id': 'patrimony_items'},
    'recurrences': {'category_id': 'categories', 'account_id': 'accounts', 'card_id': 'credit_cards'},
    'transactions': {
      'account_id': 'accounts',
      'to_account_id': 'accounts',
      'card_id': 'credit_cards',
      'category_id': 'categories',
      'investment_id': 'investments',
      'recurrence_id': 'recurrences',
    },
    'budgets': {'category_id': 'categories'},
    'goals': {'account_id': 'accounts'},
    'goal_contributions': {'goal_id': 'goals'},
  };

  /// O documento inteiro, como foi lido (é o que vai para a restauração).
  final Map<String, dynamic> json;

  /// Instante em que o backup foi gerado (UTC).
  final DateTime createdAt;
  final Map<String, List<Map<String, dynamic>>> tables;
  final Map<String, dynamic>? settings;

  /// Quantidade de registros por tabela.
  Map<String, int> get counts => {for (final t in tableNames) t: tables[t]!.length};

  int get totalRecords => counts.values.fold(0, (a, b) => a + b);

  /// JSON legível (indentado), em UTF-8.
  Uint8List toBytes() => utf8.encode(const JsonEncoder.withIndent('  ').convert(json));

  /// Confere um documento já decodificado (por exemplo, o que o banco devolveu).
  static BackupDocument fromJson(Object? decoded) {
    if (decoded is! Map<String, dynamic> || decoded['formato'] != format) {
      throw const BackupFormatException('Este arquivo não é um backup do Meu Financeiro.');
    }
    final v = decoded['versao'];
    if (v is! num || v != version) {
      throw BackupFormatException(
        v is num && v > version
            ? 'Este backup foi feito por uma versão mais nova do app (formato $v).'
            : 'Versão de backup desconhecida ($v).',
      );
    }
    final createdRaw = decoded['gerado_em'];
    final createdAt = createdRaw is String ? DateTime.tryParse(createdRaw) : null;
    if (createdAt == null) {
      throw const BackupFormatException('O backup não informa quando foi gerado.');
    }
    final rawTables = decoded['tabelas'];
    if (rawTables is! Map<String, dynamic>) {
      throw const BackupFormatException('O backup não tem as tabelas de dados.');
    }

    final tables = <String, List<Map<String, dynamic>>>{};
    for (final name in tableNames) {
      final raw = rawTables[name];
      if (raw == null) {
        tables[name] = const [];
        continue;
      }
      if (raw is! List || raw.any((r) => r is! Map<String, dynamic> || r['id'] is! String)) {
        throw BackupFormatException('A tabela de ${tableLabels[name]!.toLowerCase()} está com formato inválido.');
      }
      tables[name] = raw.cast<Map<String, dynamic>>();
    }
    final settings = rawTables['settings'];
    if (settings != null && settings is! Map<String, dynamic>) {
      throw const BackupFormatException('As preferências do backup estão com formato inválido.');
    }

    // Ligações: tudo o que é referenciado precisa estar no próprio arquivo.
    final ids = {for (final t in tableNames) t: {for (final r in tables[t]!) r['id'] as String}};
    _references.forEach((table, columns) {
      for (final row in tables[table]!) {
        columns.forEach((column, target) {
          final ref = row[column];
          if (ref != null && !ids[target]!.contains(ref)) {
            throw BackupFormatException(
              'O backup está incompleto: ${tableLabels[table]!.toLowerCase()} apontam para '
              '${tableLabels[target]!.toLowerCase()} que não estão no arquivo.',
            );
          }
        });
      }
    });

    return BackupDocument._(decoded, createdAt.toUtc(), tables, settings as Map<String, dynamic>?);
  }

  /// Lê o texto de um arquivo de backup.
  static BackupDocument parse(String text) {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw const BackupFormatException('O arquivo não é um JSON válido.');
    }
    return fromJson(decoded);
  }
}

/// Problema no arquivo de backup, com mensagem para o usuário.
class BackupFormatException implements Exception {
  const BackupFormatException(this.message);
  final String message;

  @override
  String toString() => message;
}
