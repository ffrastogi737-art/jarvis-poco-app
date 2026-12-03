import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../backend/profile.dart';
import '../data/db.dart';
import '../engine/outfit_engine.dart';
import '../services/weather.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'result.dart';

class GeneratorScreen extends ConsumerStatefulWidget {
  const GeneratorScreen({super.key});
  @override
  ConsumerState<GeneratorScreen> createState() => _GeneratorScreenState();
}

class _GeneratorScreenState extends ConsumerState<GeneratorScreen> {
  int mode = 0;
  String occasion = 'Office', style = 'Smart Casual';
  static const modes = [(Icons.today, 'Daily'), (Icons.celebration, 'Occasion'), (Icons.casino, 'Random'), (Icons.tune, 'Custom')];
  static const presets = ['Old Money', 'Smart Casual', 'Streetwear', 'Indian Ethnic', 'Quiet Luxury'];
  static final occ = occasionRange.keys.where((k) => k != 'Daily' && k != 'Casual').toList();
  bool get manual => mode == 1 || mode == 3;

  Future<void> choose(List<String> opts, void Function(String) set) async {
    final v = await showModalBottomSheet<String>(context: context, builder: (c) => SafeArea(child: ListView(shrinkWrap: true, children: [for (final o in opts) ListTile(title: Text(o), onTap: () => Navigator.pop(c, o))])));
    if (v != null) setState(() => set(v));
  }

  void generate() {
    final rng = Random();
    final now = DateTime.now();
    final o = mode == 0 ? (now.weekday >= 6 ? 'Casual Outing' : 'Office') : mode == 2 ? occ[rng.nextInt(occ.length)] : occasion;
    final s = mode == 2 ? presets[rng.nextInt(presets.length)] : (mode == 0 ? null : style);
    go(context, ResultScreen(request: makeRequest(ref, o, style: s == null ? null : styleTag(s))));
  }

  @override
  Widget build(BuildContext context) {
    final wx = ref.watch(weatherProvider).value ?? Weather.fallback;
    Widget row(IconData i, String k, String v, {VoidCallback? onTap}) => GestureDetector(
          onTap: onTap,
          child: Container(
            margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(14), decoration: cardDeco(context, r: 18),
            child: Row(children: [
              Icon(i, color: C.primary), const SizedBox(width: 12),
              Expanded(child: Text(k, style: const TextStyle(fontWeight: FontWeight.w600))),
              Flexible(child: Text(v, overflow: TextOverflow.ellipsis, style: const TextStyle(color: C.grey, fontSize: 12))),
              if (onTap != null) const Icon(Icons.chevron_right, color: C.grey),
            ]),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: Text('AI Outfit Generator', style: heading(22))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Create outfits from your own wardrobe', style: TextStyle(color: C.grey)),
        const SizedBox(height: 14),
        Row(children: [
          for (var i = 0; i < modes.length; i++)
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => mode = i),
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 3), padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(color: mode == i ? C.primary : Theme.of(context).cardColor, borderRadius: BorderRadius.circular(16)),
                  child: Column(children: [
                    Icon(modes[i].$1, color: mode == i ? Colors.white : C.primary, size: 20),
                    Text(modes[i].$2, style: TextStyle(fontSize: 12, color: mode == i ? Colors.white : null)),
                  ]),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 14),
        row(Icons.event, 'Occasion', manual ? occasion : 'Auto', onTap: manual ? () => choose(occ, (v) => occasion = v) : null),
        row(Icons.wb_sunny_outlined, 'Weather', '${wx.temp.round()}°C • ${wx.condition}'),
        row(Icons.layers_outlined, 'Style', manual ? style : 'Auto', onTap: manual ? () => choose([...presets, 'Minimalist Rich'], (v) => style = v) : null),
        const SizedBox(height: 8),
        PrimaryButton('Generate Outfit', onTap: generate),
        if (manual) ...[
          const SizedBox(height: 18),
          SizedBox(
            height: 38,
            child: ListView.separated(
              scrollDirection: Axis.horizontal, itemCount: presets.length, separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => Pill(presets[i], selected: style == presets[i], onTap: () => setState(() => style = presets[i])),
            ),
          ),
        ],
      ]),
    );
  }
}
