/// Utilitários de datas de negócio.
///
/// Datas financeiras (compra, vencimento, pagamento) não têm hora nem fuso:
/// são representadas como `DateTime.utc(ano, mês, dia)` à meia-noite UTC, o que
/// evita deslocamentos de um dia ao converter entre fusos. O "hoje" do sistema é
/// calculado no fuso America/Sao_Paulo (ver `clock.dart`).
library;

const List<String> kMonthNamesPt = [
  'janeiro', 'fevereiro', 'março', 'abril', 'maio', 'junho',
  'julho', 'agosto', 'setembro', 'outubro', 'novembro', 'dezembro',
];

const List<String> kMonthShortPt = [
  'jan', 'fev', 'mar', 'abr', 'mai', 'jun', 'jul', 'ago', 'set', 'out', 'nov', 'dez',
];

/// Cria uma data de negócio (meia-noite UTC).
DateTime date(int year, int month, int day) => DateTime.utc(year, month, day);

/// Remove hora/fuso, mantendo o dia do calendário de [value].
DateTime dateOf(DateTime value) => DateTime.utc(value.year, value.month, value.day);

int daysInMonth(int year, int month) => DateTime.utc(year, month + 1, 0).day;

/// Data com o dia ajustado ao último dia do mês quando ele não existe
/// (ex.: dia 31 em fevereiro → 28/29).
DateTime clampedDate(int year, int month, int day) {
  final normalized = DateTime.utc(year, month, 1);
  final last = daysInMonth(normalized.year, normalized.month);
  return DateTime.utc(normalized.year, normalized.month, day > last ? last : day);
}

/// Soma [months] meses mantendo o dia [anchorDay] (ou o dia de [from]),
/// ajustado ao fim do mês quando necessário.
DateTime addMonths(DateTime from, int months, {int? anchorDay}) {
  final target = DateTime.utc(from.year, from.month + months, 1);
  return clampedDate(target.year, target.month, anchorDay ?? from.day);
}

DateTime monthStart(DateTime d) => DateTime.utc(d.year, d.month, 1);

DateTime monthEnd(DateTime d) => DateTime.utc(d.year, d.month + 1, 0);

bool sameMonth(DateTime a, DateTime b) => a.year == b.year && a.month == b.month;

/// Diferença em dias de calendário (b − a).
int daysBetween(DateTime a, DateTime b) => dateOf(b).difference(dateOf(a)).inDays;

/// `2026-12-03` → DateTime.utc(2026, 12, 3).
DateTime parseDbDate(String value) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(value);
  if (m == null) throw FormatException('Data inválida do banco: $value');
  return DateTime.utc(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
}

DateTime? parseDbDateOrNull(Object? value) =>
    value == null ? null : parseDbDate(value as String);

/// DateTime → `2026-12-03` (formato do PostgreSQL).
String toDbDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';

/// DateTime → `03/12/2026`.
String formatDateBr(DateTime d) => '${_two(d.day)}/${_two(d.month)}/${d.year}';

/// `03/12/2026` → DateTime.utc(2026, 12, 3). Retorna null se inválida.
DateTime? tryParseDateBr(String input) {
  final m = RegExp(r'^\s*(\d{1,2})/(\d{1,2})/(\d{4})\s*$').firstMatch(input);
  if (m == null) return null;
  final day = int.parse(m.group(1)!);
  final month = int.parse(m.group(2)!);
  final year = int.parse(m.group(3)!);
  if (month < 1 || month > 12 || day < 1 || day > daysInMonth(year, month)) return null;
  return DateTime.utc(year, month, day);
}

/// `dezembro de 2026`.
String formatMonthYear(DateTime d) => '${kMonthNamesPt[d.month - 1]} de ${d.year}';

/// `dez/26`.
String formatMonthShort(DateTime d) =>
    '${kMonthShortPt[d.month - 1]}/${(d.year % 100).toString().padLeft(2, '0')}';

String _two(int v) => v.toString().padLeft(2, '0');
