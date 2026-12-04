import 'package:timezone/data/latest_10y.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Relógio do sistema no fuso America/Sao_Paulo.
///
/// Garante que "hoje" seja o dia de Brasília mesmo que o aparelho esteja com
/// outro fuso configurado. Os serviços de domínio recebem `today` como
/// parâmetro, o que os mantém testáveis.
class SaoPauloClock {
  SaoPauloClock._();

  static bool _initialized = false;
  static late tz.Location _location;

  static void init() {
    if (_initialized) return;
    tzdata.initializeTimeZones();
    _location = tz.getLocation('America/Sao_Paulo');
    _initialized = true;
  }

  /// Instante atual em Brasília.
  static tz.TZDateTime now() {
    init();
    return tz.TZDateTime.now(_location);
  }

  /// Converte um instante (ex.: data e hora em UTC) para o horário de Brasília.
  static tz.TZDateTime at(DateTime instant) {
    init();
    return tz.TZDateTime.from(instant, _location);
  }

  /// Quanto falta para a próxima meia-noite em Brasília.
  static Duration untilNextDay() {
    final n = now();
    return tz.TZDateTime(_location, n.year, n.month, n.day + 1).difference(n);
  }

  /// Data de hoje em Brasília (meia-noite UTC, como as demais datas de negócio).
  static DateTime today() {
    final n = now();
    return DateTime.utc(n.year, n.month, n.day);
  }
}
