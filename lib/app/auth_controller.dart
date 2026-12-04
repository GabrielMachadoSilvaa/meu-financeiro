import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Estado de autenticação (sessão e modo de redefinição de senha).
///
/// É um [ChangeNotifier] para que o roteador reavalie as rotas protegidas a
/// cada login, logout ou expiração de sessão.
class AuthController extends ChangeNotifier {
  AuthController(this._auth) {
    _session = _auth.currentSession;
    _sub = _auth.onAuthStateChange.listen(
      (state) {
        _session = state.session;
        switch (state.event) {
          case AuthChangeEvent.passwordRecovery:
            _recovering = true;
          case AuthChangeEvent.signedOut:
            _recovering = false;
          default:
            break;
        }
        notifyListeners();
      },
      // Links de e-mail inválidos/expirados chegam aqui; o usuário segue no login.
      onError: (Object _) => notifyListeners(),
    );
  }

  final GoTrueClient _auth;
  late final StreamSubscription<AuthState> _sub;
  Session? _session;
  bool _recovering = false;

  bool get isSignedIn => _session != null;
  bool get isRecoveringPassword => _recovering;
  String? get email => _session?.user.email;
  String? get userId => _session?.user.id;

  Future<void> signIn({required String email, required String password}) async {
    await _auth.signInWithPassword(email: email.trim(), password: password);
  }

  Future<void> sendPasswordReset(String email, {String? redirectTo}) =>
      _auth.resetPasswordForEmail(email.trim(), redirectTo: redirectTo);

  Future<void> updatePassword(String newPassword) async {
    await _auth.updateUser(UserAttributes(password: newPassword));
    _recovering = false;
    notifyListeners();
  }

  Future<void> signOut() => _auth.signOut();

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

final authControllerProvider = Provider<AuthController>((ref) {
  final controller = AuthController(Supabase.instance.client.auth);
  ref.onDispose(controller.dispose);
  return controller;
});

/// Id do usuário logado. Só muda no login/logout (não a cada renovação de
/// token), para que os dados sejam recarregados apenas quando o dono muda.
final authUserIdProvider = NotifierProvider<AuthUserId, String?>(AuthUserId.new);

class AuthUserId extends Notifier<String?> {
  @override
  String? build() {
    final auth = ref.watch(authControllerProvider);
    void listener() => state = auth.userId;
    auth.addListener(listener);
    ref.onDispose(() => auth.removeListener(listener));
    return auth.userId;
  }

  @override
  bool updateShouldNotify(String? previous, String? next) => previous != next;
}

/// Regras mínimas de senha (o Supabase também valida no servidor).
String? validateNewPassword(String? value) {
  final v = value ?? '';
  if (v.length < 10) return 'Use pelo menos 10 caracteres.';
  if (!RegExp(r'[A-Za-z]').hasMatch(v) || !RegExp(r'\d').hasMatch(v)) {
    return 'Combine letras e números.';
  }
  return null;
}

String? validateEmail(String? value) {
  final v = (value ?? '').trim();
  if (v.isEmpty) return 'Informe o e-mail.';
  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v)) return 'E-mail inválido.';
  return null;
}

/// Traduz erros de autenticação para mensagens em português.
String authErrorMessage(Object error) {
  if (error is AuthException) {
    switch (error.code) {
      case 'invalid_credentials':
        return 'E-mail ou senha incorretos.';
      case 'email_not_confirmed':
        return 'Confirme o e-mail antes de entrar.';
      case 'over_request_rate_limit':
      case 'over_email_send_rate_limit':
        return 'Muitas tentativas. Aguarde alguns minutos e tente de novo.';
      case 'weak_password':
        return 'Senha fraca. Use uma senha mais longa e variada.';
      case 'same_password':
        return 'A nova senha precisa ser diferente da atual.';
      case 'user_banned':
        return 'Acesso bloqueado.';
      case 'session_expired':
      case 'session_not_found':
        return 'Sua sessão expirou. Entre novamente.';
    }
    if (error is AuthRetryableFetchException) {
      return 'Não foi possível falar com o servidor. Verifique a conexão.';
    }
    if (error.statusCode == '429') {
      return 'Muitas tentativas. Aguarde alguns minutos e tente de novo.';
    }
    return 'Não foi possível concluir: ${error.message}';
  }
  return 'Não foi possível falar com o servidor. Verifique a conexão.';
}
