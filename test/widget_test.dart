import 'package:flutter_test/flutter_test.dart';
import 'package:meu_financeiro/app/auth_controller.dart';
import 'package:meu_financeiro/app/env.dart';
import 'package:meu_financeiro/app/router.dart';

void main() {
  group('Rotas protegidas', () {
    test('sem login, qualquer rota interna leva ao login', () {
      for (final loc in ['/', '/despesas', '/configuracoes', '/redefinir-senha']) {
        expect(authRedirect(signedIn: false, recovering: false, location: loc), Routes.login, reason: loc);
      }
    });

    test('sem login, login e recuperação de senha ficam acessíveis', () {
      expect(authRedirect(signedIn: false, recovering: false, location: Routes.login), isNull);
      expect(authRedirect(signedIn: false, recovering: false, location: Routes.forgotPassword), isNull);
    });

    test('com login, telas de acesso voltam ao dashboard', () {
      expect(authRedirect(signedIn: true, recovering: false, location: Routes.login), Routes.home);
      expect(authRedirect(signedIn: true, recovering: false, location: '/despesas'), isNull);
    });

    test('link de recuperação só permite criar a nova senha', () {
      expect(authRedirect(signedIn: true, recovering: true, location: '/'), Routes.resetPassword);
      expect(authRedirect(signedIn: true, recovering: true, location: Routes.resetPassword), isNull);
    });
  });

  group('Validações de acesso', () {
    test('senha nova exige 10+ caracteres com letras e números', () {
      expect(validateNewPassword('curta1'), isNotNull);
      expect(validateNewPassword('somenteletras'), isNotNull);
      expect(validateNewPassword('1234567890'), isNotNull);
      expect(validateNewPassword('senhaboa2026'), isNull);
    });

    test('e-mail', () {
      expect(validateEmail(''), isNotNull);
      expect(validateEmail('sem-arroba'), isNotNull);
      expect(validateEmail('dono@exemplo.com'), isNull);
    });

    test('detecta chave secreta do Supabase', () {
      // JWTs sintéticos (assinatura falsa) com role anon e service_role.
      const anon = 'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiJ9.x';
      const secret = 'eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoic2VydmljZV9yb2xlIn0.x';
      expect(Env.isSecretKey(anon), isFalse);
      expect(Env.isSecretKey(secret), isTrue);
      expect(Env.isSecretKey('sb_secret_abc'), isTrue);
      expect(Env.isSecretKey('sb_publishable_abc'), isFalse);
    });
  });
}
