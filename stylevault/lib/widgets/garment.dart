import 'package:material_ui/material_ui.dart';
import '../data/models.dart';

enum Kind { tee, shirt, sweater, kurta, trousers, jeans, shorts, jacket, sneaker, loafer, heel, jutti, watch, sunglasses, belt, bag, dress, ethnic, necklace, earrings, bangle }

Kind kindOf(Item i) {
  final t = '${i.subType} ${i.name}'.toLowerCase();
  bool has(List<String> k) => k.any(t.contains);
  return switch (i.cat) {
    Cat.top => has(['kurta']) ? Kind.kurta : has(['sweater', 'hoodie', 'jumper']) ? Kind.sweater : has(['t-shirt', 'tee', 'polo']) ? Kind.tee : Kind.shirt,
    Cat.bottom => has(['short']) ? Kind.shorts : has(['jean', 'denim']) ? Kind.jeans : Kind.trousers,
    Cat.outer => Kind.jacket,
    Cat.shoes => shoeKind(t),
    Cat.accessory => has(['watch']) ? Kind.watch : has(['glass']) ? Kind.sunglasses : has(['belt']) ? Kind.belt : Kind.bag,
    Cat.dress => Kind.dress,
    Cat.ethnic => Kind.ethnic,
    Cat.jewellery => jewelleryKind(t),
  };
}

Kind shoeKind(String t) {
  bool has(List<String> k) => k.any(t.contains);
  return has(['heel', 'sandal', 'stiletto', 'wedge', 'pump']) ? Kind.heel
      : has(['jutti', 'mojari', 'mojri', 'kolhapuri', 'flat', 'ballet']) ? Kind.jutti
      : has(['sneaker', 'trainer', 'sport']) ? Kind.sneaker : Kind.loafer;
}

Kind jewelleryKind(String t) =>
    ['earring', 'jhumk', 'stud', 'bali'].any(t.contains) ? Kind.earrings : ['bangle', 'kada', 'chudi', 'bracelet'].any(t.contains) ? Kind.bangle : Kind.necklace;

/// What to draw for a shopping suggestion, e.g. ("footwear", "Golden Block Heels"). [category] is the stylist's slot name.
Kind kindForRec(String category, String text) {
  final t = text.toLowerCase();
  bool has(List<String> k) => k.any(t.contains);
  if (has(['saree', 'sari', 'lehenga', 'sherwani', 'anarkali', 'salwar'])) return Kind.ethnic;
  return switch (category) {
    'footwear' => shoeKind(t),
    'jewellery' => jewelleryKind(t),
    'bottom' => has(['short']) ? Kind.shorts : has(['jean', 'denim']) ? Kind.jeans : Kind.trousers,
    'top' => has(['kurta', 'kurti']) ? Kind.kurta : has(['sweater', 'hoodie']) ? Kind.sweater : has(['t-shirt', 'tee', 'polo']) ? Kind.tee
        : has(['blazer', 'jacket', 'shrug', 'coat']) ? Kind.jacket : has(['dress', 'gown']) ? Kind.dress : Kind.shirt,
    _ => has(['watch']) ? Kind.watch : has(['sunglass', 'glasses']) ? Kind.sunglasses : has(['belt']) ? Kind.belt
        : has(['necklace', 'earring', 'jhumk', 'bangle', 'kada', 'choker']) ? jewelleryKind(t) : Kind.bag,
  };
}

/// A colour word from the stylist ("beige", "maroon") as a paint colour; unknown words give a soft grey.
Color colorForName(String name) {
  final n = name.toLowerCase();
  const words = {
    'black': 0xFF222226, 'white': 0xFFF4F4F6, 'ivory': 0xFFF3EBD8, 'cream': 0xFFF3EBD8, 'beige': 0xFFD9C3A0, 'nude': 0xFFD9B9A0, 'tan': 0xFFC49A6C,
    'khaki': 0xFFB8A878, 'brown': 0xFF7A4B2A, 'chocolate': 0xFF5A3825, 'maroon': 0xFF7A1F2B, 'burgundy': 0xFF6D1A2D, 'wine': 0xFF6D1A2D,
    'red': 0xFFC62F3A, 'pink': 0xFFEE8CB0, 'rose': 0xFFE5A39B, 'blush': 0xFFF1C6C0, 'orange': 0xFFEF8A3C, 'rust': 0xFFB5532C, 'mustard': 0xFFD9A62A,
    'yellow': 0xFFF2CC4A, 'gold': 0xFFCFA43E, 'silver': 0xFFB8BCC6, 'grey': 0xFF9A9CA6, 'gray': 0xFF9A9CA6, 'green': 0xFF3E8E5A, 'olive': 0xFF6B7A3A,
    'emerald': 0xFF1F7A5A, 'teal': 0xFF2A8C8C, 'mint': 0xFFA5DDBF, 'blue': 0xFF3F66C8, 'navy': 0xFF1F2F5C, 'sky': 0xFF8EC3EA, 'purple': 0xFF7A4FB0,
    'lavender': 0xFFC3B3E8, 'lilac': 0xFFC3B3E8, 'violet': 0xFF7A4FB0, 'peach': 0xFFF4B89A, 'coral': 0xFFEF7A6A,
  };
  for (final e in words.entries) { if (n.contains(e.key)) return Color(e.value); }
  return const Color(0xFFA9AEC4);
}

