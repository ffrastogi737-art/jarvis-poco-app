import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui' show Color;
import 'package:google_mlkit_image_labeling/google_mlkit_image_labeling.dart';
import '../data/models.dart';

const _names = <String, int>{
  'Navy': 0xFF1F2F55, 'Olive': 0xFF5B6B2E, 'Burgundy': 0xFF6E1A28, 'Rust': 0xFFB7410E,
  'Cream': 0xFFF0E6CC, 'Beige': 0xFFD9C7A0, 'White': 0xFFF4F1EA, 'Black': 0xFF1B1B1B,
  'Grey': 0xFF808080, 'Charcoal': 0xFF3C3C3C, 'Denim': 0xFF4B79B5, 'Sky Blue': 0xFF87CEEB,
  'Brown': 0xFF6B4423, 'Tan': 0xFFB08D57, 'Mustard': 0xFFE0A820, 'Red': 0xFFC0272D,
  'Green': 0xFF2E7D32, 'Pink': 0xFFE8A0B4, 'Purple': 0xFF6A3D8F, 'Orange': 0xFFE67E22, 'Yellow': 0xFFF2D544,
};

/// Nearest friendly colour name by RGB distance.
String colorName(Color c) {
  String best = 'Grey';
  num bd = double.infinity;
  _names.forEach((n, v) {
    final k = Color(v);
    final d = (k.r - c.r) * (k.r - c.r) + (k.g - c.g) * (k.g - c.g) + (k.b - c.b) * (k.b - c.b);
    if (d < bd) { bd = d; best = n; }
  });
  return best;
}

/// Most common colour in the centre 60% of an RGBA image (4-bit buckets).
/// shortcut: no background removal, plain/light backdrops can win; upgrade to k-means + segmentation.
Color dominantFromRgba(Uint8List rgba, int w, int h) {
  final count = <int, int>{}, sum = <int, List<int>>{};
  for (var y = (h * .2).floor(); y < (h * .8).ceil(); y++) {
    for (var x = (w * .2).floor(); x < (w * .8).ceil(); x++) {
      final i = (y * w + x) * 4;
      if (rgba[i + 3] < 128) continue;
      final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
      final k = (r >> 4) << 8 | (g >> 4) << 4 | (b >> 4);
      count[k] = (count[k] ?? 0) + 1;
      final s = sum.putIfAbsent(k, () => [0, 0, 0]);
      s[0] += r; s[1] += g; s[2] += b;
    }
  }
  if (count.isEmpty) return const Color(0xFF808080);
  final k = count.entries.reduce((a, b) => a.value >= b.value ? a : b).key, n = count[k]!, s = sum[k]!;
  return Color.fromARGB(255, s[0] ~/ n, s[1] ~/ n, s[2] ~/ n);
}

Future<Color> dominantColor(String path) async {
  final buf = await ui.ImmutableBuffer.fromUint8List(await File(path).readAsBytes());
  final codec = await ui.instantiateImageCodecFromBuffer(buf, targetWidth: 64);
  final img = (await codec.getNextFrame()).image;
  final data = (await img.toByteData())!;
  return dominantFromRgba(data.buffer.asUint8List(), img.width, img.height);
}

const _kw = <(String, Cat, String)>[
  ('dress shirt', Cat.top, 'shirt'), ('dress shoe', Cat.shoes, 'formal shoes'),
  ('sherwani', Cat.ethnic, 'sherwani'), ('saree', Cat.ethnic, 'saree'), ('sari', Cat.ethnic, 'saree'), ('lehenga', Cat.ethnic, 'lehenga'),
  ('anarkali', Cat.ethnic, 'anarkali'), ('salwar', Cat.ethnic, 'salwar suit'), ('jumpsuit', Cat.dress, 'jumpsuit'), ('gown', Cat.dress, 'gown'),
  ('dress', Cat.dress, 'dress'), ('skirt', Cat.bottom, 'skirt'), ('heel', Cat.shoes, 'heels'), ('sandal', Cat.shoes, 'sandals'),
  ('polo', Cat.top, 'polo'), ('t-shirt', Cat.top, 't-shirt'), ('shirt', Cat.top, 'shirt'), ('sweater', Cat.top, 'sweater'),
  ('hoodie', Cat.top, 'hoodie'), ('jersey', Cat.top, 't-shirt'), ('sleeve', Cat.top, 'shirt'), ('kurta', Cat.top, 'kurta'),
  ('jeans', Cat.bottom, 'jeans'), ('trousers', Cat.bottom, 'trousers'), ('pants', Cat.bottom, 'trousers'), ('shorts', Cat.bottom, 'shorts'),
  ('blazer', Cat.outer, 'blazer'), ('jacket', Cat.outer, 'jacket'), ('coat', Cat.outer, 'jacket'),
  ('sneaker', Cat.shoes, 'sneakers'), ('loafer', Cat.shoes, 'loafers'), ('boot', Cat.shoes, 'boots'), ('shoe', Cat.shoes, 'shoes'), ('footwear', Cat.shoes, 'shoes'),
  ('necklace', Cat.jewellery, 'necklace'), ('earring', Cat.jewellery, 'earrings'), ('jhumka', Cat.jewellery, 'jhumka'),
  ('bangle', Cat.jewellery, 'bangles'), ('bracelet', Cat.jewellery, 'bracelet'), ('jewel', Cat.jewellery, 'jewellery'),
  ('watch', Cat.accessory, 'watch'), ('sunglasses', Cat.accessory, 'sunglasses'), ('glasses', Cat.accessory, 'sunglasses'), ('belt', Cat.accessory, 'belt'),
];

/// Maps ML Kit label texts (best first) to a category + type, or null if nothing matches.
(Cat, String)? guessFromLabels(List<String> labels) {
  for (final l in labels) {
    final t = l.toLowerCase();
    for (final k in _kw) {
      if (t.contains(k.$1)) return (k.$2, k.$3);
    }
  }
  return null;
}

/// On-device ML Kit labels; returns [] on any failure so the user can just edit the fields.
Future<List<String>> mlLabels(String path) async {
  final l = ImageLabeler(options: ImageLabelerOptions(confidenceThreshold: .4));
  try {
    final r = await l.processImage(InputImage.fromFilePath(path));
    return (r..sort((a, b) => b.confidence.compareTo(a.confidence))).map((e) => e.label).toList();
  } catch (_) {
    return [];
  } finally {
    l.close();
  }
}
