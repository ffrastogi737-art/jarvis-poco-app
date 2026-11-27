import 'package:material_ui/material_ui.dart';
import '../data/demo.dart';
import '../theme.dart';
import '../widgets/common.dart';

class AddClothingScreen extends StatefulWidget {
  const AddClothingScreen({super.key});
  @override
  State<AddClothingScreen> createState() => _AddClothingScreenState();
}

class _AddClothingScreenState extends State<AddClothingScreen> with SingleTickerProviderStateMixin {
  late final ctl = AnimationController(vsync: this, duration: const Duration(seconds: 5))..forward();
  @override
  void dispose() { ctl.dispose(); super.dispose(); }
  static const steps = ['Auto Detect', 'Category', 'Colour', 'Type', 'Style'];
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Add New Clothing', style: serif(22))),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          AnimatedBuilder(
            animation: ctl,
            builder: (_, _) {
              final done = (ctl.value * (steps.length + 1)).floor().clamp(0, steps.length);
              return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Container(
                    height: 280, decoration: BoxDecoration(color: const Color(0xFF1B1710), borderRadius: BorderRadius.circular(24)),
                    child: Stack(alignment: Alignment.center, children: [
                      const ItemTile(Item('Shirt', 'Beige', Cat.top, Color(0xFFD9C7A0), Icons.checkroom), size: 130),
                      Positioned.fill(child: CustomPaint(painter: _Brackets(ctl.value))),
                    ]),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(width: 105, child: Column(children: [
                  for (var i = 0; i < steps.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Row(children: [
                        Expanded(child: Text(steps[i], textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: i < done ? null : C.grey))),
                        const SizedBox(width: 6),
                        Icon(i < done ? Icons.check_circle : Icons.circle_outlined, size: 20, color: i < done ? C.green : C.grey),
                      ]),
                    ),
                ])),
              ]);
            },
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14), decoration: cardDeco(context),
            child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('AI Recognized ✓', style: TextStyle(color: C.gold, fontWeight: FontWeight.w600)),
              SizedBox(height: 6),
              Text('Shirt • Light Beige • Casual • Full Sleeve', style: TextStyle(fontWeight: FontWeight.w500)),
              Text('Tap any field to edit (editable in Phase 2)', style: TextStyle(color: C.grey, fontSize: 12)),
            ]),
          ),
          const SizedBox(height: 20),
          Row(children: [
            Expanded(child: Pill('Retake', icon: Icons.refresh, onTap: () {})),
            const SizedBox(width: 12),
            Expanded(flex: 2, child: GreenButton('Add to Wardrobe ✓', sparkle: false, onTap: () => Navigator.pop(context))),
          ]),
        ]),
      );
}

class _Brackets extends CustomPainter {
  final double t;
  _Brackets(this.t);
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()..color = C.gold.withValues(alpha: .6 + .4 * (t * 8 % 1))..style = PaintingStyle.stroke..strokeWidth = 4..strokeCap = StrokeCap.round;
    const m = 22.0, l = 34.0;
    for (final (x, y, dx, dy) in [(m, m, 1.0, 1.0), (s.width - m, m, -1.0, 1.0), (m, s.height - m, 1.0, -1.0), (s.width - m, s.height - m, -1.0, -1.0)]) {
      c.drawLine(Offset(x, y), Offset(x + dx * l, y), p);
      c.drawLine(Offset(x, y), Offset(x, y + dy * l), p);
    }
    final sy = m + (s.height - 2 * m) * ((t * 3) % 1);
    c.drawLine(Offset(m, sy), Offset(s.width - m, sy), p..strokeWidth = 1.5);
  }
  @override
  bool shouldRepaint(_Brackets o) => o.t != t;
}
