import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/auth_controller.dart';
import '../../core/notifications/browser_notifier.dart';
import '../../core/widgets/form_fields.dart';
import '../../data/db_errors.dart';
import '../../data/finance_store.dart';
import '../../domain/models/entities.dart';
import '../categories/categories_page.dart';
import 'backup_section.dart';

/// Resultado da verificação de acesso ao banco (lido com a RLS aplicada).
class AccessCheck {
  const AccessCheck({required this.hasSettings, required this.expenseCategories, required this.incomeCategories});
  final bool hasSettings;
  final int expenseCategories;
  final int incomeCategories;
}

/// Lê preferências e categorias do proprietário. Se a RLS ou o vínculo de
/// proprietário estiverem errados, o resultado vem vazio ou com erro.
final accessCheckProvider = FutureProvider<AccessCheck>((ref) async {
  final client = Supabase.instance.client;
  final settings = await client.from('settings').select('user_id').maybeSingle();
  final categories = await client.from('categories').select('kind');
  return AccessCheck(
    hasSettings: settings != null,
    expenseCategories: categories.where((c) => c['kind'] == 'expense').length,
    incomeCategories: categories.where((c) => c['kind'] == 'income').length,
  );
});

/// Configurações: conta e senha, cadastros, lembretes e alertas, backup e
/// restauração, e a verificação de acesso ao banco.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Configurações')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text('Conta', style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: const Text('E-mail do proprietário'),
                  subtitle: Text(auth.email ?? '—'),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.lock_outline),
                  title: const Text('Alterar senha'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (_) => const _ChangePasswordDialog(),
                  ),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.logout_rounded),
                  title: const Text('Sair'),
                  onTap: () => auth.signOut(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text('Cadastros', style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.label_outline),
              title: const Text('Categorias'),
              subtitle: const Text('Criar, renomear, arquivar e excluir'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const CategoriesPage()),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text('Lembretes e alertas', style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 8),
          const Card(child: _RemindersCard()),
          const SizedBox(height: 24),
          Text('Backup e restauração', style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 8),
          const Card(child: BackupCard()),
          const SizedBox(height: 24),
          Text('Banco de dados', style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 8),
          const Card(child: _AccessCheckTile()),
        ],
      ),
    );
  }
}

class _RemindersCard extends ConsumerStatefulWidget {
  const _RemindersCard();

  @override
  ConsumerState<_RemindersCard> createState() => _RemindersCardState();
}

class _RemindersCardState extends ConsumerState<_RemindersCard> {
  bool _saving = false;

