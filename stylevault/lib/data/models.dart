import 'package:material_ui/material_ui.dart';

/// top/bottom/outer/shoes/accessory are single pieces. dress (dress, jumpsuit, gown) and ethnic (a COMPLETE Indian
/// ethnic outfit: kurta set, sherwani, saree, lehenga, salwar suit…) are "one-pieces": they replace top + bottom.
enum Cat {
  top, bottom, outer, shoes, accessory, dress, ethnic, jewellery;
  bool get onePiece => this == dress || this == ethnic;
}

class Item {
  final String? id; // uuid, created on the phone (so offline adds never clash)
  final String name, colorName, subType, pattern, sleeve;
  /// Storage path of the photo, "{userId}/{itemId}.jpg" (same string locally and in the cloud). '' = no photo.
  final String imageRel;
  /// Absolute path of the photo on THIS phone; '' until the file exists locally (it may still be downloading).
  final String imagePath;
  final Cat cat;
  final Color color;
  final IconData icon;
  final bool fav, hidden;
  final int formality, timesWorn;
  final List<String> styles, occasions, seasons;
  final DateTime? lastWorn;
  const Item(this.name, this.colorName, this.cat, this.color, this.icon,
      {this.fav = false, this.id, this.imageRel = '', this.imagePath = '', this.subType = '', this.pattern = 'solid',
      this.sleeve = '', this.formality = 3, this.timesWorn = 0,
      this.styles = const ['Casual'], this.occasions = const [], this.seasons = const ['all'], this.lastWorn, this.hidden = false});

  Item copyWith({String? id, String? name, String? colorName, String? subType, Cat? cat, Color? color, bool? fav, List<String>? styles,
          String? sleeve, int? timesWorn, DateTime? lastWorn, bool? hidden, List<String>? occasions, String? imageRel, String? imagePath}) =>
      Item(name ?? this.name, colorName ?? this.colorName, cat ?? this.cat, color ?? this.color, catIcon[cat ?? this.cat]!,
          fav: fav ?? this.fav, id: id ?? this.id, imageRel: imageRel ?? this.imageRel, imagePath: imagePath ?? this.imagePath,
          subType: subType ?? this.subType, pattern: pattern, sleeve: sleeve ?? this.sleeve, formality: formality,
          timesWorn: timesWorn ?? this.timesWorn, styles: styles ?? this.styles, occasions: occasions ?? this.occasions,
          seasons: seasons, lastWorn: lastWorn ?? this.lastWorn, hidden: hidden ?? this.hidden);
}

const catIcon = {
  Cat.top: Icons.checkroom, Cat.bottom: Icons.straighten, Cat.outer: Icons.dry_cleaning,
  Cat.shoes: Icons.directions_walk, Cat.accessory: Icons.watch, Cat.dress: Icons.woman, Cat.ethnic: Icons.auto_awesome,
  Cat.jewellery: Icons.diamond_outlined,
};

/// Plain words for the Add Clothing screen and filters.
const catLabel = {
  Cat.top: 'Tops', Cat.bottom: 'Bottoms', Cat.ethnic: 'Ethnic / Saree / Suit', Cat.dress: 'Dresses', Cat.shoes: 'Footwear',
  Cat.jewellery: 'Jewellery', Cat.outer: 'Layers', Cat.accessory: 'Accessories',
};

const occasions = <(String, IconData, Color)>[
  ('Wedding', Icons.diversity_1, Color(0xFFB08A3E)), ('Party', Icons.celebration, Color(0xFF22304F)),
  ('Birthday', Icons.cake, Color(0xFF6E1A28)), ('Date', Icons.favorite, Color(0xFF2B3A4D)),
  ('Office', Icons.business_center, Color(0xFF6B7B8C)), ('College', Icons.school, Color(0xFF1F2F55)),
  ('Festival', Icons.auto_awesome, Color(0xFFD4A017)), ('Travel', Icons.flight, Color(0xFF3F6B4A)),
  ('Casual Outing', Icons.local_cafe, Color(0xFF7C7F83)),
];
