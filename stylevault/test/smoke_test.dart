import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stylevault/backend/backend.dart';
import 'package:stylevault/backend/entitlement.dart';
import 'package:stylevault/data/db.dart';
import 'package:stylevault/data/models.dart';
import 'package:stylevault/data/session.dart';
import 'package:stylevault/data/sync.dart';
import 'package:stylevault/engine/outfit_engine.dart';
import 'package:stylevault/main.dart';
import 'package:stylevault/screens/gate.dart';
import 'package:stylevault/screens/onboarding.dart';
import 'package:stylevault/services/geocode.dart';
import 'package:stylevault/services/weather.dart';
import 'package:stylevault/widgets/common.dart';
import 'helpers.dart';

class _Wardrobe extends WardrobeNotifier {
  final List<Item> items;
  _Wardrobe(this.items);
  @override
  Future<List<Item>> build() async => items;
}

class _Looks extends LooksNotifier {
  @override
  Future<List<SavedLook>> build() async => [];
  @override
  Future<String> add(Outfit o, Request r, {bool worn = false}) async => 'l1';
  @override
  Future<void> remove(String id) async {}
  @override
  Future<void> wear(Outfit o, Request r) async {}
}

class _Plan extends PlanNotifier {
  final List<Item> items;
  _Plan(this.items);
  @override
  Future<List<PlanDay>> build() async {
    final start = weekStart(DateTime.now());
    final days = [for (var i = 0; i < 7; i++) DayInput(start.add(Duration(days: i)), defaultActivities[i], 22)];
    final plan = OutfitEngine().week(items, days);
    return [for (var i = 0; i < 7; i++) PlanDay(days[i].date, days[i].activity, plan[i], false)];
  }
}

class FakeSession implements SessionControl {
  final FakeAuth auth;
  int ended = 0;
  FakeSession(this.auth);
  @override
  Future<void> end() async { ended++; await auth.signOut(); }
}

class Rig {
  final FakeAuth auth;
  final FakeBackend backend;
  final FakeSession session;
  Rig(this.auth, this.backend, this.session);
}

const asha = {'id': 'u1', 'display_name': 'Asha Rao', 'gender': 'women', 'city': 'Pune', 'lat': 18.52, 'lon': 73.85, 'timezone': 'Asia/Kolkata', 'style_identity': 'Casual Chic', 'fit_preference': 'Relaxed'};

Future<Rig> pumpApp(WidgetTester t, {bool signedIn = true, bool profile = true, List<Item>? wardrobe, bool configured = true, Object? profileError, List<GeoPlace>? cities}) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  // Tests use the wide 'Ahem' font, so pure overflow errors are ignored here (the layout is checked on real fonts separately).
  final prev = FlutterError.onError;
  FlutterError.onError = (d) { if (!d.exceptionAsString().contains('overflowed')) prev?.call(d); };
  addTearDown(() => FlutterError.onError = prev);
  SharedPreferences.setMockInitialValues({});
  t.view.physicalSize = const Size(1080, 4000);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final auth = FakeAuth(signedIn ? const AppUser('u1', 'asha@x.com') : null);
  final backend = FakeBackend()..profileRow = profile ? {...asha} : null..profileError = profileError;
  final session = FakeSession(auth);
  final items = wardrobe ?? sampleWardrobe();
  await t.pumpWidget(ProviderScope(retry: noRetry, overrides: [
    backendConfiguredProvider.overrideWithValue(configured),
    authApiProvider.overrideWithValue(auth), backendProvider.overrideWithValue(backend), sessionProvider.overrideWithValue(session),
    wardrobeProvider.overrideWith(() => _Wardrobe(items)), looksProvider.overrideWith(_Looks.new), planProvider.overrideWith(() => _Plan(items)),
    weatherProvider.overrideWith((_) async => Weather.fallback), syncProvider.overrideWith(NoSync.new),
    entitlementProvider.overrideWith((_) async => Entitlement(plan: 'trial', trialEndsAt: DateTime.now().add(const Duration(days: 28, hours: 12)))),
    citySearchProvider.overrideWithValue((q) async => cities ?? const [GeoPlace('Pune', 'Maharashtra', 'India', 18.52, 73.85, 'Asia/Kolkata')]),
  ], child: const StyleVaultApp()));
  await settle(t);
  return Rig(auth, backend, session);
}

/// Pumps several frames: state arrives in steps (login → profile → wardrobe), and each step needs its own frame to show.
Future<void> settle(WidgetTester t, [int ms = 600]) async {
  await t.pump();
  for (var i = 0; i < 4; i++) {
    await t.pump(Duration(milliseconds: ms ~/ 4));
  }
}

Future<void> tapText(WidgetTester t, String label, {int ms = 600}) async {
  await t.tap(find.text(label).first);
  await settle(t, ms);
}

Future<void> pop(WidgetTester t) async {
  Navigator.of(t.element(find.byType(Scaffold).last)).pop();
  await settle(t, 400);
}

