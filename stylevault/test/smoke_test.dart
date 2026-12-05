import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stylevault/backend/backend.dart';
import 'package:stylevault/backend/retail.dart';
import 'package:stylevault/data/db.dart';
import 'package:stylevault/data/models.dart';
import 'package:stylevault/data/session.dart';
import 'package:stylevault/data/sync.dart';
import 'package:stylevault/engine/outfit_engine.dart';
import 'package:stylevault/main.dart';
import 'package:stylevault/screens/gate.dart';
import 'package:stylevault/screens/onboarding.dart';
import 'package:stylevault/screens/stylist.dart';
import 'package:stylevault/services/geocode.dart';
import 'package:stylevault/services/weather.dart';
import 'package:stylevault/widgets/common.dart';
import 'package:stylevault/widgets/garment.dart';
import 'package:stylevault/screens/shop.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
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
  final FakeRetail retail;
  Rig(this.auth, this.backend, this.session, this.retail);
}

final asha = {'id': 'u1', 'display_name': 'Asha Rao', 'gender': 'women', 'city': 'Pune', 'lat': 18.52, 'lon': 73.85, 'timezone': 'Asia/Kolkata', 'style_identity': 'Casual Chic', 'fit_preference': 'Relaxed',
  'phone': '919876543210', 'referral_code': 'K7M2QX', 'active_until': DateTime.now().add(const Duration(days: 20, hours: 2)).toIso8601String(), 'is_owner': false, 'activated_once': true};

Future<Rig> pumpApp(WidgetTester t, {bool signedIn = true, bool profile = true, List<Item>? wardrobe, bool configured = true, Object? profileError, List<GeoPlace>? cities,
    Map<String, dynamic> profileExtra = const {}, FakeRetail? retail, Future<Uint8List?> Function(bool)? picker, int? tab = Tabs.closet}) async {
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
  final backend = FakeBackend()..profileRow = profile ? {...asha, ...profileExtra} : null..profileError = profileError;
  final shop = retail ?? FakeRetail();
  final session = FakeSession(auth);
  final items = wardrobe ?? sampleWardrobe();
  await t.pumpWidget(ProviderScope(retry: noRetry, overrides: [
    backendConfiguredProvider.overrideWithValue(configured),
    authApiProvider.overrideWithValue(auth), backendProvider.overrideWithValue(backend), sessionProvider.overrideWithValue(session),
    wardrobeProvider.overrideWith(() => _Wardrobe(items)), looksProvider.overrideWith(_Looks.new), planProvider.overrideWith(() => _Plan(items)),
    weatherProvider.overrideWith((_) async => Weather.fallback), syncProvider.overrideWith(NoSync.new),
    retailProvider.overrideWithValue(shop),
    if (picker != null) anchorPickerProvider.overrideWithValue(picker),
    if (tab != null) tabProvider.overrideWith(() => _Tab(tab)),
    citySearchProvider.overrideWithValue((q) async => cities ?? const [GeoPlace('Pune', 'Maharashtra', 'India', 18.52, 73.85, 'Asia/Kolkata')]),
  ], child: const StyleVaultApp()));
  await settle(t);
  return Rig(auth, backend, session, shop);
}

class _Tab extends TabIndex {
  final int start;
  _Tab(this.start);
  @override
  int build() => start;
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

