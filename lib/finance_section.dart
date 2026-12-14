import 'package:flutter/material.dart';

class FinanceSection {
  const FinanceSection({
    required this.id,
    required this.name,
    required this.iconKey,
  });

  final String id;
  final String name;
  final String iconKey;

  FinanceSection copyWith({String? id, String? name, String? iconKey}) {
    return FinanceSection(
      id: id ?? this.id,
      name: name ?? this.name,
      iconKey: iconKey ?? this.iconKey,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'icon': iconKey,
      };

  factory FinanceSection.fromJson(Map<String, dynamic> json) {
    final name = (json['name'] ?? json['title'] ?? '').toString().trim();
    final id = (json['id'] ?? 'legacy_${name.codeUnits.join('_')}').toString();
    final icon = (json['icon'] ?? json['iconKey'] ?? 'category').toString();
    return FinanceSection(
      id: id.isEmpty ? 'legacy_${name.codeUnits.join('_')}' : id,
      name: name.isEmpty ? 'بخش بدون نام' : name,
      iconKey: icon,
    );
  }

  static List<FinanceSection> defaults() => const [
        FinanceSection(id: 'personal', name: 'شخصی', iconKey: 'person'),
        FinanceSection(id: 'work', name: 'کاری', iconKey: 'work'),
      ];
}

const Map<String, IconData> financeSectionIconCatalog = {
  'person': Icons.person_outline_rounded,
  'work': Icons.work_outline_rounded,
  'home': Icons.home_outlined,
  'car': Icons.directions_car_outlined,
  'school': Icons.school_outlined,
  'health': Icons.favorite_border_rounded,
  'shopping': Icons.shopping_bag_outlined,
  'savings': Icons.savings_outlined,
  'business': Icons.business_center_outlined,
  'folder': Icons.folder_open_outlined,
  'family': Icons.family_restroom_rounded,
  'travel': Icons.flight_takeoff_rounded,
  'entertainment': Icons.movie_outlined,
  'utilities': Icons.receipt_long_outlined,
  'gift': Icons.card_giftcard_outlined,
  'category': Icons.category_outlined,
};

IconData financeSectionIcon(String key) =>
    financeSectionIconCatalog[key] ?? Icons.category_outlined;