void main() {
  testWidgets('a build without a backend says so instead of crashing', (t) async {
    await pumpApp(t, configured: false);
    expect(find.textContaining('not connected to a backend'), findsOneWidget);
  });

  testWidgets('signed out: login screen validates, shows friendly errors, supports sign-up, and Google leads to onboarding', (t) async {
    final rig = await pumpApp(t, signedIn: false, profile: false);
    expect(find.text('Continue with Google'), findsOneWidget);
    final fields = find.byType(TextField);

    await tapText(t, 'Sign in');
    expect(find.text('Enter a valid email address'), findsOneWidget);
    await t.enterText(fields.at(0), 'asha@x.com');
    await t.enterText(fields.at(1), '123');
    await tapText(t, 'Sign in');
    expect(find.text('Password must be at least 6 characters'), findsOneWidget);
    await t.enterText(fields.at(1), 'wrongpw');
    await tapText(t, 'Sign in');
    expect(find.text('Wrong email or password'), findsOneWidget);

    await tapText(t, 'New here? Create an account');
    expect(find.text('Create account'), findsOneWidget);
    await t.enterText(fields.at(1), 'goodpassword');
    await tapText(t, 'Create account');
    expect(find.textContaining('confirmation link'), findsOneWidget);
    expect(rig.auth.calls, containsAll(['login:asha@x.com', 'signup:asha@x.com']));

    await tapText(t, 'Continue with Google');
    expect(find.text('Welcome to StyleVault'), findsOneWidget); // signed in, but no profile yet
  });

  testWidgets('onboarding: Continue needs a name AND a chosen city; the profile saved has the exact city, coordinates and timezone', (t) async {
    final rig = await pumpApp(t, profile: false);
    expect(find.text('Welcome to StyleVault'), findsOneWidget);
    bool enabled() => t.widget<PrimaryButton>(find.byType(PrimaryButton)).onTap != null;
    expect(enabled(), isFalse);

    await t.enterText(find.byType(TextField).at(0), 'Asha Rao');
    await settle(t);
    expect(enabled(), isFalse); // still no city
    await t.enterText(find.byType(TextField).at(1), 'Pun');
    await settle(t, 700);
    expect(find.text('Pune, Maharashtra, India'), findsOneWidget);
    await tapText(t, 'Pune, Maharashtra, India');
    expect(enabled(), isTrue);

    await tapText(t, 'Men');
    await tapText(t, 'Boho');
    await tapText(t, 'Tailored');
    await tapText(t, 'Continue');
    await settle(t, 800);

    final row = rig.backend.upserts.single;
    expect(row, containsPair('id', 'u1'));
    expect(row, containsPair('display_name', 'Asha Rao'));
    expect(row, containsPair('gender', 'men'));
    expect(row, containsPair('city', 'Pune'));
    expect(row, containsPair('lat', 18.52));
    expect(row, containsPair('lon', 73.85));
    expect(row, containsPair('timezone', 'Asia/Kolkata'));
    expect(row, containsPair('style_identity', 'Boho'));
    expect(row, containsPair('fit_preference', 'Tailored'));
    expect(find.text('Welcome to StyleVault'), findsNothing);
    expect(find.text('Explore by Collection'), findsOneWidget); // into the app
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('onboarding: unknown city shows a helpful message', (t) async {
    await pumpApp(t, profile: false, cities: const []);
    await t.enterText(find.byType(TextField).at(1), 'Zzzzz');
    await settle(t, 700);
    expect(find.textContaining('No city found'), findsOneWidget);
  });

  testWidgets('a failed profile load (offline, new phone) offers Try again instead of a wrong sign-up form', (t) async {
    await pumpApp(t, profileError: Exception('offline'));
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Welcome to StyleVault'), findsNothing);
  });

  testWidgets('the app shows the signed-in person\'s name and city, never anyone else\'s; dress/ethnic filters work', (t) async {
    await pumpApp(t);
    expect(find.textContaining('Your wardrobe is mostly'), findsOneWidget);
    expect(find.text('Explore by Collection'), findsOneWidget);
    await tapText(t, 'Styling');
    expect(find.textContaining('Asha'), findsWidgets);
    expect(find.textContaining('Pune'), findsWidgets);
    expect(find.textContaining('Krishna'), findsNothing);
    expect(find.textContaining('Dehradun'), findsNothing);
    await tapText(t, 'My Closet');
    await t.drag(find.text('All (11)'), const Offset(-2000, 0)); // the category chips scroll sideways
    await settle(t);
    await tapText(t, 'Dresses');
    expect(find.text('Red Wrap Dress'), findsOneWidget);
    expect(find.text('Olive Shirt'), findsNothing);
    await t.drag(find.text('Dresses').first, const Offset(-2000, 0));
    await settle(t);
    await tapText(t, 'Ethnic');
    expect(find.text('Maroon Kurta Set'), findsOneWidget);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('walk through every screen: styling, generator, result, try-on, planner, insights, stylist chat, add sheet', (t) async {
    final rig = await pumpApp(t);
    rig.backend.ai = (body) async {
      final items = (body['wardrobe'] as List).cast<Map>();
      String first(String cat) => items.firstWhere((e) => e['category'] == cat)['id'] as String;
      return {'ok': true, 'data': {'itemIds': [first('top'), first('bottom'), first('shoes')], 'occasion': 'Birthday', 'why': 'Great for the weather.', 'reply': 'Here is a birthday look!'}};
    };

    await tapText(t, 'Styling');
    expect(find.text("Your Today's Look"), findsOneWidget);
    await tapText(t, 'Try another');
    await tapText(t, 'I wore this');
    await tapText(t, 'Create an Outfit');
    await tapText(t, 'Generate Outfit');
    expect(find.text('Outfit Result'), findsOneWidget);
    await tapText(t, 'Try Another');
    await tapText(t, 'Mark as worn today');
    await pop(t);
    await pop(t);
    await tapText(t, 'Try-On');
    await tapText(t, 'Apply Outfit');
    await pop(t);
    await tapText(t, 'Party'); // occasion card
    expect(find.text('Outfit Result'), findsOneWidget);
    await pop(t);

    await tapText(t, 'Planner');
    expect(find.text('Weekly Outfit Planner'), findsOneWidget);
    await tapText(t, 'Insights');
    await tapText(t, 'Boho'); // style identity chip → saved to the profile in the cloud
    expect(rig.backend.upserts.last, containsPair('style_identity', 'Boho'));
    await tapText(t, 'Wardrobe Insights');

    await tapText(t, 'AI Stylist');
    await t.enterText(find.byType(TextField), 'hi');
    await t.tap(find.byIcon(Icons.arrow_forward));
    await settle(t);
    expect(find.textContaining('Hi Asha!'), findsWidgets);
    expect(rig.backend.aiBodies.where((b) => b['action'] == 'stylist_chat'), isEmpty); // a greeting never spends an AI call
    await t.enterText(find.byType(TextField), 'what should I wear for a birthday party?');
    await t.tap(find.byIcon(Icons.arrow_forward));
    await settle(t, 900);
    expect(find.text('Here is a birthday look!'), findsOneWidget);
    expect(find.text('From My Wardrobe'), findsOneWidget);
    final chat = rig.backend.aiBodies.lastWhere((b) => b['action'] == 'stylist_chat');
    expect((chat['profile'] as Map)['name'], 'Asha Rao');
    expect((chat['profile'] as Map)['city'], 'Pune');
    await t.tap(find.text('Another option'));
    await settle(t, 900);
    expect(rig.backend.aiBodies.where((b) => b['action'] == 'stylist_chat').length, 2);

    await tapText(t, 'Closet');
    await t.tap(find.byKey(const Key('add-fab')));
    await settle(t);
    expect(find.text('AI Scan'), findsOneWidget);
    await pop(t);
    await tapText(t, 'Navy Polo'); // opens the edit screen for an item without a photo
    expect(find.text('Edit Clothing'), findsOneWidget);
    expect(find.text('Edit anything'), findsOneWidget);
    await pop(t);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('settings: shows email + plan, logs out, and "Delete Account & All Data" needs typing DELETE and really deletes', (t) async {
    final rig = await pumpApp(t);
    await t.tap(find.byIcon(Icons.settings_outlined));
    await settle(t);
    expect(t.widget<Text>(find.byKey(const Key('account-email'))).data, 'asha@x.com');
    expect(t.widget<Text>(find.byKey(const Key('plan-label'))).data, 'Pro Trial — 29 days left');
    expect(find.textContaining('API key'), findsNothing); // no AI key box any more
    expect(find.textContaining('Gemini'), findsNothing);

    // delete: cancel first, then type the word, then confirm
    await tapText(t, 'Delete Account & All Data');
    expect(find.text('Delete account & all data?'), findsOneWidget);
    bool deleteEnabled() => t.widget<TextButton>(find.widgetWithText(TextButton, 'Delete everything')).onPressed != null;
    expect(deleteEnabled(), isFalse);
    await tapText(t, 'Cancel');
    expect(rig.backend.deleted, isFalse);

    rig.backend.deleteError = Exception('server down');
    await tapText(t, 'Delete Account & All Data');
    await t.enterText(find.byType(TextField).last, 'delete');
    await settle(t);
    expect(deleteEnabled(), isTrue);
    await tapText(t, 'Delete everything');
    await settle(t, 800);
    expect(find.textContaining('Could not delete your account'), findsOneWidget);
    expect(rig.session.ended, 0); // nothing was wiped locally because the server refused

    rig.backend.deleteError = null;
    await tapText(t, 'Delete Account & All Data');
    await t.enterText(find.byType(TextField).last, 'DELETE');
    await settle(t);
    await tapText(t, 'Delete everything');
    await settle(t, 800);
    expect(rig.backend.deleted, isTrue);
    expect(rig.session.ended, 1);
    expect(find.text('Continue with Google'), findsOneWidget); // back at the login screen
  });

  testWidgets('settings: Log out ends the session and returns to the login screen', (t) async {
    final rig = await pumpApp(t);
    await t.tap(find.byIcon(Icons.settings_outlined));
    await settle(t);
    await tapText(t, 'Log out');
    await settle(t, 800);
    expect(rig.session.ended, 1);
    expect(find.text('Continue with Google'), findsOneWidget);
  });
}
