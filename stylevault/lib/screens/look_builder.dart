import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../backend/retail.dart';
import '../data/models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'owner.dart' show ShopImage;

/// A shopping idea the customer locked into the "Footwear / Extra" slot.
class PickedExtra {
  final String title, url;
  const PickedExtra(this.title, this.url);
}

/// The look being built in the stylist chat: outfit (anchor photo or closet piece) + jewellery + footwear / extra.
class LookState {
  final Uint8List? anchor;
  final Item? closet;
  final ShopPiece? jewellery;
  final PickedExtra? extra;
  const LookState({this.anchor, this.closet, this.jewellery, this.extra});
  bool get hasOutfit => anchor != null || closet != null;
  int get picked => (hasOutfit ? 1 : 0) + (jewellery != null ? 1 : 0) + (extra != null ? 1 : 0);
}

class LookBuilder extends Notifier<LookState> {
  @override
  LookState build() => const LookState();

  /// A photo attached in the chat becomes the outfit slot (and replaces an earlier closet pick).
  void setAnchor(Uint8List photo) => state = LookState(anchor: photo, jewellery: state.jewellery, extra: state.extra);

  /// Auto-fill from the stylist's closet match, but never override what the customer already chose.
  void suggestOutfit(Item item) {
    if (!state.hasOutfit) state = LookState(closet: item, jewellery: state.jewellery, extra: state.extra);
  }

  void chooseOutfit(Item i) => state = LookState(closet: i, jewellery: state.jewellery, extra: state.extra);
  void chooseJewellery(ShopPiece p) => state = LookState(anchor: state.anchor, closet: state.closet, jewellery: p, extra: state.extra);
  void chooseExtra(PickedExtra e) => state = LookState(anchor: state.anchor, closet: state.closet, jewellery: state.jewellery, extra: e);
  void reset() => state = const LookState();
}

final lookBuilderProvider = NotifierProvider<LookBuilder, LookState>(LookBuilder.new);

/// Sticky strip at the top of the stylist: three slots that fill up as the customer taps "Choose this".
class LookBuilderBar extends ConsumerWidget {
  const LookBuilderBar({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(lookBuilderProvider), api = ref.read(retailProvider);
    return Container(
      key: const Key('look-builder'), padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
      decoration: BoxDecoration(color: Theme.of(context).cardColor, border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor))),
      child: Column(children: [
        Row(children: [
          Expanded(child: Text('Your look · ${s.picked} of 3 picked', key: const Key('look-count'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
          TextButton.icon(onPressed: ref.read(lookBuilderProvider.notifier).reset, icon: const Icon(Icons.refresh, size: 16), label: const Text('Reset Look'),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact)),
        ]),
        Row(children: [
          Expanded(child: _Slot('Outfit', s.hasOutfit
              ? (s.anchor != null ? Image.memory(s.anchor!, fit: BoxFit.cover, cacheWidth: 200) : ItemTile(s.closet!, size: 56))
              : null)),
          const SizedBox(width: 8),
          Expanded(child: _Slot('Jewellery', s.jewellery == null ? null : ShopImage(api.imageUrl(s.jewellery!.imagePath), size: 56), caption: s.jewellery?.title)),
          const SizedBox(width: 8),
          Expanded(child: _Slot('Footwear / Extra', s.extra == null ? null : const Icon(Icons.shopping_bag_outlined, color: C.primary), caption: s.extra?.title)),
        ]),
      ]),
    );
  }
}

class _Slot extends StatelessWidget {
  final String label;
  final Widget? child;
  final String? caption;
  const _Slot(this.label, this.child, {this.caption});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: 74,
        child: CustomPaint(
          painter: child == null ? _Dashed(C.grey.withValues(alpha: .6)) : null,
          child: Container(
            decoration: child == null ? null : BoxDecoration(border: Border.all(color: C.primary, width: 1.4), borderRadius: BorderRadius.circular(14), color: context.tint),
            clipBehavior: child == null ? Clip.none : Clip.antiAlias,
            child: child == null
                ? Center(child: Text(label, textAlign: TextAlign.center, style: const TextStyle(color: C.grey, fontSize: 11.5)))
                : Row(children: [
                    SizedBox(width: 56, height: 74, child: Center(child: SizedBox(width: 56, height: 56, child: ClipRRect(borderRadius: BorderRadius.circular(8), child: child)))),
                    Expanded(child: Padding(padding: const EdgeInsets.only(right: 4), child: Text(caption ?? label, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600)))),
                  ]),
          ),
        ),
      );
}

class _Dashed extends CustomPainter {
  final Color color;
  _Dashed(this.color);
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14)));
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
