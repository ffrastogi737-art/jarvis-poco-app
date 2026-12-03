import 'dart:io';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../data/models.dart';
import '../theme.dart';
import 'garment.dart';

BoxDecoration cardDeco(BuildContext c, {double r = 20}) => BoxDecoration(
      color: Theme.of(c).cardColor,
      borderRadius: BorderRadius.circular(r),
      border: Border.all(color: Theme.of(c).dividerColor),
      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .04), blurRadius: 16, offset: const Offset(0, 6))],
    );

/// Filled indigo pill (primary action).
class PrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool sparkle;
  const PrimaryButton(this.label, {super.key, this.icon, this.onTap, this.sparkle = true});
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: GestureDetector(
          onTap: onTap == null ? null : () { HapticFeedback.lightImpact(); onTap!(); },
          child: Container(
            height: 54, width: double.infinity, alignment: Alignment.center,
            decoration: BoxDecoration(color: onTap == null ? C.primary.withValues(alpha: .45) : C.primary, borderRadius: BorderRadius.circular(30)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, color: Colors.white, size: 20), const SizedBox(width: 8)],
              Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 16))),
              if (sparkle) ...[const SizedBox(width: 8), const Icon(Icons.auto_awesome, color: Colors.white, size: 18)],
            ]),
          ),
        ),
      );
}

/// Outlined indigo pill; filled when [selected].
class Pill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final double height;
  const Pill(this.label, {super.key, this.selected = false, this.onTap, this.icon, this.height = 40});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: height, alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: selected ? C.primary : Theme.of(context).cardColor,
            borderRadius: BorderRadius.circular(40),
            border: Border.all(color: C.primary.withValues(alpha: selected ? 1 : .55), width: 1.4),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 18, color: selected ? Colors.white : C.primary), const SizedBox(width: 8)],
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: selected ? Colors.white : C.primary))),
          ]),
        ),
      );
}

/// Item "photo": the user's photo, or a drawn garment on a soft background.
class ItemTile extends StatelessWidget {
  final Item item;
  final double size;
  final bool showFav;
  const ItemTile(this.item, {super.key, this.size = 56, this.showFav = false});
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size, height: size, clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: dark ? const Color(0xFF22242E) : C.soft, borderRadius: BorderRadius.circular(size * .2)),
      child: Stack(fit: StackFit.expand, children: [
        if (item.imagePath.isNotEmpty)
          Image.file(File(item.imagePath), fit: BoxFit.cover, cacheWidth: 400, errorBuilder: (_, _, _) => Padding(padding: EdgeInsets.all(size * .12), child: GarmentArt(item)))
        else
          Padding(padding: EdgeInsets.all(size * .1), child: GarmentArt(item)),
        if (showFav)
          Positioned(right: 6, bottom: 6, child: Icon(item.fav ? Icons.favorite : Icons.favorite_border, size: 15, color: item.fav ? Colors.redAccent : C.grey)),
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
        decoration: BoxDecoration(color: context.tint, borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.check, size: 13, color: context.onTint), const SizedBox(width: 4),
          Flexible(child: Text(label, style: TextStyle(fontSize: 12, color: context.onTint, fontWeight: FontWeight.w600))),
        ]),
      );
}

class Heading extends StatelessWidget {
  final String title;
  final String? sub;
  const Heading(this.title, {super.key, this.sub});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: heading(30, w: FontWeight.w500)),
        if (sub != null && sub!.isNotEmpty) Text(sub!, style: const TextStyle(color: C.grey, fontSize: 13)),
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
          decoration: BoxDecoration(color: Color.lerp(context.soft, Theme.of(context).dividerColor, c.value), borderRadius: BorderRadius.circular(16)),
        ),
      );
}

void go(BuildContext c, Widget w) => Navigator.of(c).push(PageRouteBuilder(
      pageBuilder: (_, a, _) => FadeTransition(
          opacity: a,
          child: SlideTransition(position: Tween(begin: const Offset(0, .04), end: Offset.zero).animate(a), child: w)),
      transitionDuration: const Duration(milliseconds: 250),
    ));
