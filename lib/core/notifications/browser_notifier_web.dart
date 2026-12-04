import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// Notificações do navegador via Web Notifications API.
///
/// Só funcionam com o app aberto (não há servidor de push). A preferência e o
/// último dia avisado ficam no armazenamento local deste navegador.
abstract final class BrowserNotifier {
  static const _enabledKey = 'mf_notificacoes';
  static const _lastDayKey = 'mf_notificado_em';

  /// iPhone/iPad: o Safari só entrega notificações de sites com servidor de push
  /// (via service worker), que este app não tem — então lá não oferecemos.
  static bool get _isAppleMobile {
    final n = web.window.navigator;
    return RegExp('iPhone|iPad|iPod').hasMatch(n.userAgent) || (n.platform == 'MacIntel' && n.maxTouchPoints > 1);
  }

  static bool get supported => web.window.has('Notification') && !_isAppleMobile;

  /// 'granted', 'denied', 'default' ou 'unsupported'.
  static String get permission => supported ? web.Notification.permission : 'unsupported';

  static Future<String> requestPermission() async {
    if (!supported) return 'unsupported';
    final result = await web.Notification.requestPermission().toDart;
    return result.toDart;
  }

  static void show(String title, String body) {
    if (!supported || permission != 'granted') return;
    try {
      web.Notification(title, web.NotificationOptions(body: body, tag: 'meu-financeiro-lembretes'));
    } catch (_) {
      // Navegador que lista a API mas não deixa criar notificação: o aviso
      // continua visível no Dashboard e em Contas a pagar.
    }
  }

  static bool get enabled {
    try {
      return web.window.localStorage.getItem(_enabledKey) == '1';
    } catch (_) {
      return false;
    }
  }

  static set enabled(bool value) {
    try {
      web.window.localStorage.setItem(_enabledKey, value ? '1' : '0');
    } catch (_) {
      // Armazenamento bloqueado (ex.: navegação privada): a preferência não persiste.
    }
  }

  static String? get lastNotifiedDay {
    try {
      return web.window.localStorage.getItem(_lastDayKey);
    } catch (_) {
      return null;
    }
  }

  static set lastNotifiedDay(String? value) {
    try {
      if (value == null) {
        web.window.localStorage.removeItem(_lastDayKey);
      } else {
        web.window.localStorage.setItem(_lastDayKey, value);
      }
    } catch (_) {}
  }
}
