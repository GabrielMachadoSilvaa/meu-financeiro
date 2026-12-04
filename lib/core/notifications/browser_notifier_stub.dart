/// Implementação vazia (Android, testes): notificações do navegador não existem aqui.
abstract final class BrowserNotifier {
  static bool get supported => false;
  static String get permission => 'unsupported';
  static Future<String> requestPermission() async => 'unsupported';
  static void show(String title, String body) {}

  static bool get enabled => false;
  static set enabled(bool value) {}

  static String? get lastNotifiedDay => null;
  static set lastNotifiedDay(String? value) {}
}
