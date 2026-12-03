import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../data/db.dart';
import '../engine/outfit_engine.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/flatlay.dart';

/// No image-model key yet, so "Apply Outfit" shows a flat-lay collage, optionally compared with your photo.
class TryOnScreen extends ConsumerStatefulWidget {
  const TryOnScreen({super.key});
  @override
  ConsumerState<TryOnScreen> createState() => _TryOnScreenState();
}

class _TryOnScreenState extends ConsumerState<TryOnScreen> {
  List<Outfit> choices = [];
  int chosen = 0;
  String? photo;
  bool applied = false;
  double split = .5;

  @override
  void initState() {
    super.initState();
    final w = ref.read(wardrobeProvider).value ?? [];
    if (missingFor(w) == null) {
      final e = OutfitEngine();
      choices = e.rank(w, makeRequest(ref, 'Casual Outing')).take(6).toList();
    }
  }

  Future<void> pickPhoto() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1200);
    if (x != null) setState(() => photo = x.path);
  }

  @override
  Widget build(BuildContext context) {
    Widget stage;
    if (choices.isEmpty) {
      stage = const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Add at least a top, bottom and shoes first.', style: TextStyle(color: C.grey))));
    } else if (!applied) {
      stage = photo != null ? Image.file(File(photo!), fit: BoxFit.cover) : const Center(child: Text('Add your photo (optional), pick an outfit, then Apply', style: TextStyle(color: C.grey), textAlign: TextAlign.center));
    } else if (photo == null) {
      stage = Center(child: FittedBox(child: FlatLay(choices[chosen])));
    } else {
      stage = LayoutBuilder(builder: (_, c) => GestureDetector(
        onHorizontalDragUpdate: (d) => setState(() => split = (split + d.delta.dx / c.maxWidth).clamp(.05, .95)),
        child: Stack(fit: StackFit.expand, children: [
          Image.file(File(photo!), fit: BoxFit.cover),
          ClipRect(clipper: _Right(split), child: Container(color: C.bg, child: Center(child: FittedBox(child: FlatLay(choices[chosen]))))),
          Positioned(left: c.maxWidth * split - 1, top: 0, bottom: 0, child: Container(width: 2, color: Colors.white)),
          Positioned(left: c.maxWidth * split - 16, top: c.maxHeight / 2 - 16, child: const CircleAvatar(radius: 16, backgroundColor: Colors.white, child: Icon(Icons.unfold_more, size: 18, color: C.primary))),
        ]),
      ));
    }
    return Scaffold(
      appBar: AppBar(title: Text('Virtual Try-On', style: heading(22))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Expanded(child: Pill('My Photo', icon: Icons.person, selected: photo != null, onTap: pickPhoto)),
          const SizedBox(width: 8),
          Expanded(child: Pill('Flat-lay Preview', icon: Icons.checkroom, selected: photo == null)),
        ]),
        const SizedBox(height: 14),
        ClipRRect(borderRadius: BorderRadius.circular(22), child: Container(height: 320, color: Theme.of(context).cardColor, child: stage)),
        const SizedBox(height: 6),
        const Text('Experimental: a real AI try-on needs an image-model key. Until then you get a flat-lay of the outfit.', style: TextStyle(color: C.grey, fontSize: 11)),
        const SizedBox(height: 14),
        Text('Choose Outfit', style: heading(18)),
        const SizedBox(height: 8),
        SizedBox(
          height: 78,
          child: ListView.separated(
            scrollDirection: Axis.horizontal, itemCount: choices.length, separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (_, i) => GestureDetector(
              onTap: () => setState(() { chosen = i; applied = false; }),
              child: Container(
                padding: const EdgeInsets.all(3), decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), border: Border.all(color: chosen == i ? C.primary : Colors.transparent, width: 2)),
                child: Row(children: [ItemTile(choices[i].primary!, size: 66), if (choices[i].secondary != null) ...[const SizedBox(width: 4), ItemTile(choices[i].secondary!, size: 66)]]),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        PrimaryButton('Apply Outfit', onTap: choices.isEmpty ? null : () => setState(() => applied = true)),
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
