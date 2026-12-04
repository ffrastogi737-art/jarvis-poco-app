import 'package:material_ui/material_ui.dart';
import '../data/models.dart';

enum Kind { tee, shirt, sweater, kurta, trousers, jeans, shorts, jacket, sneaker, loafer, watch, sunglasses, belt, bag, dress, ethnic }

Kind kindOf(Item i) {
  final t = '${i.subType} ${i.name}'.toLowerCase();
  bool has(List<String> k) => k.any(t.contains);
  return switch (i.cat) {
    Cat.top => has(['kurta']) ? Kind.kurta : has(['sweater', 'hoodie', 'jumper']) ? Kind.sweater : has(['t-shirt', 'tee', 'polo']) ? Kind.tee : Kind.shirt,
    Cat.bottom => has(['short']) ? Kind.shorts : has(['jean', 'denim']) ? Kind.jeans : Kind.trousers,
    Cat.outer => Kind.jacket,
    Cat.shoes => has(['sneaker', 'trainer', 'sport']) ? Kind.sneaker : Kind.loafer,
    Cat.accessory => has(['watch']) ? Kind.watch : has(['glass']) ? Kind.sunglasses : has(['belt']) ? Kind.belt : Kind.bag,
    Cat.dress => Kind.dress,
    Cat.ethnic => Kind.ethnic,
    Cat.jewellery => Kind.watch, // shortcut: no jewellery drawing; real photos are the normal case
  };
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
      case Kind.bag:
        draw(Path()..addRRect(RRect.fromLTRBR(20, 40, 80, 84, const Radius.circular(8))));
        canvas.drawArc(const Rect.fromLTWH(34, 22, 32, 36), 3.14, 3.14, false, edge..strokeWidth = 3);
    }
  }

  @override
  bool shouldRepaint(_GarmentPainter o) => o.kind != kind || o.color != color;
}
