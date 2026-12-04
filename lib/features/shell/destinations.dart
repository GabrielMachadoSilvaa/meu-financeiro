import 'package:material_ui/material_ui.dart';

import '../../domain/models/enums.dart';
import '../accounts/accounts_page.dart';
import '../bills/bills_page.dart';
import '../cards/cards_page.dart';
import '../dashboard/dashboard_page.dart';
import '../entries/entries_page.dart';
import '../investments/investments_page.dart';
import '../patrimony/patrimony_page.dart';
import '../planning/planning_page.dart';
import '../reports/reports_page.dart';
import '../settings/settings_page.dart';

/// Uma área do app (item de menu + rota + tela).
class AppDestination {
  const AppDestination({
    required this.path,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.builder,
  });

  final String path;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget Function() builder;
}

/// As 11 áreas do sistema, na ordem do menu.
final List<AppDestination> kDestinations = [
  AppDestination(
    path: '/',
    label: 'Dashboard',
    icon: Icons.space_dashboard_outlined,
    selectedIcon: Icons.space_dashboard,
    builder: () => const DashboardPage(),
  ),
  AppDestination(
    path: '/receitas',
    label: 'Receitas',
    icon: Icons.south_west_rounded,
    selectedIcon: Icons.south_west_rounded,
    builder: () => const EntriesPage(kind: CategoryKind.income),
  ),
  AppDestination(
    path: '/despesas',
    label: 'Despesas',
    icon: Icons.north_east_rounded,
    selectedIcon: Icons.north_east_rounded,
    builder: () => const EntriesPage(kind: CategoryKind.expense),
  ),
  AppDestination(
    path: '/contas',
    label: 'Contas bancárias',
    icon: Icons.account_balance_outlined,
    selectedIcon: Icons.account_balance,
    builder: () => const AccountsPage(),
  ),
  AppDestination(
    path: '/cartoes',
    label: 'Cartões',
    icon: Icons.credit_card_outlined,
    selectedIcon: Icons.credit_card,
    builder: () => const CardsPage(),
  ),
  AppDestination(
    path: '/contas-a-pagar',
    label: 'Contas a pagar',
    icon: Icons.event_note_outlined,
    selectedIcon: Icons.event_note,
    builder: () => const BillsPage(),
  ),
  AppDestination(
    path: '/investimentos',
    label: 'Investimentos',
    icon: Icons.show_chart_rounded,
    selectedIcon: Icons.show_chart_rounded,
    builder: () => const InvestmentsPage(),
  ),
  AppDestination(
    path: '/patrimonio',
    label: 'Patrimônio',
    icon: Icons.account_balance_wallet_outlined,
    selectedIcon: Icons.account_balance_wallet,
    builder: () => const PatrimonyPage(),
  ),
  AppDestination(
    path: '/planejamento',
    label: 'Planejamento',
    icon: Icons.flag_outlined,
    selectedIcon: Icons.flag,
    builder: () => const PlanningPage(),
  ),
  AppDestination(
    path: '/relatorios',
    label: 'Relatórios',
    icon: Icons.bar_chart_rounded,
    selectedIcon: Icons.bar_chart_rounded,
    builder: () => const ReportsPage(),
  ),
  AppDestination(
    path: '/configuracoes',
    label: 'Configurações',
    icon: Icons.settings_outlined,
    selectedIcon: Icons.settings,
    builder: () => const SettingsPage(),
  ),
];

/// Itens fixos da barra inferior no celular (os demais ficam em "Mais").
const List<String> kMobilePrimaryPaths = ['/', '/despesas', '/receitas', '/cartoes'];

AppDestination destinationFor(String location) => kDestinations.firstWhere(
      (d) => d.path == location,
      orElse: () => kDestinations.first,
    );