  testWidgets('signed out: mobile + PIN login validates, shows server errors, signs up with a name; (Google sign-in is gone)', (t) async {
    final rig = await pumpApp(t, signedIn: false, profile: false);
    expect(find.text('Continue with Google'), findsNothing);

    await tapText(t, 'Log in');
    expect(find.text('Enter your 10-digit mobile number'), findsOneWidget);
    await t.enterText(find.byKey(const Key('phone')), '98765 43210');
    await t.enterText(find.byKey(const Key('pin')), '12');
    await tapText(t, 'Log in');
    expect(find.text('PIN must be 4 digits'), findsOneWidget);
    await t.enterText(find.byKey(const Key('pin')), '0000');
    await tapText(t, 'Log in');
    expect(find.text('Wrong PIN. 4 tries left.'), findsOneWidget);
    expect(rig.auth.calls, ['login:9876543210:']);

    await tapText(t, 'New here? Create an account');
    await t.enterText(find.byType(TextField).first, 'Asha Rao');
    await t.enterText(find.byKey(const Key('pin')), '2580');
    await t.enterText(find.byKey(const Key('pin2')), '2581');
    await tapText(t, 'Create account');
    expect(find.text('The two PINs do not match'), findsOneWidget);
    await t.enterText(find.byKey(const Key('pin2')), '2580');
    await tapText(t, 'Create account');
    expect(rig.auth.calls.last, 'signup:9876543210:Asha Rao');
    expect(find.text('Welcome to StyleVault'), findsOneWidget); // signed in, onboarding next
    await rig.auth.signOut();
    await settle(t);
    expect(find.text('New here? Create an account'), findsOneWidget); // back at the login screen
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
      if (body['action'] == 'stylist_chat') {
        return {'ok': true, 'data': {'reply_text': 'Here is a birthday look!', 'matched_closet_ids': [first('top'), first('shoes')], 'jewellery_style_tags': [], 'recommended_tone': '',
            'shopping_recommendations': [{'item_title': 'Golden Block Heels', 'reason': 'Dresses it up', 'search_query': 'golden block heels'}]}};
      }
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
    expect(find.text('From Your Closet'), findsOneWidget);
    expect(find.text('Shop Suggested Items'), findsOneWidget);
    expect(find.text('Golden Block Heels'), findsOneWidget);
    final chat = rig.backend.aiBodies.lastWhere((b) => b['action'] == 'stylist_chat');
    expect((chat['profile'] as Map)['name'], 'Asha Rao');
    expect((chat['profile'] as Map)['city'], 'Pune');
    await t.tap(find.text('Show different style'));
    await settle(t, 900);
    expect(rig.backend.aiBodies.where((b) => b['action'] == 'stylist_chat').length, 2);

    await tapText(t, 'Closet');
    await t.tap(find.byKey(const Key('add-fab')));
    await settle(t);
    expect(find.text('AI Scan'), findsOneWidget);
    await pop(t);
    await tapText(t, 'Navy Polo'); // opens the edit screen for an item without a photo
    expect(find.text('Edit Clothing'), findsOneWidget);
    expect(find.text('Review & Edit Tags'), findsOneWidget);
    await pop(t);
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('settings: shows phone + pass, logs out, and "Delete Account & All Data" needs typing DELETE and really deletes', (t) async {
    final rig = await pumpApp(t);
    await t.tap(find.byIcon(Icons.settings_outlined));
    await settle(t);
    expect(t.widget<Text>(find.byKey(const Key('account-email'))).data, '+919876543210');
    expect(t.widget<Text>(find.byKey(const Key('plan-label'))).data, 'AI Stylist pass — 21 days left');
    expect(find.textContaining('K7M2QX'), findsOneWidget);
    expect(find.byKey(const Key('owner-panel')), findsNothing); // customers never see the owner panel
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
    expect(find.text('New here? Create an account'), findsOneWidget); // back at the login screen
  });

  testWidgets('settings: Log out ends the session and returns to the login screen', (t) async {
    final rig = await pumpApp(t);
    await t.tap(find.byIcon(Icons.settings_outlined));
    await settle(t);
    await tapText(t, 'Log out');
    await settle(t, 800);
    expect(rig.session.ended, 1);
    expect(find.text('New here? Create an account'), findsOneWidget);
  });

  testWidgets('expired pass: the stylist shows "paused", a 6-digit code + friend referral unlocks it', (t) async {
    final rig = await pumpApp(t, profileExtra: {'active_until': DateTime.now().subtract(const Duration(days: 1)).toIso8601String(), 'activated_once': false});
    await tapText(t, 'AI Stylist');
    expect(find.byKey(const Key('paused-banner')), findsOneWidget);
    await t.tap(find.byKey(const Key('paused-banner')));
    await settle(t);
    expect(find.textContaining('Visit Shri Radha Krishna Jewellers (6 Netaji Street, Tilak Road)'), findsOneWidget);

    await t.enterText(find.byKey(const Key('unlock-code')), '12345');
    await tapText(t, 'Unlock');
    expect(find.text('Enter the 6-digit code from your bill'), findsOneWidget);
    await t.enterText(find.byKey(const Key('unlock-code')), '111111');
    await tapText(t, 'Unlock');
    expect(find.text('This code is not valid or was already used.'), findsOneWidget);

    final until = DateTime.now().add(const Duration(days: 37));
    rig.retail.onRedeem = (code, ref) {
      rig.backend.profileRow = {...rig.backend.profileRow!, 'active_until': until.toIso8601String(), 'activated_once': true};
      return {'ok': true, 'active_until': until.toIso8601String(), 'referral_applied': ref.isNotEmpty};
    };
    await t.enterText(find.byKey(const Key('unlock-code')), '482910');
    await t.enterText(find.byKey(const Key('referral')), 'AB12CD');
    await tapText(t, 'Unlock', ms: 900);
    expect(rig.retail.redeemed.last, ('482910', 'AB12CD'));
    expect(find.byKey(const Key('pass-done')), findsOneWidget);
    expect(find.textContaining("friend's bonus days"), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('pass-status'))).data, 'Active — 37 days left');
    await pop(t);
    expect(find.byKey(const Key('paused-banner')), findsNothing);
  });

