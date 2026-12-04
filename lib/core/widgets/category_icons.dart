import 'package:material_ui/material_ui.dart';

/// Ícones disponíveis para categorias (a chave é o que fica gravado no banco).
const Map<String, IconData> kCategoryIcons = {
  'restaurant': Icons.restaurant_outlined,
  'home': Icons.home_outlined,
  'directions_car': Icons.directions_car_outlined,
  'favorite': Icons.favorite_outline,
  'school': Icons.school_outlined,
  'celebration': Icons.celebration_outlined,
  'shopping_bag': Icons.shopping_bag_outlined,
  'subscriptions': Icons.subscriptions_outlined,
  'receipt_long': Icons.receipt_long_outlined,
  'more_horiz': Icons.more_horiz_rounded,
  'work': Icons.work_outline,
  'handyman': Icons.handyman_outlined,
  'person': Icons.person_outline,
  'percent': Icons.percent_rounded,
  'trending_up': Icons.trending_up_rounded,
  'add_circle': Icons.add_circle_outline,
  'pets': Icons.pets_outlined,
  'fitness': Icons.fitness_center_outlined,
  'flight': Icons.flight_outlined,
  'phone': Icons.smartphone_outlined,
  'bolt': Icons.bolt_outlined,
  'water': Icons.water_drop_outlined,
  'child': Icons.child_care_outlined,
  'gift': Icons.card_giftcard_outlined,
  'local_gas': Icons.local_gas_station_outlined,
  'medical': Icons.medical_services_outlined,
  'savings': Icons.savings_outlined,
  'attach_money': Icons.attach_money_rounded,
};

IconData categoryIcon(String? key) => kCategoryIcons[key] ?? Icons.label_outline;
