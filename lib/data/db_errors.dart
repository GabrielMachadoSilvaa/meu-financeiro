import 'package:supabase_flutter/supabase_flutter.dart';

/// Traduz erros do banco/servidor para mensagens claras em português.
String dbErrorMessage(Object error) {
  if (error is PostgrestException) {
    switch (error.code) {
      case '23503':
        return 'Não é possível concluir: há lançamentos ou cadastros ligados a este registro. '
            'Arquive em vez de excluir.';
      case '23505':
        return 'Já existe um registro com esse nome.';
      case '23514':
        return 'Os dados não passaram na validação do banco. Revise os campos.';
      case '42501':
        return 'Sem permissão para esta operação. Entre novamente.';
      case 'PGRST301':
      case 'PGRST303':
        return 'Sua sessão expirou. Entre novamente.';
    }
    if (error.message.contains('Categoria incompatível')) {
      return 'A categoria não combina com o tipo do lançamento.';
    }
    return 'O servidor recusou a operação: ${error.message}';
  }
  if (error is AuthException) return 'Sua sessão expirou. Entre novamente.';
  if (error is ArgumentError) return error.message?.toString() ?? 'Dados inválidos.';
  return 'Não foi possível falar com o servidor. Verifique a conexão e tente de novo.';
}
