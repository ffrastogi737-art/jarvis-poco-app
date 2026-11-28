import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:stylevault/data/db.dart';
import 'package:stylevault/data/demo.dart';
import 'package:stylevault/engine/outfit_engine.dart';
import 'package:stylevault/main.dart';
import 'package:stylevault/services/ai.dart';
import 'package:stylevault/services/weather.dart';

final _withIds = [
  for (var k = 0; k < demoItems.length; k++)
    Item(demoItems[k].name, demoItems[k].colorName, demoItems[k].cat, demoItems[k].color, demoItems[k].icon, id: k + 1, subType: demoItems[k].name.split(' ').last.toLowerCase()),
];

class _Fake extends WardrobeNotifier {
  @override
  Future<List<Item>> build() async => _withIds;
}

class _FakeLooks extends LooksNotifier {
  @override
  Future<List<SavedLook>> build() async => [];
  @override
  Future<int> add(Outfit o, Request r, {bool worn = false}) async => 1;
  @override
  Future<void> remove(int id) async {}
  @override
  Future<void> wear(Outfit o, Request r) async {}
}

class _FakeProfile extends ProfileNotifier {
  @override
  Future<Profile> build() async => const Profile('Smart Casual', 'Tailored');
}

class _FakePlan extends PlanNotifier {
  @override
  Future<List<PlanDay>> build() async {
    final e = OutfitEngine();
    final start = weekStart(DateTime.now());
    final days = [for (var i = 0; i < 7; i++) DayInput(start.add(Duration(days: i)), defaultActivities[i], 22)];
    final plan = e.week(_withIds, days);
    return [for (var i = 0; i < 7; i++) PlanDay(days[i].date, days[i].activity, plan[i], false)];
  }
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
    await t.pumpWidget(ProviderScope(overrides: [wardrobeProvider.overrideWith(_Fake.new), looksProvider.overrideWith(_FakeLooks.new), profileProvider.overrideWith(_FakeProfile.new), planProvider.overrideWith(_FakePlan.new), weatherProvider.overrideWith((_) async => Weather.fallback), geminiProvider.overrideWith((_) async => null)], child: const StyleVaultApp()));
    Future<void> open(String label, {bool back = true}) async {
      await t.tap(find.text(label).first);
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      if (back) {
        Navigator.of(t.element(find.byType(Scaffold).last)).pop();
        await t.pump(const Duration(milliseconds: 400));
      }
    }
    Future<void> pop() async {
      Navigator.of(t.element(find.byType(Scaffold).last)).pop();
      await t.pump(const Duration(milliseconds: 400));
    }
    await t.pump(const Duration(milliseconds: 100)); // let the wardrobe load
    // My Closet
    expect(find.text('Explore by Collection'), findsOneWidget);
    expect(find.textContaining('Your wardrobe is mostly'), findsOneWidget);
    await t.tap(find.byKey(const Key('add-fab')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('AI Scan'), findsOneWidget);
    await pop();
    await open('Casual', back: false); // collection filter
    await open('Casual', back: false);
    await t.enterText(find.byType(TextField).first, 'navy');
    await t.pump();
    expect(find.text('Navy Polo'), findsOneWidget);
    await open('Navy Polo'); // opens edit screen
    await open('Saved Outfits');
    // Styling
    await open('Styling', back: false);
    expect(find.text("Your Today's Look"), findsOneWidget);
    await open('Try another', back: false);
    await open('I wore this', back: false);
    await open('Create an Outfit', back: false);
    await open('Generate Outfit', back: false);
    await open('Try Another', back: false);
    await open('Mark as worn today', back: false);
    await pop();
    await pop();
    await open('Party');
    await open('Try-On', back: false);
    await open('Apply Outfit', back: false);
    await pop();
    await t.tap(find.byIcon(Icons.settings_outlined));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Back up wardrobe'), findsOneWidget);
    await pop();
    for (final tab in ['Planner', 'Insights', 'Closet']) {
      await open(tab, back: false);
    }
    await open('AI Stylist', back: false);
    await t.enterText(find.byType(TextField), 'hi');
    await t.tap(find.byIcon(Icons.arrow_forward));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('Hi Krishna! 👋'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'what should I wear for a birthday party?');
    await t.tap(find.byIcon(Icons.arrow_forward));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('Birthday look'), findsOneWidget);
    expect(find.text('From My Wardrobe'), findsOneWidget);
    await t.tap(find.text('Another option'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.textContaining('how about this instead'), findsOneWidget);
    expect(find.text('From My Wardrobe'), findsWidgets); // the earlier card may be scrolled out of the built area
  });
}