/// Reference picture for a shopping suggestion: a flat drawing of the item in the suggested colour.
class RecArt extends StatelessWidget {
  final String category, text, color;
  const RecArt({super.key, required this.category, required this.text, this.color = ''});
  @override
  Widget build(BuildContext context) => CustomPaint(
      painter: _GarmentPainter(kindForRec(category, text), colorForName(color.isEmpty ? text : color)), size: Size.infinite);
}

/// Flat product-style illustration of a garment in the item's colour (used until the user adds a photo).
class GarmentArt extends StatelessWidget {
  final Item item;
  const GarmentArt(this.item, {super.key});
  @override
  Widget build(BuildContext context) => CustomPaint(painter: _GarmentPainter(kindOf(item), item.color), size: Size.infinite);
}

class _GarmentPainter extends CustomPainter {
  final Kind kind;
  final Color color;
  _GarmentPainter(this.kind, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    canvas.translate((size.width - s) / 2, (size.height - s) / 2);
    canvas.scale(s / 100);
    final light = color.computeLuminance() > .6;
    final fill = Paint()..color = color;
    final edge = Paint()..color = light ? const Color(0xFFB9BAC4) : Color.lerp(color, Colors.black, .35)!..style = PaintingStyle.stroke..strokeWidth = 1.2..strokeJoin = StrokeJoin.round;
    final detail = Paint()..color = (light ? Colors.black : Colors.white).withValues(alpha: .18)..style = PaintingStyle.stroke..strokeWidth = 1;
    void draw(Path p) { canvas.drawPath(p, fill); canvas.drawPath(p, edge); }
    Path poly(List<double> xy) {
      final p = Path()..moveTo(xy[0], xy[1]);
      for (var i = 2; i < xy.length; i += 2) { p.lineTo(xy[i], xy[i + 1]); }
      return p..close();
    }

    switch (kind) {
      case Kind.tee || Kind.shirt || Kind.sweater || Kind.kurta || Kind.jacket:
        final long = kind == Kind.kurta ? 92.0 : 84.0;
        final cuff = kind == Kind.tee ? 40.0 : 70.0; // short vs long sleeves
        draw(poly([38, 14, 62, 14, 82, 22, 92, cuff, 80, cuff + 3, 72, 36, 72, long, 28, long, 28, 36, 20, cuff + 3, 8, cuff, 18, 22]));
        if (kind == Kind.shirt || kind == Kind.jacket) canvas.drawLine(const Offset(50, 22), Offset(50, long), detail);
        if (kind == Kind.jacket) { draw(poly([38, 14, 50, 40, 44, 16])); draw(poly([62, 14, 50, 40, 56, 16])); }
        if (kind == Kind.shirt) { canvas.drawPath(poly([40, 14, 50, 24, 60, 14]), detail); }
        if (kind == Kind.tee || kind == Kind.sweater) canvas.drawArc(const Rect.fromLTWH(40, 8, 20, 14), 0, 3.14, false, detail);
        if (kind == Kind.sweater) canvas.drawLine(Offset(28, long - 6), Offset(72, long - 6), detail);
      case Kind.trousers || Kind.jeans || Kind.shorts:
        final hem = kind == Kind.shorts ? 52.0 : 94.0;
        draw(poly([30, 8, 70, 8, 74, hem, 54, hem, 50, 30, 46, hem, 26, hem]));
        canvas.drawLine(const Offset(30, 15), const Offset(70, 15), detail);
        if (kind == Kind.jeans) { canvas.drawLine(const Offset(36, 18), const Offset(40, 28), detail); canvas.drawLine(const Offset(64, 18), const Offset(60, 28), detail); }
        if (kind == Kind.trousers) { canvas.drawLine(Offset(37, 18), Offset(36, hem), detail); canvas.drawLine(Offset(63, 18), Offset(64, hem), detail); }
      case Kind.sneaker || Kind.loafer:
        final p = Path()..moveTo(10, 66)..lineTo(10, 50)..quadraticBezierTo(28, 46, 40, 34)..lineTo(58, 36)..quadraticBezierTo(70, 52, 88, 56)..quadraticBezierTo(94, 60, 92, 68)..lineTo(10, 68)..close();
        draw(p);
        canvas.drawRect(const Rect.fromLTWH(10, 66, 82, 6), Paint()..color = kind == Kind.sneaker ? const Color(0xFFF2F2F2) : Color.lerp(color, Colors.black, .5)!);
        if (kind == Kind.sneaker) { for (var x = 44.0; x < 60; x += 5) { canvas.drawLine(Offset(x, 40), Offset(x + 4, 46), detail); } }
      case Kind.watch:
        canvas.drawRRect(RRect.fromLTRBR(42, 6, 58, 94, const Radius.circular(6)), Paint()..color = const Color(0xFF5C4033));
        canvas.drawCircle(const Offset(50, 50), 18, fill);
        canvas.drawCircle(const Offset(50, 50), 18, edge);
        canvas.drawCircle(const Offset(50, 50), 13, Paint()..color = const Color(0xFFFAFAFA));
        canvas.drawLine(const Offset(50, 50), const Offset(50, 41), edge);
        canvas.drawLine(const Offset(50, 50), const Offset(57, 50), edge);
      case Kind.sunglasses:
        final lens = Paint()..color = color.computeLuminance() > .4 ? const Color(0xFF222222) : color;
        canvas.drawRRect(RRect.fromLTRBR(12, 40, 46, 64, const Radius.circular(10)), lens);
        canvas.drawRRect(RRect.fromLTRBR(54, 40, 88, 64, const Radius.circular(10)), lens);
        canvas.drawLine(const Offset(46, 46), const Offset(54, 46), edge..strokeWidth = 3);
      case Kind.belt:
        canvas.drawRRect(RRect.fromLTRBR(6, 44, 94, 56, const Radius.circular(3)), fill);
        canvas.drawRect(const Rect.fromLTWH(22, 41, 14, 18), Paint()..color = const Color(0xFFC9A24A)..style = PaintingStyle.stroke..strokeWidth = 2.5);
      case Kind.dress:
        draw(poly([36, 10, 44, 10, 50, 20, 56, 10, 64, 10, 62, 40, 80, 92, 20, 92, 38, 40]));
        canvas.drawLine(const Offset(38, 40), const Offset(62, 40), detail);
      case Kind.ethnic:
        draw(poly([30, 74, 70, 74, 68, 94, 54, 94, 50, 82, 46, 94, 32, 94])); // churidar / trousers peeking out
        draw(poly([38, 8, 62, 8, 80, 16, 92, 44, 80, 48, 72, 34, 72, 76, 28, 76, 28, 34, 20, 48, 8, 44, 20, 16]));
        canvas.drawLine(const Offset(50, 14), const Offset(50, 40), detail);
      case Kind.heel:
        draw(poly([12, 58, 20, 50, 34, 52, 54, 38, 66, 28, 78, 30, 80, 60, 86, 90, 76, 90, 68, 66, 40, 64, 22, 66]));
        canvas.drawLine(const Offset(56, 42), const Offset(68, 36), detail);
      case Kind.jutti:
        final p = Path()..moveTo(8, 56)..quadraticBezierTo(30, 36, 54, 48)..quadraticBezierTo(82, 50, 92, 62)..quadraticBezierTo(94, 72, 86, 72)..lineTo(16, 72)..quadraticBezierTo(6, 70, 8, 56)..close();
        draw(p);
        for (var x = 26.0; x < 76; x += 10) { canvas.drawCircle(Offset(x, 60), 1.8, Paint()..color = const Color(0xFFC9A24A)); }
      case Kind.necklace:
        final gold = Paint()..color = const Color(0xFFC9A24A)..style = PaintingStyle.stroke..strokeWidth = 3..strokeCap = StrokeCap.round;
        canvas.drawArc(const Rect.fromLTWH(18, 6, 64, 66), 0.25, 2.64, false, gold);
        canvas.drawLine(const Offset(50, 72), const Offset(50, 78), gold);
        draw(Path()..addOval(const Rect.fromLTWH(41, 78, 18, 18)));
        canvas.drawCircle(const Offset(50, 87), 3.5, Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: .7));
      case Kind.earrings:
        for (final x in [32.0, 68.0]) {
          canvas.drawCircle(Offset(x, 16), 3.5, Paint()..color = const Color(0xFFC9A24A));
          canvas.drawLine(Offset(x, 19), Offset(x, 34), Paint()..color = const Color(0xFFC9A24A)..strokeWidth = 2);
          draw(Path()..addOval(Rect.fromCenter(center: Offset(x, 52), width: 18, height: 34)));
          canvas.drawCircle(Offset(x, 52), 3, Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: .7));
        }
      case Kind.bangle:
        for (final (r, a) in [(34.0, .55), (27.0, .8), (20.0, 1.0)]) {
          canvas.drawCircle(const Offset(50, 50), r, Paint()..color = color.withValues(alpha: a)..style = PaintingStyle.stroke..strokeWidth = 5);
        }
      case Kind.bag:
        draw(Path()..addRRect(RRect.fromLTRBR(20, 40, 80, 84, const Radius.circular(8))));
        canvas.drawArc(const Rect.fromLTWH(34, 22, 32, 36), 3.14, 3.14, false, edge..strokeWidth = 3);
    }
  }

  @override
  bool shouldRepaint(_GarmentPainter o) => o.kind != kind || o.color != color;
}
