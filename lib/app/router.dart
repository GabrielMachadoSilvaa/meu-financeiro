import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/forgot_password_page.dart';
import '../features/auth/login_page.dart';
import '../features/auth/reset_password_page.dart';
import '../features/shell/app_shell.dart';
import '../features/shell/destinations.dart';
import 'auth_controller.dart';

abstract final class Routes {
  static const login = '/entrar';
  static const forgotPassword = '/esqueci-senha';
  static const resetPassword = '/redefinir-senha';
  static const home = '/';
}

/// Decide para onde ir conforme o estado de login (rotas protegidas).
///
/// * Sem sessão: só as telas de login e "esqueci a senha" são acessíveis.
/// * Ao abrir o link de recuperação: só a tela de nova senha.
/// * Com sessão: telas de login redirecionam para o dashboard.
String? authRedirect({
  required bool signedIn,
  required bool recovering,
  required String location,
}) {
  const public = {Routes.login, Routes.forgotPassword};
  if (recovering) return location == Routes.resetPassword ? null : Routes.resetPassword;
  if (!signedIn) return public.contains(location) ? null : Routes.login;
  if (public.contains(location) || location == Routes.resetPassword) return Routes.home;
  return null;
}

final routerProvider = Provider<GoRouter>((ref) {
  final auth = ref.watch(authControllerProvider);
  final router = GoRouter(
    initialLocation: Routes.home,
    refreshListenable: auth,
    redirect: (context, state) => authRedirect(
      signedIn: auth.isSignedIn,
      recovering: auth.isRecoveringPassword,
      location: state.matchedLocation,
    ),
    routes: [
      GoRoute(path: Routes.login, builder: (_, _) => const LoginPage()),
      GoRoute(path: Routes.forgotPassword, builder: (_, _) => const ForgotPasswordPage()),
      GoRoute(path: Routes.resetPassword, builder: (_, _) => const ResetPasswordPage()),
      ShellRoute(
        builder: (context, state, child) => AppShell(location: state.matchedLocation, child: child),
        routes: [
          for (final d in kDestinations)
            GoRoute(
              path: d.path,
              pageBuilder: (context, state) => NoTransitionPage(
                key: state.pageKey,
                child: d.builder(),
              ),
            ),
        ],
      ),
    ],
    errorBuilder: (context, state) => const _NotFoundPage(),
  );
  ref.onDispose(router.dispose);
  return router;
});

class _NotFoundPage extends StatelessWidget {
  const _NotFoundPage();

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Página não encontrada', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              FilledButton(onPressed: () => context.go(Routes.home), child: const Text('Ir para o início')),
            ],
          ),
        ),
      );
}