  Future<void> _save(AppSettings current, {int? days, int? alertPercent}) async {
    setState(() => _saving = true);
    try {
      await ref.read(financeStoreProvider.notifier).saveSettings(AppSettings(
            displayName: current.displayName,
            budgetAlertPercent: alertPercent ?? current.budgetAlertPercent,
            billReminderDays: days ?? current.billReminderDays,
            theme: current.theme,
          ));
    } catch (e) {
      if (mounted) showMessage(context, dbErrorMessage(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _toggleBrowser(bool on) async {
    if (!on) {
      BrowserNotifier.enabled = false;
      setState(() {});
      return;
    }
    final result = await BrowserNotifier.requestPermission();
    if (!mounted) return;
    if (result == 'granted') {
      BrowserNotifier.enabled = true;
      BrowserNotifier.lastNotifiedDay = null; // avisa já na próxima carga
      showMessage(context, 'Notificações ativadas neste navegador.');
    } else {
      showMessage(context, 'O navegador não autorizou notificações. Libere nas permissões do site.');
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(financeStoreProvider).value?.settings ?? const AppSettings();
    const options = [0, 1, 2, 3, 5, 7, 10, 15];
    const percentOptions = [50, 60, 70, 75, 80, 85, 90, 95, 100];
    final current = options.contains(settings.billReminderDays) ? settings.billReminderDays : 3;
    final currentPct = percentOptions.contains(settings.budgetAlertPercent) ? settings.budgetAlertPercent : 80;
    final browserOn = BrowserNotifier.enabled && BrowserNotifier.permission == 'granted';
    const spinner = SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2));
    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.notifications_none_rounded),
          title: const Text('Avisar contas com antecedência de'),
          subtitle: const Text('Define o que conta como "próximo do vencimento".'),
          trailing: _saving
              ? spinner
              : DropdownButton<int>(
                  value: current,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final d in options)
                      DropdownMenuItem(value: d, child: Text(d == 0 ? 'No dia' : '$d ${d == 1 ? 'dia' : 'dias'}')),
                  ],
                  onChanged: (v) => v == null || v == settings.billReminderDays ? null : _save(settings, days: v),
                ),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.flag_outlined),
          title: const Text('Alertar orçamento a partir de'),
          subtitle: const Text('Percentual do limite gasto que acende o alerta no Planejamento e no Dashboard.'),
          trailing: _saving
              ? spinner
              : DropdownButton<int>(
                  value: currentPct,
                  underline: const SizedBox.shrink(),
                  items: [for (final p in percentOptions) DropdownMenuItem(value: p, child: Text('$p%'))],
                  onChanged: (v) =>
                      v == null || v == settings.budgetAlertPercent ? null : _save(settings, alertPercent: v),
                ),
        ),
        const Divider(),
        if (BrowserNotifier.supported)
          SwitchListTile(
            secondary: const Icon(Icons.campaign_outlined),
            title: const Text('Notificação no navegador'),
            subtitle: const Text(
              'Uma vez por dia, ao abrir o app, avisa sobre contas atrasadas ou vencendo. '
              'Vale só para este navegador.',
            ),
            value: browserOn,
            onChanged: _toggleBrowser,
          )
        else
          const ListTile(
            leading: Icon(Icons.campaign_outlined),
            title: Text('Notificações'),
            subtitle: Text(
              'Este navegador não mostra notificações deste app (no iPhone, o Safari só permite '
              'com servidor de push). Os avisos de contas aparecem no Dashboard e em Contas a pagar.',
            ),
          ),
      ],
    );
  }
}

class _AccessCheckTile extends ConsumerWidget {
  const _AccessCheckTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final check = ref.watch(accessCheckProvider);
    final refresh = IconButton(
      tooltip: 'Verificar novamente',
      icon: const Icon(Icons.refresh_rounded),
      onPressed: () => ref.invalidate(accessCheckProvider),
    );
    return check.when(
      loading: () => const ListTile(
        leading: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
        title: Text('Verificando acesso…'),
      ),
      error: (e, _) => ListTile(
        leading: Icon(Icons.error_outline, color: Theme.of(context).colorScheme.error),
        title: const Text('Sem acesso aos dados'),
        subtitle: Text(e is PostgrestException ? e.message : 'Não foi possível falar com o servidor.'),
        trailing: refresh,
      ),
      data: (c) {
        final ok = c.hasSettings && (c.expenseCategories + c.incomeCategories) > 0;
        return ListTile(
          leading: Icon(ok ? Icons.verified_user_outlined : Icons.warning_amber_rounded),
          title: Text(ok ? 'Conectado como proprietário' : 'Conectado, mas sem dados do proprietário'),
          subtitle: Text(
            'Preferências: ${c.hasSettings ? 'ok' : 'não encontradas'} · '
            'Categorias: ${c.expenseCategories} de despesa, ${c.incomeCategories} de receita',
          ),
          trailing: refresh,
        );
      },
    );
  }
}

class _ChangePasswordDialog extends ConsumerStatefulWidget {
  const _ChangePasswordDialog();

  @override
  ConsumerState<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends ConsumerState<_ChangePasswordDialog> {
  final _form = GlobalKey<FormState>();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(authControllerProvider).updatePassword(_password.text);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Senha alterada.')));
    } catch (e) {
      if (mounted) setState(() => _error = authErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Alterar senha'),
      content: SizedBox(
        width: 360,
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _password,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Nova senha'),
                autofillHints: const [AutofillHints.newPassword],
                validator: validateNewPassword,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _confirm,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Repita a nova senha'),
                validator: (v) => v != _password.text ? 'As senhas não conferem.' : null,
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(onPressed: _busy ? null : _save, child: const Text('Salvar')),
      ],
    );
  }
}
