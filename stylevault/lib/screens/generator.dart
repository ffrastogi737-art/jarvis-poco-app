import 'package:material_ui/material_ui.dart';
import '../data/demo.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'result.dart';

class GeneratorScreen extends StatefulWidget {
  const GeneratorScreen({super.key});
  @override
  State<GeneratorScreen> createState() => _GeneratorScreenState();
}

class _GeneratorScreenState extends State<GeneratorScreen> {
  int mode = 0, preset = 1;
  static const modes = [(Icons.today, 'Daily'), (Icons.celebration, 'Occasion'), (Icons.casino, 'Random'), (Icons.tune, 'Custom')];
  static const presets = ['Old Money', 'Smart Casual', 'Streetwear', 'Indian Ethnic', 'Quiet Luxury'];
  @override
  Widget build(BuildContext context) {
    Widget row(IconData i, String k, String v, [Widget? trail]) => Container(
          margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(14), decoration: cardDeco(context, r: 18),
          child: Row(children: [
            Icon(i, color: C.green), const SizedBox(width: 12),
            Expanded(child: Text(k, style: const TextStyle(fontWeight: FontWeight.w600))),
            trail ?? Text(v, style: const TextStyle(color: C.grey, fontSize: 12)),
            const Icon(Icons.chevron_right, color: C.grey),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: Text('AI Outfit Generator', style: serif(22))),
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
                  decoration: BoxDecoration(color: mode == i ? C.green : Theme.of(context).cardColor, borderRadius: BorderRadius.circular(16)),
                  child: Column(children: [
                    Icon(modes[i].$1, color: mode == i ? Colors.white : C.green, size: 20),
                    Text(modes[i].$2, style: TextStyle(fontSize: 12, color: mode == i ? Colors.white : null)),
                  ]),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 14),
        row(Icons.event, 'Occasion', 'Office / Work'),
        row(Icons.wb_sunny_outlined, 'Weather', '22°C • Partly Cloudy'),
        row(Icons.layers_outlined, 'Style', 'Minimalist Rich'),
        row(Icons.palette_outlined, 'Colour Vibe', '', Row(children: [for (final c in [olive, cream, white]) Container(margin: const EdgeInsets.only(right: 4), width: 18, height: 18, decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: C.grey.withValues(alpha: .3))))])),
        const SizedBox(height: 8),
        GreenButton('Generate Outfit', onTap: () => go(context, ResultScreen(look: todayLook))),
        const SizedBox(height: 18),
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal, itemCount: presets.length, separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (_, i) => Pill(presets[i], selected: preset == i, onTap: () => setState(() => preset = i)),
          ),
        ),
      ]),
    );
  }
}
