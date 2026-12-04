/// Notificações do navegador (Web). Em outras plataformas, nada acontece.
///
/// No iPhone/iPad o Safari só mostra notificações de sites com servidor de push
/// (que este app não usa); lá os avisos ficam no Dashboard e em Contas a pagar.
library;

export 'browser_notifier_stub.dart' if (dart.library.js_interop) 'browser_notifier_web.dart';
