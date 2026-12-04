import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:meu_financeiro/data/backup/backup_document.dart';

import 'backup_fixture.dart';

Map<String, dynamic> _tables(Map<String, dynamic> doc) => doc['tabelas'] as Map<String, dynamic>;

/// Espera que [doc] seja recusado com uma mensagem que contém [message].
void _rejects(Object? doc, String message) {
  expect(
    () => doc is String ? BackupDocument.parse(doc) : BackupDocument.fromJson(doc),
    throwsA(isA<BackupFormatException>().having((e) => e.message, 'mensagem', contains(message))),
  );
}

void main() {
  test('lê o backup: contagens, data e preferências', () {
    final doc = BackupDocument.parse(jsonEncode(sampleBackup()));
    expect(doc.createdAt, DateTime.utc(2026, 12, 3, 17, 30));
    expect(doc.counts, {
      'categories': 2,
      'accounts': 1,
      'credit_cards': 1,
      'investments': 0,
      'investment_valuations': 0,
      'patrimony_items': 0,
      'patrimony_valuations': 0,
      'recurrences': 0,
      'transactions': 2,
      'budgets': 1,
      'goals': 1,
      'goal_contributions': 1,
    });
    expect(doc.totalRecords, 9);
    expect(doc.settings?['budget_alert_percent'], 80);
  });

  test('o arquivo salvo é lido de volta sem perder nada', () {
    final doc = BackupDocument.fromJson(sampleBackup());
    final again = BackupDocument.parse(utf8.decode(doc.toBytes()));
    expect(again.json, doc.json);
    expect(again.counts, doc.counts);
  });

  test('tabela ausente vale como vazia', () {
    final raw = sampleBackup();
    _tables(raw).remove('recurrences');
    expect(BackupDocument.fromJson(raw).counts['recurrences'], 0);
  });

  test('recusa o que não é backup do app', () {
    _rejects('isto não é json', 'não é um JSON válido');
    _rejects('[1, 2]', 'não é um backup do Meu Financeiro');
    _rejects({'formato': 'outro-app', 'versao': 1}, 'não é um backup do Meu Financeiro');
  });

  test('recusa versão desconhecida, falta de data e de tabelas', () {
    _rejects(sampleBackup()..['versao'] = 2, 'versão mais nova do app');
    _rejects(sampleBackup()..['versao'] = 'um', 'Versão de backup desconhecida');
    _rejects(sampleBackup()..remove('gerado_em'), 'não informa quando foi gerado');
    _rejects(sampleBackup()..remove('tabelas'), 'não tem as tabelas');
  });

  test('recusa tabela com formato inválido', () {
    final notList = sampleBackup();
    _tables(notList)['transactions'] = {'id': 'x'};
    _rejects(notList, 'tabela de lançamentos está com formato inválido');

    final noId = sampleBackup();
    (_tables(noId)['accounts'] as List).add(<String, dynamic>{'name': 'sem id'});
    _rejects(noId, 'tabela de contas está com formato inválido');
  });

  test('recusa backup incompleto (registro apontando para algo que não está no arquivo)', () {
    final raw = sampleBackup();
    ((_tables(raw)['transactions'] as List).first as Map)['account_id'] = 'conta-que-sumiu';
    _rejects(raw, 'lançamentos apontam para contas que não estão no arquivo');

    final goals = sampleBackup();
    _tables(goals)['goals'] = <dynamic>[];
    _rejects(goals, 'aportes em metas apontam para metas');
  });
}
