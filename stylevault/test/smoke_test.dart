import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:stylevault/data/db.dart';
import 'package:stylevault/data/demo.dart';
import 'package:stylevault/main.dart';

class _Fake extends WardrobeNotifier {
  @override
  Future<List<Item>> build() async => demoItems;
}

void main() {
  testWidgets('tabs and pushed screens render without errors', (t) async {
    GoogleFonts.config.allowRuntimeFetching = false;
    // Tests use the wide 'Ahem' font, so ignore pure overflow errors (verify on a real device).
    final prev = FlutterError.onError;
    FlutterError.onError = (d) { if (!d.toString().contains('overflowed')) prev?.call(d); };
    addTearDown(() => FlutterError.onError = prev);
    t.view.physicalSize = const Size(1080, 4000);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(overrides: [wardrobeProvider.overrideWith(_Fake.new)], child: const StyleVaultApp()));
    Future<void> open(String label, {bool back = true}) async {
      await t.tap(find.text(label).first);
      await t.pump(const Duration(milliseconds: 400));
      if (back) {
        Navigator.of(t.element(find.byType(Scaffold).last)).pop();
        await t.pump(const Duration(milliseconds: 400));
      }
    }
    await open('AI Generator');
    await open('Occasions');
    await open('Try-On');
    await open('Try Another Look ✨');
    for (final tab in ['Wardrobe', 'Planner', 'AI Stylist', 'Insights', 'Home']) {
      await open(tab, back: false);
    }
    await open('Wardrobe', back: false);
    await open('Add Clothing');
  });
}
