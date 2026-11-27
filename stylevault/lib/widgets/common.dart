import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../data/demo.dart';
import '../theme.dart';

BoxDecoration cardDeco(BuildContext c, {double r = 22}) => BoxDecoration(
      color: Theme.of(c).cardColor,
      borderRadius: BorderRadius.circular(r),
      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .07), blurRadius: 14, offset: const Offset(0, 5))],
    );

class GreenButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool sparkle;
  const GreenButton(this.label, {super.key, this.icon, this.onTap, this.sparkle = true});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () { HapticFeedback.lightImpact(); onTap?.call(); },
        child: Container(
          height: 52, width: double.infinity, alignment: Alignment.center,
          decoration: BoxDecoration(gradient: greenGradient, borderRadius: BorderRadius.circular(30),
              boxShadow: [BoxShadow(color: C.green.withValues(alpha: .3), blurRadius: 12, offset: const Offset(0, 5))]),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, color: Colors.white, size: 20), const SizedBox(width: 8)],
            Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 16)),
            if (sparkle) ...[const SizedBox(width: 8), const Icon(Icons.auto_awesome, color: C.gold, size: 18)],
          ]),
        ),
      );
}

class Pill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  const Pill(this.label, {super.key, this.selected = false, this.onTap, this.icon});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? C.green : Theme.of(context).cardColor,
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: selected ? C.green : C.grey.withValues(alpha: .25)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 16, color: selected ? Colors.white : C.green), const SizedBox(width: 6)],
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: selected ? Colors.white : null))),
          ]),
        ),
      );
}

/// Placeholder "photo" for a clothing item (real photos arrive in Phase 2).
class ItemTile extends StatelessWidget {
  final Item item;
  final double size;
  final bool showFav;
  const ItemTile(this.item, {super.key, this.size = 56, this.showFav = false});
  @override
  Widget build(BuildContext context) {
    final light = item.color.computeLuminance() > .5;
    return Container(
      width: size, height: size,
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor, borderRadius: BorderRadius.circular(size * .28),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .06), blurRadius: 8, offset: const Offset(0, 3))],
      ),
      child: Stack(alignment: Alignment.center, children: [
        if (item.imagePath.isNotEmpty)
          ClipRRect(borderRadius: BorderRadius.circular(size * .28), child: Image.file(File(item.imagePath), width: size, height: size, fit: BoxFit.cover, cacheWidth: 300,
              errorBuilder: (_, _, _) => Icon(item.icon, color: C.grey)))
        else Container(
          width: size * .62, height: size * .62,
          decoration: BoxDecoration(color: item.color, borderRadius: BorderRadius.circular(size * .18),
              border: light ? Border.all(color: C.grey.withValues(alpha: .25)) : null),
          child: Icon(item.icon, size: size * .36, color: light ? C.grey : Colors.white70),
        ),
        if (showFav)
          Positioned(right: 6, bottom: 6,
              child: Icon(item.fav ? Icons.favorite : Icons.favorite_border, size: 15, color: item.fav ? Colors.redAccent : C.grey)),
      ]),
    );
  }
}

class ItemRow extends StatelessWidget {
  final List<Item> items;
  final double size;
  const ItemRow(this.items, {super.key, this.size = 56});
  @override
  Widget build(BuildContext context) => SizedBox(
        height: size,
        child: ListView.separated(
          scrollDirection: Axis.horizontal, itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (_, i) => ItemTile(items[i], size: size),
        ),
      );
}

class Tag extends StatelessWidget {
  final String label;
  const Tag(this.label, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: C.green.withValues(alpha: .08), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.check, size: 13, color: C.green), const SizedBox(width: 4),
          Flexible(child: Text(label, style: const TextStyle(fontSize: 12, color: C.green, fontWeight: FontWeight.w500))),
        ]),
      );
}

class Heading extends StatelessWidget {
  final String title;
  final String? sub;
  const Heading(this.title, {super.key, this.sub});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: serif(28)),
        if (sub != null) Text(sub!, style: const TextStyle(color: C.grey, fontSize: 13)),
      ]);
}

/// Simple shimmer placeholder for loading states.
class Shimmer extends StatefulWidget {
  final double h;
  const Shimmer({super.key, this.h = 80});
  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat(reverse: true);
  @override
  void dispose() { c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: c,
        builder: (_, _) => Container(
          height: widget.h,
          decoration: BoxDecoration(
              color: Color.lerp(C.grey.withValues(alpha: .1), C.grey.withValues(alpha: .25), c.value),
              borderRadius: BorderRadius.circular(18)),
        ),
      );
}

Widget page(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: child);

void go(BuildContext c, Widget w) => Navigator.of(c).push(PageRouteBuilder(
      pageBuilder: (_, a, _) => FadeTransition(
          opacity: a,
          child: SlideTransition(
              position: Tween(begin: const Offset(0, .04), end: Offset.zero).animate(a), child: w)),
      transitionDuration: const Duration(milliseconds: 250),
    ));
