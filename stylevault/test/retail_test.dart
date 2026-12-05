import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:math';
import 'package:stylevault/backend/retail.dart';
import 'package:stylevault/services/engagement.dart';

void main() {
  test('showroom: active pieces only, chosen tone first, then the occasion', () {
    const a = ShopPiece(id: 'a', title: 'Yellow set', tone: 'yellow');
    const b = ShopPiece(id: 'b', title: 'Rose jhumka', tone: 'rose');
    const c = ShopPiece(id: 'c', title: 'Antique wedding set', tone: 'antique', occasions: ['Wedding']);
    const off = ShopPiece(id: 'x', title: 'Hidden', tone: 'rose', isActive: false);
    expect(showroomMatches([a, b, c, off], tone: 'rose', occasion: 'Wedding').map((p) => p.id), ['b', 'c', 'a']);
    expect(const ShopPiece(id: 'p', title: 't', priceMin: 900, priceMax: 1500).price, '₹900 – ₹1500');
    expect(const ShopPiece(id: 'p', title: 't', priceMin: 900).price, '₹900+');
  });

  test('complete the look: curated links win; otherwise every https store template becomes an encoded search', () {
    final tags = {'amazon': 'https://www.amazon.in/s?k={q}&tag=srk-21', 'myntra': 'https://www.myntra.com/{q}', 'bad': 'http://evil/{q}', 'nq': 'https://x.com/'};
    final auto = completeTheLook('shoes', 'ethnic mojari juttis', const [], tags);
    expect(auto.map((l) => l.url), ['https://www.amazon.in/s?k=ethnic+mojari+juttis&tag=srk-21', 'https://www.myntra.com/ethnic+mojari+juttis']);
    expect(auto.first.store, 'Amazon');
    const pick = AffLink(category: 'shoes', keyword: 'mojari', store: 'Meesho', title: 'Gold mojari', url: 'https://meesho.com/x');
    const other = AffLink(category: 'shoes', keyword: 'sneaker', title: 'Sneaker', url: 'https://a.com');
    expect(completeTheLook('shoes', 'ethnic mojari juttis', const [pick, other], tags), [pick]);
  });

  test('festival card: nearest upcoming festival within 45 days; past or far ones are ignored', () {
    final fests = [{'name': 'Diwali', 'date': '2026-11-08'}, {'name': 'Lohri', 'date': '2027-01-13'}, {'name': 'Christmas', 'date': '2026-12-25'}, {'name': 'Holi', 'date': '2027-03-22'}, 'junk'];
    expect(nextFestival(fests, DateTime(2026, 12, 4))?.$1, 'Christmas');
    expect(nextFestival(fests, DateTime(2027, 2, 1)), isNull);
    expect(nextFestival(null, DateTime(2026, 12, 4)), isNull);
  });

  test('WhatsApp links and update check', () {
    expect(whatsappUrl('98765 43210', 'Hi there'), 'https://wa.me/919876543210?text=Hi%20there');
    expect(whatsappUrl('', 'x'), '');
    final cfg = {'latest_version': '40', 'apk_download_url': 'https://github.com/x.apk', 'force_update': true};
    expect(updateNeeded(cfg, build: 39), (true, true));
    expect(updateNeeded(cfg, build: 40), (false, false));
    expect(updateNeeded(cfg, build: 0), (false, false)); // local/dev builds never nag
    expect(updateNeeded({...cfg, 'apk_download_url': ''}, build: 1), (false, false));
  });

  test('review prompt: at most once per 24h, ~50% on navigation, never again after Rate Now; comeback after 2+ days', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var now = DateTime(2026, 12, 4, 10);
    final p = ReviewPrompter(prefs, now: () => now, random: Random(1));
    expect(p.markOpened(), isFalse); // first ever open
    expect(p.shouldAsk(ReviewTrigger.aiLook), isTrue);
    p.asked(); // "Later"
    now = now.add(const Duration(hours: 23));
    expect(p.shouldAsk(ReviewTrigger.savedLook), isFalse);
    now = now.add(const Duration(hours: 2));
    expect(p.shouldAsk(ReviewTrigger.savedLook), isTrue);
    final nav = [for (var i = 0; i < 200; i++) p.shouldAsk(ReviewTrigger.navigation)].where((b) => b).length;
    expect(nav, inInclusiveRange(70, 130));
    now = now.add(const Duration(days: 3));
    expect(p.markOpened(), isTrue);
    p.rated();
    expect(p.shouldAsk(ReviewTrigger.comeback), isFalse);
  });

  test('chat shopping ideas: a curated link by keyword wins, otherwise Meesho, Amazon, Myntra searches with the affiliate tags', () {
    const tpl = {'amazon': 'https://www.amazon.in/s?k={q}&tag=srk-21', 'myntra': 'https://www.myntra.com/{q}', 'meesho': 'https://www.meesho.com/search?q={q}', 'bad': 'http://x/{q}'};
    final generated = linksForRec('Golden Block Heels', 'golden block heels', const [], tpl);
    expect(generated.map((l) => l.store), ['Meesho', 'Amazon', 'Myntra']);
    expect(generated[1].url, 'https://www.amazon.in/s?k=golden+block+heels&tag=srk-21');
    const curated = [AffLink(keyword: 'heels', store: 'Amazon', title: 'Gold Heels', url: 'https://amzn.to/x')];
    expect(linksForRec('Golden Block Heels', 'golden block heels', curated, tpl).single.url, 'https://amzn.to/x');
    expect(linksForRec('Potli Bag', 'potli bag', curated, const {}), isEmpty);
    // stores added later in app_config show up with no app change; invalid templates are skipped
    final later = linksForRec('Golden Heels', 'golden heels', const [], {...tpl, 'ajio': 'https://www.ajio.com/search/?text={q}', 'flipkart': 'https://www.flipkart.com/search?q={q}', 'bad2': 'https://x.com/nope', 'num': 5});
    expect(later.map((l) => l.store), ['Meesho', 'Amazon', 'Myntra', 'Ajio', 'Flipkart']);
    expect(later.last.url, 'https://www.flipkart.com/search?q=golden+heels');
  });

  test('showroom: the stylist\'s jewellery tags lift matching pieces to the top', () {
    const all = [ShopPiece(id: 'a', title: 'Plain Chain', tone: 'rose'), ShopPiece(id: 'b', title: 'Antique Jhumka Earrings', tone: 'antique', category: 'earrings')];
    expect(showroomMatches(all, tone: 'rose', tags: ['jhumka']).first.id, 'b');
  });

  test('reference photos: longest keyword in the idea wins; a photo for another slot is skipped', () {
    const refs = [
      StyleRef(id: 'a', keyword: 'heels', category: 'footwear', imagePath: 'ref/a.jpg'),
      StyleRef(id: 'b', keyword: 'Block Heels', category: 'footwear', imagePath: 'ref/b.jpg'),
      StyleRef(id: 'c', keyword: 'potli', category: 'bag', imagePath: 'ref/c.jpg'),
      StyleRef(id: 'd', keyword: 'gold', imagePath: 'ref/d.jpg'),
    ];
    expect(refFor(refs, 'footwear', 'Golden block heels')?.id, 'b');
    expect(refFor(refs, 'footwear', 'Gold potli')?.id, 'd'); // potli photo is a bag; "gold" works for any slot
    expect(refFor(refs, 'bag', 'Gold potli bag')?.id, 'c');
    expect(refFor(refs, 'top', 'Linen shirt'), isNull);
    expect(refFor(const [], 'top', 'Shirt'), isNull);
  });

  test('showroom by customer: a man never sees women-only pieces, own-gender pieces come first, "other" sees all', () {
    const chain = ShopPiece(id: 'c', title: 'Gold Chain', category: 'chain', forGender: 'men');
    const jhumka = ShopPiece(id: 'j', title: 'Jhumka', category: 'earrings', forGender: 'women');
    const ring = ShopPiece(id: 'r', title: 'Plain Ring', category: 'ring');
    expect(showroomMatches([jhumka, ring, chain], gender: 'men').map((p) => p.id), ['c', 'r']);
    expect(showroomMatches([chain, ring, jhumka], gender: 'women').map((p) => p.id), ['j', 'r']);
    expect(showroomMatches([chain, ring, jhumka], gender: 'other').length, 3);
    expect(ShopPiece.fromRow({'id': 'x', 'for_gender': 'men'}).forGender, 'men');
    expect(ShopPiece.fromRow({'id': 'x'}).toRow()['for_gender'], 'all');
  });

  test('shopFilter: gender includes "everyone", price ranges skip unpriced, sorts put "price on request" last', () {
    final ps = [
      ShopPiece(id: 'a', title: 'A', forGender: 'men', priceMin: 900, createdAt: DateTime(2026, 1, 1)),
      ShopPiece(id: 'b', title: 'B', forGender: 'women', priceMin: 300, isFeatured: true, createdAt: DateTime(2026, 2, 1)),
      ShopPiece(id: 'c', title: 'C', createdAt: DateTime(2026, 3, 1)),
      const ShopPiece(id: 'd', title: 'D', priceMin: 100, isActive: false),
    ];
    List<String> ids(List<ShopPiece> l) => [for (final p in l) p.id];
    expect(ids(shopFilter(ps)), ['c', 'b', 'a']);
    expect(ids(shopFilter(ps, forGender: 'men')), ['c', 'a']);
    expect(ids(shopFilter(ps, sort: ShopSort.priceLow)), ['b', 'a', 'c']);
    expect(ids(shopFilter(ps, sort: ShopSort.priceHigh)), ['a', 'b', 'c']);
    expect(ids(shopFilter(ps, sort: ShopSort.featured)), ['b', 'c', 'a']);
    expect(ids(shopFilter(ps, price: (500, 1000))), ['a']);
    expect(ids(shopFilter(ps, onlyIds: {'a'})), ['a']);
    expect(isNewPiece(ShopPiece(id: 'x', title: 'x', createdAt: DateTime(2026, 3, 1)), DateTime(2026, 3, 10)), isTrue);
    expect(isNewPiece(ShopPiece(id: 'x', title: 'x', createdAt: DateTime(2026, 1, 1)), DateTime(2026, 3, 10)), isFalse);
  });
}