  testWidgets('Shop is the landing tab: filters, sort, wishlist, detail page and Buy at Shop records the lead', (t) async {
    final shop = FakeRetail()..pieces.addAll([
      ShopPiece(id: 'm1', title: 'Rope Chain', category: 'chain', forGender: 'men', priceMin: 900, createdAt: DateTime(2026, 1, 1)),
      ShopPiece(id: 'w1', title: 'Kundan Necklace', category: 'necklace', forGender: 'women', priceMin: 1500, isFeatured: true, createdAt: DateTime(2026, 2, 1)),
      ShopPiece(id: 'a1', title: 'Temple Ring', category: 'ring', brand: 'Neeraj Jewellers', createdAt: DateTime(2026, 3, 1)),
    ]);
    await pumpApp(t, retail: shop, tab: null);
    expect(find.text('Shri Radha Krishna Jewellers'), findsWidgets);
    expect(find.text('Kundan Necklace'), findsOneWidget); // asha is a woman: women + everyone pieces
    expect(find.text('Temple Ring'), findsOneWidget);
    expect(find.text('Rope Chain'), findsNothing);
    expect(find.text('Price on request'), findsOneWidget);
    expect(find.text(expiredHint), findsNothing);

    await tapText(t, 'Men');
    expect(find.text('Rope Chain'), findsOneWidget);
    expect(find.text('Kundan Necklace'), findsNothing);
    await tapText(t, 'All');
    await t.enterText(find.byKey(const Key('shop-search')), 'temple');
    await settle(t);
    expect(find.text('Rope Chain'), findsNothing);
    expect(find.text('Temple Ring'), findsOneWidget);
    await t.enterText(find.byKey(const Key('shop-search')), '');
    await settle(t);

    await t.tap(find.byTooltip('Save').first);
    await settle(t);
    expect(find.text('Saved (1)'), findsOneWidget);

    await tapText(t, 'Temple Ring');
    expect(find.text('Made for'), findsOneWidget);
    expect(find.text('Complete the Look'), findsOneWidget);
    await t.tap(find.text('Buy at Shop').first);
    await settle(t);
    expect(shop.holds, ['a1']);
    await pop(t);
    expect(find.text('Recently Viewed'), findsOneWidget);
  });

  testWidgets('expired pass: Shop still works with the code hint, and "Browse Shop" in the stylist goes to the Shop', (t) async {
    final shop = FakeRetail()..pieces.add(const ShopPiece(id: 'w1', title: 'Kundan Necklace', priceMin: 1500));
    await pumpApp(t, retail: shop, tab: null, profileExtra: {'active_until': DateTime.now().subtract(const Duration(days: 1)).toIso8601String()});
    expect(find.text('Kundan Necklace'), findsOneWidget);
    expect(find.text(expiredHint), findsOneWidget);
    await tapText(t, 'AI Stylist');
    expect(find.text('Your 30-day AI Stylist pass has ended'), findsOneWidget);
    await t.tap(find.byKey(const Key('paused-shop')));
    await settle(t);
    expect(find.text('Kundan Necklace'), findsOneWidget);
  });

  testWidgets('a pass ending in 2 days shows a reminder that leads to the Shop', (t) async {
    await pumpApp(t, profileExtra: {'active_until': DateTime.now().add(const Duration(days: 2)).toIso8601String()});
    await tapText(t, 'AI Stylist');
    expect(find.byKey(const Key('expiring-banner')), findsOneWidget);
    await t.tap(find.byKey(const Key('expiring-banner')));
    await settle(t);
    expect(find.text('1-Gram Gold-Plated Jewellery'), findsOneWidget);
  });

