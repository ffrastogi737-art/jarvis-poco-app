import 'package:material_ui/material_ui.dart';
import '../data/demo.dart';
import '../theme.dart';
import '../widgets/common.dart';

class TryOnScreen extends StatefulWidget {
  const TryOnScreen({super.key});
  @override
  State<TryOnScreen> createState() => _TryOnScreenState();
}

class _TryOnScreenState extends State<TryOnScreen> {
  bool myPhoto = true;
  double split = .5;
  int chosen = 0;
  @override
  Widget build(BuildContext context) {
    final tops = demoItems.where((i) => i.cat == Cat.top).take(4).toList();
    return Scaffold(
      appBar: AppBar(title: Text('Virtual Try-On', style: serif(22))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Expanded(child: Pill('My Photo', selected: myPhoto, onTap: () => setState(() => myPhoto = true))),
          const SizedBox(width: 8),
          Expanded(child: Pill('AI Model', selected: !myPhoto, onTap: () => setState(() => myPhoto = false))),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
            child: LayoutBuilder(builder: (_, c) => GestureDetector(
              onHorizontalDragUpdate: (d) => setState(() => split = (split + d.delta.dx / c.maxWidth).clamp(.05, .95)),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: SizedBox(height: 300, child: Stack(children: [
                  Container(color: black.withValues(alpha: .85), alignment: Alignment.center, child: const Text('Before', style: TextStyle(color: Colors.white54))),
                  ClipRect(clipper: _Right(split), child: Container(color: tops[chosen].color, alignment: Alignment.center, child: const Text('After', style: TextStyle(color: Colors.white70)))),
                  Positioned(left: c.maxWidth * split - 1, top: 0, bottom: 0, child: Container(width: 2, color: Colors.white)),
                  Positioned(left: c.maxWidth * split - 16, top: 134, child: const CircleAvatar(radius: 16, backgroundColor: Colors.white, child: Icon(Icons.unfold_more, size: 18, color: C.green))),
                ])),
              ),
            )),
          ),
          const SizedBox(width: 10),
          const Column(children: [Icon(Icons.rotate_right), SizedBox(height: 18), Icon(Icons.crop), SizedBox(height: 18), Icon(Icons.checkroom)]),
        ]),
        const SizedBox(height: 16),
        Text('Choose Outfit', style: serif(18)),
        const SizedBox(height: 8),
        Row(children: [
          for (var i = 0; i < tops.length; i++)
            Padding(padding: const EdgeInsets.only(right: 10), child: GestureDetector(onTap: () => setState(() => chosen = i), child: Container(padding: const EdgeInsets.all(3), decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), border: Border.all(color: chosen == i ? C.green : Colors.transparent, width: 2)), child: ItemTile(tops[i], size: 62)))),
        ]),
        const SizedBox(height: 16),
        const GreenButton('Apply Outfit'),
      ]),
    );
  }
}

class _Right extends CustomClipper<Rect> {
  final double f;
  _Right(this.f);
  @override
  Rect getClip(Size s) => Rect.fromLTRB(s.width * f, 0, s.width, s.height);
  @override
  bool shouldReclip(_Right o) => o.f != f;
}
