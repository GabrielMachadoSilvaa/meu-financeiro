import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/auth_controller.dart';
import '../bills/reminders.dart';
import 'destinations.dart';

/// Largura a partir da qual o menu lateral substitui a barra inferior.
const double kSidebarBreakpoint = 900;

/// Estrutura de navegação: menu lateral (computador/tablet) ou barra inferior (celular).
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.location, required this.child});

  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= kSidebarBreakpoint;
    if (wide) {
      return ReminderWatcher(
        child: Scaffold(
          body: Row(
            children: [
              _Sidebar(location: location),
              const VerticalDivider(width: 1),
              Expanded(child: child),
            ],
          ),
        ),
      );
    }
    return ReminderWatcher(
      child: Scaffold(
        body: child,
        bottomNavigationBar: _BottomBar(location: location),
      ),
    );
  }
}

/// Rota que recebe o contador de lembretes.
const String _billsPath = '/contas-a-pagar';

class _CountPill extends StatelessWidget {
  const _CountPill(this.count);

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
      decoration: BoxDecoration(color: theme.colorScheme.error, borderRadius: BorderRadius.circular(999)),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onError, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _Sidebar extends ConsumerWidget {
  const _Sidebar({required this.location});

  final String location;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final auth = ref.watch(authControllerProvider);
    final attention = ref.watch(attentionCountProvider);
    return Container(
      width: 248,
      color: theme.colorScheme.surface,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 24, 20, 20),
              child: _Wordmark(),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final d in kDestinations)
                    _SidebarItem(
                      destination: d,
                      selected: d.path == location,
                      badge: d.path == _billsPath ? attention : 0,
                    ),
                ],
              ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      auth.email ?? '',
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Sair',
                    icon: const Icon(Icons.logout_rounded, size: 20),
                    onPressed: () => auth.signOut(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({required this.destination, required this.selected, this.badge = 0});

  final AppDestination destination;
  final bool selected;

  /// Quantidade de pendências a destacar (0 = nada).
  final int badge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = selected ? theme.colorScheme.onSurface : theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? theme.colorScheme.surfaceContainerHigh : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => context.go(destination.path),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(selected ? destination.selectedIcon : destination.icon, size: 20, color: fg),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    destination.label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: fg,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
                if (badge > 0) _CountPill(badge),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BottomBar extends ConsumerWidget {
  const _BottomBar({required this.location});

  final String location;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final primary = [for (final p in kMobilePrimaryPaths) destinationFor(p)];
    final index = kMobilePrimaryPaths.indexOf(location);
    final attention = ref.watch(attentionCountProvider);
    return NavigationBar(
      selectedIndex: index >= 0 ? index : primary.length,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      onDestinationSelected: (i) {
        if (i < primary.length) {
          context.go(primary[i].path);
        } else {
          _showMore(context, attention);
        }
      },
      destinations: [
        for (final d in primary)
          NavigationDestination(
            icon: Icon(d.icon),
            selectedIcon: Icon(d.selectedIcon),
            label: d.path == '/' ? 'Início' : d.label,
          ),
        NavigationDestination(
          icon: Badge(
            isLabelVisible: attention > 0,
            label: Text(attention > 99 ? '99+' : '$attention'),
            child: const Icon(Icons.menu_rounded),
          ),
          label: 'Mais',
        ),
      ],
    );
  }

  void _showMore(BuildContext context, int attention) {
    final others = kDestinations.where((d) => !kMobilePrimaryPaths.contains(d.path));
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          children: [
            for (final d in others)
              ListTile(
                leading: Icon(d.path == location ? d.selectedIcon : d.icon),
                title: Text(d.label),
                trailing: d.path == _billsPath && attention > 0 ? _CountPill(attention) : null,
                selected: d.path == location,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  context.go(d.path);
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _Wordmark extends StatelessWidget {
  const _Wordmark();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: theme.colorScheme.onSurface,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            'MF',
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.surface,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.5,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text('Meu Financeiro', style: theme.textTheme.titleMedium),
      ],
    );
  }
}
