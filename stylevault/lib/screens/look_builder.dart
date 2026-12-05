import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../backend/retail.dart';
import '../data/models.dart';
import '../services/ai_client.dart' show ShopRec;
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/garment.dart';
import 'owner.dart' show ShopImage;

/// The places in a look. Each holds one piece, so chinos AND loafers AND a necklace can all be picked.
enum Slot {
  top('Top'), bottom('Bottom'), footwear('Footwear'), jewellery('Jewellery'), extra('Extra');
  final String label;
  const Slot(this.label);
}

Slot slotForCat(Cat c) => switch (c) {
      Cat.top || Cat.outer || Cat.dress || Cat.ethnic => Slot.top,
      Cat.bottom => Slot.bottom,
      Cat.shoes => Slot.footwear,
      Cat.jewellery => Slot.jewellery,
      Cat.accessory => Slot.extra,
    };

/// Slot names the stylist uses ("top", "footwear", …); bags and anything else go to Extra.
Slot slotForName(String s) => Slot.values.where((x) => x.name == s).firstOrNull ?? Slot.extra;

/// One chosen piece: the customer's photo, a closet item, a showroom piece or a shopping idea.
class Pick {
  final String title, url, image;   // image: reference photo URL of a shopping idea ('' = drawn art)
  final Uint8List? photo;
  final Item? item;
  final ShopPiece? piece;
  final ShopRec? rec;
  const Pick({this.title = '', this.url = '', this.image = '', this.photo, this.item, this.piece, this.rec});
}

class LookState {
  final Map<Slot, Pick> picks;
  const LookState([this.picks = const {}]);
  int get picked => picks.length;
}

class LookBuilder extends Notifier<LookState> {
  @override
  LookState build() => const LookState();

  void _put(Slot s, Pick p) => state = LookState({...state.picks, s: p});

  /// The photo the customer attached; [slot] is what the stylist says it shows ('' = top).
  void setAnchor(Uint8List photo, String slot) => _put(slotForName(slot.isEmpty ? 'top' : slot), Pick(title: 'Your photo', photo: photo));

  /// Auto-fill from the stylist's closet matches, but never override what the customer already chose.
  void suggestCloset(Item i) {
    final s = slotForCat(i.cat);
    if (!state.picks.containsKey(s)) _put(s, Pick(title: i.name, item: i));
  }

  /// The stylist says the photo shows [slot] (not the default top): move it there.
  void moveAnchor(Uint8List photo, String slot) {
    final s = slotForName(slot);
    final from = state.picks.entries.where((e) => identical(e.value.photo, photo)).firstOrNull?.key;
    if (from == null || from == s) return;
    state = LookState({...state.picks}..remove(from)..[s] = Pick(title: 'Your photo', photo: photo));
  }

  void chooseCloset(Item i) => _put(slotForCat(i.cat), Pick(title: i.name, item: i));
  void chooseJewellery(ShopPiece p) => _put(Slot.jewellery, Pick(title: p.title, piece: p));
  void chooseRec(ShopRec r, String url, {String image = ''}) => _put(slotForName(r.category), Pick(title: r.title, rec: r, url: url, image: image));
  void clear(Slot s) => state = LookState({...state.picks}..remove(s));
  void reset() => state = const LookState();
}

final lookBuilderProvider = NotifierProvider<LookBuilder, LookState>(LookBuilder.new);

/// Sticky strip at the top of the stylist: one thumbnail per slot, filled as the customer taps "Choose this".
class LookBuilderBar extends ConsumerWidget {
  const LookBuilderBar({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(lookBuilderProvider), api = ref.read(retailProvider), look = ref.read(lookBuilderProvider.notifier);
    Widget thumb(Pick p) {
      if (p.photo != null) return Image.memory(p.photo!, fit: BoxFit.cover, cacheWidth: 200);
      if (p.item != null) return ItemTile(p.item!, size: 56);
      if (p.piece != null) return ShopImage(api.imageUrl(p.piece!.imagePath), size: 56);
      final r = p.rec!;
      if (p.image.isNotEmpty) return ShopImage(p.image, size: 56);
      return Padding(padding: const EdgeInsets.all(6), child: RecArt(category: r.category, text: r.title, color: r.color));
    }

    return Container(
      key: const Key('look-builder'), padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      decoration: BoxDecoration(color: Theme.of(context).cardColor, border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor))),
      child: Column(children: [
        Row(children: [
          Expanded(child: Text('Your look · ${s.picked} picked', key: const Key('look-count'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
          TextButton.icon(onPressed: look.reset, icon: const Icon(Icons.refresh, size: 16), label: const Text('Reset Look'), style: TextButton.styleFrom(visualDensity: VisualDensity.compact)),
        ]),
        Row(children: [
          for (final slot in Slot.values)
            Expanded(child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Column(children: [
                GestureDetector(
                  key: Key('slot-${slot.name}'), onTap: s.picks[slot] == null ? null : () => look.clear(slot),
                  child: AspectRatio(aspectRatio: 1, child: CustomPaint(
                    painter: s.picks[slot] == null ? _Dashed(C.grey.withValues(alpha: .6)) : null,
                    child: Container(
                      decoration: s.picks[slot] == null ? null : BoxDecoration(border: Border.all(color: C.primary, width: 1.4), borderRadius: BorderRadius.circular(12), color: context.tint),
                      clipBehavior: s.picks[slot] == null ? Clip.none : Clip.antiAlias,
                      child: s.picks[slot] == null ? const Icon(Icons.add, size: 18, color: C.grey) : thumb(s.picks[slot]!),
                    ),
                  )),
                ),
                const SizedBox(height: 3),
                Text(slot.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: s.picks[slot] == null ? C.grey : C.primary, fontWeight: FontWeight.w600)),
              ]),
            )),
        ]),
      ]),
    );
  }
}

class _Dashed extends CustomPainter {
  final Color color;
  _Dashed(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12)));
    final paint = Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 1.4;
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, d + 5), paint);
      }
    }
  }
  @override
  bool shouldRepaint(_Dashed o) => o.color != color;
}
