import 'package:material_ui/material_ui.dart';

enum Cat { top, bottom, outer, shoes, accessory }

class Item {
  final int? id;
  final String name, colorName, subType, pattern, sleeve, imagePath;
  final Cat cat;
  final Color color;
  final IconData icon;
  final bool fav, isDemo;
  final int formality, timesWorn;
  final List<String> styles, occasions, seasons;
  final DateTime? lastWorn;
  const Item(this.name, this.colorName, this.cat, this.color, this.icon,
      {this.fav = false, this.id, this.imagePath = '', this.subType = '', this.pattern = 'solid',
      this.sleeve = '', this.isDemo = false, this.formality = 3, this.timesWorn = 0,
      this.styles = const ['Casual'], this.occasions = const [], this.seasons = const ['all'], this.lastWorn});

  Item copyWith({String? name, String? colorName, String? subType, Cat? cat, Color? color, bool? fav, List<String>? styles, String? sleeve, int? timesWorn, DateTime? lastWorn}) =>
      Item(name ?? this.name, colorName ?? this.colorName, cat ?? this.cat, color ?? this.color, catIcon[cat ?? this.cat]!,
          fav: fav ?? this.fav, id: id, imagePath: imagePath, subType: subType ?? this.subType, pattern: pattern,
          sleeve: sleeve ?? this.sleeve, isDemo: isDemo, formality: formality, timesWorn: timesWorn ?? this.timesWorn,
          styles: styles ?? this.styles, occasions: occasions, seasons: seasons, lastWorn: lastWorn ?? this.lastWorn);
}

const catIcon = {
  Cat.top: Icons.checkroom, Cat.bottom: Icons.straighten, Cat.outer: Icons.dry_cleaning,
  Cat.shoes: Icons.directions_walk, Cat.accessory: Icons.watch,
};

const olive = Color(0xFF5B6B2E), cream = Color(0xFFE8DBBE), navy = Color(0xFF1F2F55);
const burgundy = Color(0xFF6E1A28), black = Color(0xFF1B1B1B), white = Color(0xFFF4F1EA);

const demoItems = <Item>[
  Item('Olive Shirt', 'Olive', Cat.top, olive, Icons.checkroom, fav: true),
  Item('White Shirt', 'White', Cat.top, white, Icons.checkroom),
  Item('Navy Polo', 'Navy', Cat.top, navy, Icons.checkroom),
  Item('Burgundy Shirt', 'Burgundy', Cat.top, burgundy, Icons.checkroom, fav: true),
  Item('Mustard Polo', 'Mustard', Cat.top, Color(0xFFE0A820), Icons.checkroom),
  Item('Cream Sweater', 'Cream', Cat.top, cream, Icons.checkroom),
  Item('Blue Jeans', 'Denim', Cat.bottom, Color(0xFF4B79B5), Icons.straighten),
  Item('Cream Trousers', 'Cream', Cat.bottom, cream, Icons.straighten, fav: true),
  Item('Black Trousers', 'Black', Cat.bottom, black, Icons.straighten),
  Item('Navy Blazer', 'Navy', Cat.outer, navy, Icons.dry_cleaning),
  Item('White Sneakers', 'White', Cat.shoes, white, Icons.directions_walk),
  Item('Brown Loafers', 'Brown', Cat.shoes, Color(0xFF6B4423), Icons.directions_walk),
  Item('Gold Watch', 'Gold', Cat.accessory, Color(0xFFC9A24A), Icons.watch),
  Item('Sunglasses', 'Black', Cat.accessory, black, Icons.wb_sunny_outlined),
];

Item byName(String n) => demoItems.firstWhere((i) => i.name == n);

class Look {
  final String title;
  final List<Item> items;
  const Look(this.title, this.items);
}

final todayLook = Look('Smart Casual', [
  byName('Olive Shirt'), byName('Cream Trousers'), byName('White Sneakers'),
  byName('Gold Watch'), byName('Sunglasses'),
]);
final partyLook = Look('Party', [
  byName('Burgundy Shirt'), byName('Black Trousers'), byName('Brown Loafers'), byName('Gold Watch'),
]);

class DayRow {
  final String day, date, temp, activity;
  final IconData weather;
  final Item top, bottom;
  const DayRow(this.day, this.date, this.weather, this.temp, this.activity, this.top, this.bottom);
}

final weekPlan = <DayRow>[
  DayRow('Mon', '24 Nov', Icons.wb_sunny, '22°C', 'Office', byName('Olive Shirt'), byName('Cream Trousers')),
  DayRow('Tue', '25 Nov', Icons.cloud, '24°C', 'College', byName('Burgundy Shirt'), byName('Black Trousers')),
  DayRow('Wed', '26 Nov', Icons.wb_sunny, '23°C', 'Gym / Active', byName('Navy Polo'), byName('Cream Trousers')),
  DayRow('Thu', '27 Nov', Icons.cloud, '22°C', 'Meeting', byName('Navy Polo'), byName('Cream Trousers')),
  DayRow('Fri', '28 Nov', Icons.wb_sunny, '25°C', 'Casual', byName('Burgundy Shirt'), byName('Cream Trousers')),
  DayRow('Sat', '29 Nov', Icons.wb_sunny, '21°C', 'Party', byName('Burgundy Shirt'), byName('Black Trousers')),
  DayRow('Sun', '30 Nov', Icons.cloud, '24°C', 'Relaxed', byName('Cream Sweater'), byName('Blue Jeans')),
];

const occasions = <(String, IconData, Color)>[
  ('Wedding', Icons.diversity_1, Color(0xFFB08A3E)), ('Party', Icons.celebration, Color(0xFF22304F)),
  ('Birthday', Icons.cake, Color(0xFF6E1A28)), ('Date', Icons.favorite, Color(0xFF2B3A4D)),
  ('Office', Icons.business_center, Color(0xFF6B7B8C)), ('College', Icons.school, Color(0xFF1F2F55)),
  ('Festival', Icons.auto_awesome, Color(0xFFD4A017)), ('Travel', Icons.flight, Color(0xFF3F6B4A)),
  ('Casual Outing', Icons.local_cafe, Color(0xFF7C7F83)),
];