  testWidgets('shop owner: hidden panel makes codes, adds catalogue pieces and lists 24h holds', (t) async {
    final rig = await pumpApp(t, profileExtra: {'is_owner': true});
    await t.tap(find.byIcon(Icons.settings_outlined));
    await settle(t);
    await t.tap(find.byKey(const Key('owner-panel')));
    await settle(t);
    await tapText(t, 'Generate 30-day code');
    expect(t.widget<Text>(find.byKey(const Key('new-code'))).data, '482910');

    await tapText(t, 'Catalogue');
    await tapText(t, 'Add piece');
    await t.enterText(find.byType(TextField).first, 'Kundan Bridal Set');
    await t.drag(find.byType(ListView).last, const Offset(0, -2000));
    await settle(t);
    await tapText(t, '"50% Retail Exchange" badge');
    await tapText(t, 'Save');
    final saved = rig.retail.saved.single;
    expect([saved.title, saved.brand, saved.exchangeBadge, saved.isActive], ['Kundan Bridal Set', 'Shri Radha Krishna Jewellers', true, true]);

    rig.retail.refs.add(const StyleRef(id: 'r0', keyword: 'block heels', category: 'footwear', imagePath: 'ref/a.jpg'));
    await tapText(t, 'Photos');
    expect(find.text('block heels'), findsOneWidget);
    await t.tap(find.byTooltip('Delete photo'));
    await settle(t);
    expect(rig.retail.refs, isEmpty);
    expect(find.text('block heels'), findsNothing);

    await tapText(t, 'Links');
    await tapText(t, 'Add link');
    await t.enterText(find.byType(TextField).at(0), 'https://amzn.to/abc');
    await t.enterText(find.byType(TextField).at(1), 'block heels');
    await tapText(t, 'Save link');
    final link = rig.retail.allLinks.single;
    expect([link.url, link.keyword, link.store, link.title, link.isActive], ['https://amzn.to/abc', 'block heels', 'Amazon', 'block heels', true]);
    expect(find.textContaining('for "block heels"'), findsOneWidget);
    await t.tap(find.byTooltip('Delete link'));
    await settle(t);
    expect(rig.retail.allLinks, isEmpty);

    await tapText(t, 'Leads');
    expect(find.text('Asha · Kundan Set'), findsOneWidget);
    expect(find.textContaining('+919876543210'), findsOneWidget);
  });

  Map<String, dynamic> chatAnswer(Map body, {List<String> cats = const ['ethnic', 'shoes']}) {
    final items = (body['wardrobe'] as List).cast<Map>();
    return {'ok': true, 'data': {
      'reply_text': 'Maroon glows with rose gold.',
      'matched_closet_ids': [for (final c in cats) items.firstWhere((e) => e['category'] == c)['id']],
      'jewellery_style_tags': ['kundan'], 'recommended_tone': 'Rose Gold',
      'shopping_recommendations': [{'item_title': 'Maroon Velvet Clutch', 'category': 'bag', 'color': 'maroon', 'reason': 'Lifts the saree', 'search_query': 'maroon velvet clutch'}],
    }};
  }

  testWidgets('chat answer: closet cards, showroom with Hold + Choose this, shop links, Look Builder slots and Reset', (t) async {
    final shop = FakeRetail()
      ..pieces.add(const ShopPiece(id: 'j1', title: 'Rose Kundan Set', tone: 'rose', exchangeBadge: true, priceMin: 1200, priceMax: 1800, occasions: ['Wedding']))
      ..cfg = {'affiliate_tags': {'amazon': 'https://www.amazon.in/s?k={q}&tag=srk-21', 'meesho': 'https://www.meesho.com/search?q={q}'}};
    final rig = await pumpApp(t, retail: shop);
    rig.backend.ai = (body) async => chatAnswer(body);
    await tapText(t, 'AI Stylist');
    expect(find.byKey(const Key('look-builder')), findsNothing);
    await tapText(t, 'Rose Gold');
    await tapText(t, 'Wedding', ms: 1200);
    final body = rig.backend.aiBodies.last;
    expect(body['action'], 'stylist_chat');
    expect(body['tone'], 'rose');
    expect(body['message'], contains('Wedding'));
    expect(find.text('Maroon glows with rose gold.'), findsOneWidget);
    expect(find.text('From Your Closet'), findsOneWidget);
    expect(find.text('Explore Finishing Touches — Our Showroom'), findsOneWidget);
    expect(find.text('Shop Suggested Items'), findsOneWidget);
    expect(find.text('Under ₹500', skipOffstage: false), findsOneWidget); // quick refinement chips
    expect(find.text('Heavy Bridal Look', skipOffstage: false), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('look-count'))).data, 'Your look · 2 picked'); // closet matches fill Top and Footwear

