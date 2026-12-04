import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import '../backend/backend.dart';
import '../backend/errors.dart';
import '../data/db.dart';
import '../data/image_store.dart';
import '../data/models.dart';
import '../services/ai_client.dart';
import '../services/vision.dart';
import '../theme.dart';
import '../widgets/common.dart';

class AddClothingScreen extends ConsumerStatefulWidget {
  final ImageSource? source;
  final Item? editing;
  const AddClothingScreen({super.key, this.source, this.editing});
  @override
  ConsumerState<AddClothingScreen> createState() => _AddClothingScreenState();
}

class _AddClothingScreenState extends ConsumerState<AddClothingScreen> with SingleTickerProviderStateMixin {
  late final ctl = AnimationController(vsync: this, duration: const Duration(seconds: 3));
  static const steps = ['Auto Detect', 'Category', 'Colour', 'Type', 'Style'];
  static const styleOpts = ['Casual', 'Smart Casual', 'Formal', 'Ethnic', 'Streetwear'];
  String path = ''; // absolute path of the photo on this phone
  String rel = ''; // "{userId}/{itemId}.jpg" (also the cloud path)
  String? itemId;
  ImageStore? _images;
  bool _saved = false;
  bool analysing = false;
  Cat cat = Cat.top;
  Color color = const Color(0xFF808080);
  final type = TextEditingController(), colour = TextEditingController(), name = TextEditingController();
  String style = 'Casual';
  List<String> occasions = [];
  String? detectedBy;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    if (e != null) {
      path = e.imagePath; rel = e.imageRel; itemId = e.id; cat = e.cat; color = e.color; type.text = e.subType; colour.text = e.colorName;
      style = e.styles.isEmpty ? 'Casual' : e.styles.first;
      name.text = e.name; occasions = [...e.occasions];
    } else if (widget.source != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => pick(widget.source!));
    }
  }

  @override
  void dispose() {
    // A photo that was taken but never saved must not be left behind on the phone.
    if (!_saved && widget.editing == null && rel.isNotEmpty) _images?.delete(rel);
    ctl.dispose(); type.dispose(); colour.dispose(); name.dispose();
    super.dispose();
  }

  Future<void> pick(ImageSource src) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final x = await ImagePicker().pickImage(source: src, maxWidth: 1000, maxHeight: 1000, imageQuality: 70); // ≈100-150 KB JPEG
      if (x == null) { if (path.isEmpty && mounted && widget.source != null) Navigator.pop(context); return; }
      final uid = ref.read(authApiProvider).current?.id;
      if (uid == null) throw const AuthFailure('Please sign in again');
      final images = await ref.read(imageStoreProvider.future);
      _images = images;
      final profile = ref.read(profileProvider).value;
      itemId ??= newId(); // a retake overwrites the same file, so nothing is orphaned
      rel = '$uid/$itemId.jpg';
      final bytes = await x.readAsBytes();
      await images.write(rel, bytes);
      final file = images.fileFor(rel);
      await FileImage(file).evict(); // a retake reuses the same path: drop the old picture from the image cache
      setState(() { path = file.path; analysing = true; });
      ctl.repeat();
      final results = await Future.wait<Object?>([
        dominantColor(file.path),
        mlLabels(file.path),
        ref.read(aiClientProvider).detect(bytes, gender: profile?.gender ?? 'other').then<Object?>((d) => d, onError: (Object e) => e),
      ]);
      final c = results[0] as Color, guess = guessFromLabels(results[1] as List<String>);
      final g = results[2];
      if (!mounted) return;
      ctl.stop();
      setState(() {
        analysing = false; color = c; colour.text = colorName(c); detectedBy = 'on-device';
        if (guess != null) { cat = guess.$1; type.text = guess.$2; }
        if (g is Detection) {
          detectedBy = 'AI'; cat = g.cat; style = g.style; occasions = g.occasions;
          if (g.subType.isNotEmpty) type.text = g.subType;
          if (g.colorName.isNotEmpty) colour.text = g.colorName;
          if (g.color != null) color = g.color!;
          name.text = g.name;
        }
      });
      if (g is AiLimitException) {
        messenger.showSnackBar(SnackBar(content: Text('${g.message} — used on-device detection this time')));
      } else if (g != null && g is! Detection) {
        messenger.showSnackBar(SnackBar(content: Text('AI unavailable, used on-device detection ($g)')));
      }
    } catch (e) {
      ctl.stop();
      if (mounted) setState(() => analysing = false);
      messenger.showSnackBar(SnackBar(content: Text('Could not read photo: $e')));
    }
  }

  Future<void> save() async {
    final n = ref.read(wardrobeProvider.notifier);
    final t = type.text.trim(), cn = colour.text.trim();
    final auto = '$cn $t'.trim().isEmpty ? 'New item' : '$cn $t'.trim();
    final nm = name.text.trim().isEmpty ? auto : name.text.trim();
    final e = widget.editing;
    if (e != null) {
      await n.save(e.copyWith(name: nm, cat: cat, color: color, colorName: cn, subType: t, styles: [style], occasions: occasions));
    } else {
      await n.add(Item(nm, cn, cat, color, catIcon[cat]!, id: itemId ?? newId(), imageRel: rel, subType: t, styles: [style], occasions: occasions));
    }
    _saved = true;
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final hasPhoto = path.isNotEmpty;
    final editingNoPhoto = widget.editing != null && !hasPhoto; // item without a photo (or photo not downloaded yet)
    final showForm = (hasPhoto || editingNoPhoto) && !analysing;
    return Scaffold(
      appBar: AppBar(title: Text(widget.editing == null ? 'Add New Clothing' : 'Edit Clothing', style: heading(22))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        AnimatedBuilder(
          animation: ctl,
          builder: (_, _) {
            final done = analysing ? (ctl.value * steps.length).floor() : (hasPhoto ? steps.length : 0);
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Container(
                  height: 280, clipBehavior: Clip.antiAlias, decoration: BoxDecoration(color: context.soft, borderRadius: BorderRadius.circular(24)),
                  child: Stack(fit: StackFit.expand, children: [
                    if (hasPhoto) Image.file(File(path), fit: BoxFit.cover)
                    else if (editingNoPhoto) Center(child: ItemTile(widget.editing!, size: 120))
                    else Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      const Icon(Icons.checkroom, color: C.accent, size: 44), const SizedBox(height: 12),
                      TextButton.icon(onPressed: () => pick(ImageSource.camera), icon: const Icon(Icons.photo_camera_outlined, color: C.accent), label: const Text('Camera', style: TextStyle(color: C.primary, fontWeight: FontWeight.w600))),
                      TextButton.icon(onPressed: () => pick(ImageSource.gallery), icon: const Icon(Icons.image_outlined, color: C.accent), label: const Text('Gallery', style: TextStyle(color: C.primary, fontWeight: FontWeight.w600))),
                    ]),
                    if (analysing || hasPhoto) CustomPaint(painter: _Brackets(analysing ? ctl.value : 0)),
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
                      Icon(i < done ? Icons.check_circle : Icons.circle_outlined, size: 20, color: i < done ? C.primary : C.grey),
                    ]),
                  ),
              ])),
            ]);
          },
        ),
        if (showForm) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14), decoration: cardDeco(context),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Review & Edit Tags', key: const Key('review-tags'), style: heading(18)),
              Text(detectedBy == null ? 'Check the details, then save' : 'Detected ${detectedBy == 'AI' ? 'by AI' : 'on-device'} ✓ — fix anything that is wrong', style: const TextStyle(color: C.primary, fontSize: 12)),
              const SizedBox(height: 10),
              TextField(controller: name, decoration: const InputDecoration(labelText: 'Name (e.g. Olive Linen Shirt)')),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [for (final c in catLabel.keys) Pill(catLabel[c]!, selected: cat == c, onTap: () => setState(() => cat = c))]),
              const SizedBox(height: 10),
              TextField(controller: type, decoration: const InputDecoration(labelText: 'Type (shirt, jeans, saree, heels…)')),
              Row(children: [
                Container(width: 26, height: 26, margin: const EdgeInsets.only(right: 10, top: 8), decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: C.grey.withValues(alpha: .4)))),
                Expanded(child: TextField(controller: colour, decoration: const InputDecoration(labelText: 'Colour'))),
              ]),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [for (final s in styleOpts) Pill(s, selected: style == s, onTap: () => setState(() => style = s))]),
              const SizedBox(height: 14),
              const Text('Occasions', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final o in knownOccasions)
                  FilterChip(label: Text(o), selected: occasions.contains(o), onSelected: (v) => setState(() => v ? occasions.add(o) : occasions.remove(o))),
              ]),
            ]),
          ),
        ],
        const SizedBox(height: 20),
        Row(children: [
          if (widget.editing == null) ...[
            Expanded(child: Pill('Retake', icon: Icons.refresh, onTap: () => pick(ImageSource.camera))),
            const SizedBox(width: 12),
          ],
          Expanded(flex: 2, child: PrimaryButton(widget.editing == null ? 'Add to Wardrobe ✓' : 'Save ✓', sparkle: false, onTap: showForm ? save : null)),
        ]),
      ]),
    );
  }
}

class _Brackets extends CustomPainter {
  final double t;
  _Brackets(this.t);
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()..color = C.primary.withValues(alpha: .6 + .4 * (t * 8 % 1))..style = PaintingStyle.stroke..strokeWidth = 4..strokeCap = StrokeCap.round;
    const m = 22.0, l = 34.0;
    for (final (x, y, dx, dy) in [(m, m, 1.0, 1.0), (s.width - m, m, -1.0, 1.0), (m, s.height - m, 1.0, -1.0), (s.width - m, s.height - m, -1.0, -1.0)]) {
      c.drawLine(Offset(x, y), Offset(x + dx * l, y), p);
      c.drawLine(Offset(x, y), Offset(x, y + dy * l), p);
    }
    if (t > 0) c.drawLine(Offset(m, m + (s.height - 2 * m) * t), Offset(s.width - m, m + (s.height - 2 * m) * t), p..strokeWidth = 1.5);
  }
  @override
  bool shouldRepaint(_Brackets o) => o.t != t;
}
