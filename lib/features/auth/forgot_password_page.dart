import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/auth_controller.dart';
import '../../app/env.dart';
import '../../app/router.dart';
import 'auth_layout.dart';

/// Envia o e-mail de redefinição de senha.
///
/// A resposta é sempre a mesma, exista ou não a conta, para não revelar
/// quais e-mails estão cadastrados.
class ForgotPasswordPage extends ConsumerStatefulWidget {
  const ForgotPasswordPage({super.key});

  @override
  ConsumerState<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends ConsumerState<ForgotPasswordPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  bool _busy = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  String? get _redirectTo {
    if (Env.siteUrl.isNotEmpty) return Env.siteUrl;
    if (kIsWeb) return Uri.base.origin;
    return null; // usa a "Site URL" configurada no Supabase
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authControllerProvider).sendPasswordReset(_email.text, redirectTo: _redirectTo);
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      if (mounted) setState(() => _error = authErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthLayout(
      title: 'Recuperar senha',
      subtitle: 'Enviaremos um link para você criar uma nova senha.',
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _email,
              enabled: !_sent,
              decoration: const InputDecoration(labelText: 'E-mail'),
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              autocorrect: false,
              onFieldSubmitted: (_) => _submit(),
              validator: validateEmail,
            ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              FormMessage(_error!),
            ],
            if (_sent) ...[
              const SizedBox(height: 16),
              const FormMessage(
                'Se este e-mail for o do proprietário, o link chegará em alguns minutos. '
                'Abra-o neste mesmo navegador.',
                isError: false,
              ),
            ],
            const SizedBox(height: 20),
            if (!_sent) BusyButton(label: 'Enviar link', busy: _busy, onPressed: _submit),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _busy ? null : () => context.go(Routes.login),
              child: const Text('Voltar para o login'),
            ),
          ],
        ),
      ),
    );
  }
}
