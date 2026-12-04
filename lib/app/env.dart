import 'dart:convert';

/// Configuração do ambiente, informada no build via `--dart-define`:
///
/// ```
/// flutter run -d chrome --dart-define-from-file=env/dev.json
/// ```
///
/// O arquivo `env/dev.json` (fora do Git) contém apenas a URL do projeto e a
/// chave PÚBLICA (publishable/anon) do Supabase. A chave secreta (service_role)
/// nunca deve ser usada no app.
abstract final class Env {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  /// Endereço público do app web (usado no link de recuperação de senha).
  static const siteUrl = String.fromEnvironment('SITE_URL');

  static bool get isConfigured => supabaseUrl.isNotEmpty && supabaseKey.isNotEmpty;

  /// Bloqueia, por precaução, o uso acidental de uma chave secreta no app.
  static bool get looksLikeSecretKey => isSecretKey(supabaseKey);

  static bool isSecretKey(String key) {
    if (key.startsWith('sb_secret_')) return true;
    final parts = key.split('.');
    if (parts.length != 3) return false;
    try {
      final payload = utf8.decode(base64Url.decode(base64Url.normalize(parts[1])));
      return payload.contains('"service_role"');
    } on FormatException {
      return false;
    }
  }
}