    final showroom = find.byKey(const Key('showroom'));
    await t.ensureVisible(showroom);
    expect(find.text('50% Retail Exchange'), findsOneWidget);
    await t.tap(find.descendant(of: showroom, matching: find.text('Buy at Shop')));
    await settle(t);
    expect(shop.holds, ['j1']);
    await t.tap(find.descendant(of: showroom, matching: find.text('Choose this')));
    await settle(t);
    expect(t.widget<Text>(find.byKey(const Key('look-count'))).data, 'Your look · 3 picked');

    await t.ensureVisible(find.text('Buy Now'));
    await t.tap(find.text('Buy Now'));
    await settle(t);
    expect(find.text('Meesho'), findsOneWidget); // Meesho first, then Amazon (with the affiliate tag)
    expect(find.text('Amazon'), findsOneWidget);
    await t.tapAt(const Offset(10, 10));
    await settle(t);
    await t.tap(find.text('Choose this').last);
    await settle(t);
    expect(t.widget<Text>(find.byKey(const Key('look-count'))).data, 'Your look · 4 picked'); // the bag goes to Extra

    await tapText(t, 'Reset Look');
    expect(find.byKey(const Key('look-builder')), findsNothing);
  });

  testWidgets('no shoes in the closet: planner fills the week with outfits and "Add clothes" opens the closet', (t) async {
    sqfliteFfiInit(); // the planner keeps its week in a local database
    databaseFactory = databaseFactoryFfi;
    await pumpApp(t, wardrobe: sampleWardrobe().where((i) => i.cat != Cat.shoes).toList());
    await tapText(t, 'Planner');
    await settle(t);
    expect(find.text('Add clothes'), findsNothing);
    expect(find.text('Add shoes to generate outfits.'), findsNothing);
    await tapText(t, 'Regenerate Weekly Plan');
    await settle(t);
    expect(find.text('Add clothes'), findsNothing); // every day has an outfit
    await pop(t);
  });

  testWidgets('an empty closet still gets styling advice and things to buy (no "Add shoes" wall)', (t) async {
    final rig = await pumpApp(t, wardrobe: []);
    rig.backend.ai = (body) async => {'ok': true, 'data': {'reply_text': 'Wear a red lehenga with gold jewellery.', 'matched_closet_ids': [], 'jewellery_style_tags': [], 'recommended_tone': '',
        'shopping_recommendations': [{'item_title': 'Red Lehenga', 'reason': 'Festive classic', 'search_query': 'red lehenga'}]}};
    await tapText(t, 'AI Stylist');
    await t.enterText(find.byType(TextField), 'diwali party ke liye kya pehnu?');
    await t.tap(find.byIcon(Icons.arrow_forward));
    await settle(t, 900);
    final body = rig.backend.aiBodies.lastWhere((b) => b['action'] == 'stylist_chat');
    expect(body['wardrobe'], isEmpty);
    expect(find.text('Wear a red lehenga with gold jewellery.'), findsOneWidget);
    expect(find.text('Red Lehenga'), findsOneWidget);
    expect(find.text('From Your Closet'), findsNothing);
    expect(find.textContaining('to generate outfits'), findsNothing);
  });

  testWidgets('a general question gets a plain answer: no showroom or shopping cards under it', (t) async {
    final rig = await pumpApp(t, wardrobe: []);
    rig.retail.pieces.add(const ShopPiece(id: 'p1', title: 'Gold Chain', category: 'chain'));
    rig.backend.ai = (body) async => {'ok': true, 'data': {'reply_text': 'Try a feel-good comedy tonight.', 'matched_closet_ids': [], 'jewellery_style_tags': [], 'recommended_tone': '', 'shopping_recommendations': []}};
    await tapText(t, 'AI Stylist');
    await t.enterText(find.byType(TextField), 'mujhe ek achhi movie suggest karo');
    await t.tap(find.byIcon(Icons.arrow_forward));
    await settle(t, 900);
    expect(find.text('Try a feel-good comedy tonight.'), findsOneWidget);
    expect(find.textContaining('Our Showroom'), findsNothing);
    expect(find.text('Shop Suggested Items'), findsNothing);
  });

  testWidgets('the + button attaches an anchor photo that is sent with the message and fills the Outfit slot', (t) async {
    final photo = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');
    final rig = await pumpApp(t, wardrobe: [], picker: (camera) async => camera ? null : photo);
    rig.backend.ai = (body) async => {'ok': true, 'data': {'reply_text': 'That kurta is lovely — add a dupatta.', 'matched_closet_ids': [], 'jewellery_style_tags': ['jhumka'], 'recommended_tone': 'Antique', 'anchor_slot': 'bottom', 'shopping_recommendations': []}};
    await tapText(t, 'AI Stylist');
    await t.tap(find.byKey(const Key('attach-btn')));
    await settle(t);
    await t.tap(find.text('Gallery'));
    await settle(t);
    expect(find.byKey(const Key('attach-preview')), findsOneWidget);
    await t.enterText(find.byType(TextField), 'what goes with this?');
    await t.tap(find.byIcon(Icons.arrow_forward));
    await settle(t, 900);
    final body = rig.backend.aiBodies.lastWhere((b) => b['action'] == 'stylist_chat');
    expect(body['image'], base64Encode(photo));
    expect(body['message'], 'what goes with this?');
    expect(find.byKey(const Key('attach-preview')), findsNothing);
    expect(find.text('That kurta is lovely — add a dupatta.'), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('look-count'))).data, 'Your look · 1 picked');
    expect(find.descendant(of: find.byKey(const Key('slot-bottom')), matching: find.byType(Image)), findsOneWidget); // the stylist said the photo shows a bottom
    expect(find.descendant(of: find.byKey(const Key('slot-top')), matching: find.byType(Image)), findsNothing);
  });

  testWidgets('several pieces can be chosen (chinos AND loafers), "Why this?" and a repeated question cost no extra AI call', (t) async {
    final rig = await pumpApp(t, wardrobe: []);
    rig.backend.ai = (body) async => {'ok': true, 'data': {'reply_text': 'Smart date look.', 'matched_closet_ids': [], 'jewellery_style_tags': [], 'recommended_tone': '',
        'shopping_recommendations': [
          {'item_title': 'Beige Chinos', 'category': 'bottom', 'color': 'beige', 'reason': 'Classic contrast', 'search_query': 'beige chinos men'},
          {'item_title': 'Brown Loafers', 'category': 'footwear', 'color': 'brown', 'reason': 'Dressy but easy', 'search_query': 'brown loafers men'},
        ]}};
    rig.retail.refs.add(const StyleRef(id: 'r1', keyword: 'chinos', category: 'bottom', imagePath: 'ref/c.jpg')); // photo can't load in tests -> drawn art fallback
    await tapText(t, 'AI Stylist');
    await t.enterText(find.byType(TextField), 'date ke liye kya pehnu');
    await t.tap(find.byIcon(Icons.arrow_forward));
    await settle(t, 900);
    expect(find.text('Similar style'), findsNWidgets(2));
    final cards = find.byKey(const Key('rec-cards'));
    await t.ensureVisible(cards);
    await t.tap(find.descendant(of: cards, matching: find.text('Choose this')).first);
    await settle(t);
    await t.tap(find.descendant(of: cards, matching: find.text('Choose this')).last);
    await settle(t);
    expect(t.widget<Text>(find.byKey(const Key('look-count'))).data, 'Your look · 2 picked'); // both stay picked
    await t.tap(find.byKey(const Key('slot-bottom'))); // tapping a filled slot clears just that one
    await settle(t);
    expect(t.widget<Text>(find.byKey(const Key('look-count'))).data, 'Your look · 1 picked');

    int chatCalls() => rig.backend.aiBodies.where((b) => b['action'] == 'stylist_chat').length;
    expect(chatCalls(), 1);
    await t.ensureVisible(find.text('Why this?', skipOffstage: false));
    await t.tap(find.text('Why this?', skipOffstage: false));
    await settle(t, 900);
    expect(find.textContaining('Classic contrast'), findsWidgets);
    expect(chatCalls(), 1); // answered from the reasons already on screen
    await t.enterText(find.byType(TextField), 'date ke liye kya pehnu');
    await t.tap(find.byIcon(Icons.arrow_forward));
    await settle(t, 900);
    expect(chatCalls(), 1); // same question, same closet: served from the phone
  });

  testWidgets('a clothing item with a photo file shows the real photo, not the drawn icon', (t) async {
    final dir = Directory.systemTemp.createTempSync('sv_photo');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/i1.jpg')..writeAsBytesSync(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='));
    final item = sampleWardrobe().first.copyWith(imageRel: 'u1/i1.jpg', imagePath: f.path);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: ItemTile(item, size: 120)))));
    expect(find.byType(Image), findsOneWidget);
    expect(find.byType(GarmentArt), findsNothing);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: ItemTile(sampleWardrobe().first, size: 120)))));
    expect(find.byType(GarmentArt), findsOneWidget); // no photo yet → drawn fallback
  });
}
