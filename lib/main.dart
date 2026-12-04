import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/app.dart';
import 'app/env.dart';
import 'core/dates/clock.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  usePathUrlStrategy();

  // Idioma pt-BR e fuso America/Sao_Paulo.
  Intl.defaultLocale = 'pt_BR';
  await initializeDateFormatting('pt_BR');
  SaoPauloClock.init();

  if (!Env.isConfigured) {
    runApp(const ConfigErrorApp(
      message: 'O app foi compilado sem a configuração do Supabase. '
          'Rode com --dart-define-from-file=env/dev.json (veja docs/SETUP_SUPABASE.md).',
    ));
    return;
  }
  if (Env.looksLikeSecretKey) {
    runApp(const ConfigErrorApp(
      message: 'A chave configurada é SECRETA (service_role). Use a chave publishable/anon. '
          'Por segurança, o app não vai iniciar com essa chave.',
    ));
    return;
  }

  await Supabase.initialize(url: Env.supabaseUrl, publishableKey: Env.supabaseKey);
  runApp(const ProviderScope(child: MeuFinanceiroApp()));
}
