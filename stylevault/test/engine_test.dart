import 'dart:math';
import 'package:material_ui/material_ui.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:stylevault/data/models.dart';
import 'package:stylevault/engine/outfit_engine.dart';

var _n = 0;
Item mk(String name, String colour, Cat c, int hex, {DateTime? worn, int times = 0, bool hidden = false}) =>
    Item(name, colour, c, Color(hex), catIcon[c]!, id: '${++_n}', lastWorn: worn, timesWorn: times, hidden: hidden);

final day = DateTime(2026, 11, 27);
Request req(String occ, double t, [DateTime? d]) => Request(occ, temp: t, date: d ?? day);
OutfitEngine eng() => OutfitEngine(Random(1));

List<Item> closet() => [
      mk('Navy Shirt', 'Navy', Cat.top, 0xFF1F2F55), mk('Orange Shirt', 'Orange', Cat.top, 0xFFE67E22),
      mk('Beige Trousers', 'Beige', Cat.bottom, 0xFFD9C7A0), mk('Black Trousers', 'Black', Cat.bottom, 0xFF1B1B1B),
      mk('Brown Loafers', 'Brown', Cat.shoes, 0xFF6B4423), mk('Navy Blazer', 'Navy', Cat.outer, 0xFF1F2F55),
      mk('Gold Watch', 'Gold', Cat.accessory, 0xFFC9A24A),
    ];

void main() {
  group('filtering', () {
    test('no outer above 26C, outer required below 16C', () {
      expect(eng().rank(closet(), req('Office', 30)).every((o) => o.of(Cat.outer) == null), isTrue);
      expect(eng().rank(closet(), req('Office', 10)).every((o) => o.of(Cat.outer) != null), isTrue);
    });
    test('skips items worn in the last 3 days when alternatives exist', () {
      final w = closet()..[0] = mk('Navy Shirt', 'Navy', Cat.top, 0xFF1F2F55, worn: DateTime(2026, 11, 26));
      expect(eng().rank(w, req('Office', 22)).every((o) => o.of(Cat.top)!.name != 'Navy Shirt'), isTrue);
    });
  });

  group('scoring', () {
    test('classic pair beats clashing pair; scores within 0-100', () {
      final r = eng().rank(closet(), req('Office', 22));
      expect(r.first.of(Cat.top)!.name, 'Navy Shirt');
      expect(r.every((o) => o.score >= 0 && o.score <= 100), isTrue);
      expect(r.first.why, contains('Navy Shirt'));
    });
    test('fresher items score higher', () {
      final a = [mk('A Shirt', 'Navy', Cat.top, 0xFF1F2F55, times: 20), mk('B Shirt', 'Navy', Cat.top, 0xFF1F2F55),
        mk('Trousers', 'Beige', Cat.bottom, 0xFFD9C7A0), mk('Loafers', 'Brown', Cat.shoes, 0xFF6B4423)];
      expect(eng().rank(a, req('Office', 22)).first.of(Cat.top)!.name, 'B Shirt');
    });
  });

  group('week', () {
    List<Item> big() => [
          for (var i = 0; i < 7; i++) mk('Shirt $i', ['Navy', 'Olive', 'White', 'Burgundy', 'Cream', 'Black', 'Rust'][i], Cat.top, 0xFF336699 + i * 0x101),
          for (var i = 0; i < 4; i++) mk('Trousers $i', ['Beige', 'Black', 'Navy', 'Cream'][i], Cat.bottom, 0xFF808080),
          mk('Loafers', 'Brown', Cat.shoes, 0xFF6B4423), mk('Sneakers', 'White', Cat.shoes, 0xFFF4F1EA),
        ];
    List<DayInput> days([Map<int, Outfit> locked = const {}]) => [
          for (var i = 0; i < 7; i++) DayInput(day.add(Duration(days: i)), 'Office', 24, locked: locked[i]),
        ];

    test('no repeated top, bottoms at most twice', () {
      final plan = eng().week(big(), days());
      final tops = plan.map((o) => o!.of(Cat.top)!.name).toList();
      expect(tops.toSet().length, 7);
      final bc = <String, int>{};
      for (final o in plan) { bc.update(o!.of(Cat.bottom)!.name, (v) => v + 1, ifAbsent: () => 1); }
      expect(bc.values.every((v) => v <= 2), isTrue);
    });
    test('fewer tops than days still plans every day', () {
      final w = big().where((i) => i.cat != Cat.top || i.name.compareTo('Shirt 3') < 0).toList();
      expect(eng().week(w, days()).every((o) => o != null), isTrue);
    });
    test('locked days stay fixed and their top is not reused', () {
      final w = big();
      final first = eng().week(w, days());
      final plan = eng().week(w, days({2: first[2]!}));
      expect(identical(plan[2], first[2]), isTrue);
      expect(plan.where((o) => o!.of(Cat.top)!.name == first[2]!.of(Cat.top)!.name).length, 1);
    });
  });

  test('hidden items are never used; summary describes the mix', () {
    final w = closet()..[0] = closet()[0].copyWith(hidden: true);
    expect(eng().rank(w, req('Office', 22)).every((o) => o.of(Cat.top)!.name != 'Navy Shirt'), isTrue);
    expect(styleSummary(closet()), contains('navy'));
    expect(styleSummary([]), contains('Add your first'));
  });

  test('Try Another never repeats and ends when exhausted', () {
    final s = LookSession(eng(), eng().rank(closet(), req('Office', 22)));
    final seen = <Outfit>{s.first()!};
    Outfit? o;
    while ((o = s.next()) != null) { expect(seen.add(o!), isTrue); }
    expect(seen.length, s.ranked.length);
  });

  group('dresses and ethnic sets (one-piece outfits)', () {
    List<Item> womens() => [
          mk('Red Wrap Dress', 'Red', Cat.dress, 0xFFC0272D),
          mk('Maroon Kurta Set', 'Burgundy', Cat.ethnic, 0xFF6E1A28),
          mk('Black Heels', 'Black', Cat.shoes, 0xFF1B1B1B),
          mk('Gold Bangle', 'Gold', Cat.accessory, 0xFFC9A24A),
        ];

    test('a wardrobe of only a dress/ethnic set + shoes can produce outfits (no top or bottom needed)', () {
      final w = womens();
      expect(missingFor(w), isNull);
      final r = eng().rank(w, req('Party', 24));
      expect(r, isNotEmpty);
      for (final o in r) {
        expect(o.hasBase, isTrue);
        expect(o.of(Cat.top), isNull);
        expect(o.of(Cat.bottom), isNull);
        expect(o.items.where((i) => i.cat.onePiece).length, 1); // never a dress AND an ethnic set together
        expect(o.primary!.cat.onePiece, isTrue);
        expect(o.secondary, isNull);
      }
    });

    test('formality decides: a lehenga wins for a wedding, a sundress for a casual outing', () {
      final w = [
        mk('Silk Lehenga', 'Burgundy', Cat.ethnic, 0xFF6E1A28), mk('Cotton Sundress', 'Cream', Cat.dress, 0xFFE8DBBE),
        mk('Black Heels', 'Black', Cat.shoes, 0xFF1B1B1B),
      ];
      expect(eng().rank(w, req('Wedding', 24)).first.primary!.name, 'Silk Lehenga');
      expect(eng().rank(w, req('Casual Outing', 24)).first.primary!.name, 'Cotton Sundress');
    });

    test('top+bottom outfits and one-pieces compete in the same ranking', () {
      final w = [...closet(), ...womens()];
      final cats = eng().rank(w, req('Party', 24)).map((o) => o.primary!.cat).toSet();
      expect(cats, containsAll([Cat.top, Cat.dress, Cat.ethnic]));
    });

    test('missingFor explains exactly what is needed', () {
      expect(missingFor([]), contains('a top and bottom'));
      expect(missingFor([mk('Shirt', 'Navy', Cat.top, 0xFF1F2F55), mk('Shoes', 'Brown', Cat.shoes, 0xFF6B4423)]), contains('a bottom'));
      expect(missingFor([mk('Dress', 'Red', Cat.dress, 0xFFC0272D)]), isNull);
      expect(missingFor([mk('Dress', 'Red', Cat.dress, 0xFFC0272D, hidden: true), mk('Shoes', 'Brown', Cat.shoes, 0xFF6B4423)]), contains('dress'));
    });

    test('weekly plan works with one-pieces and the "no repeated top" rule covers dresses', () {
      final w = [
        for (var i = 0; i < 3; i++) mk('Dress $i', 'Navy', Cat.dress, 0xFF1F2F55),
        for (var i = 0; i < 4; i++) mk('Kurta Set $i', 'Burgundy', Cat.ethnic, 0xFF6E1A28),
        mk('Flats', 'Brown', Cat.shoes, 0xFF6B4423),
      ];
      final plan = eng().week(w, [for (var i = 0; i < 7; i++) DayInput(day.add(Duration(days: i)), 'Casual', 24)]);
      expect(plan.every((o) => o != null && o.hasBase), isTrue);
      expect(plan.map((o) => o!.primary!.name).toSet().length, 7);
    });

    test('evaluate() scores a one-piece outfit chosen elsewhere (e.g. by the AI)', () {
      final w = womens();
      final o = eng().evaluate([w[0], w[2]], req('Party', 24), why: 'because');
      expect((o.why, o.items.length), ('because', 2));
      expect(o.score, inInclusiveRange(0, 100));
    });
  });

  test('shoes are optional: no shoes still gives outfits, shoes are used whenever the closet has some', () {
    final noShoes = closet().where((i) => i.cat != Cat.shoes).toList();
    expect(missingFor(noShoes), isNull);
    final outs = eng().rank(noShoes, req('Casual Outing', 24));
    expect(outs, isNotEmpty);
    expect(outs.every((o) => o.of(Cat.shoes) == null && o.hasBase), isTrue);
    expect(eng().rank(closet(), req('Casual Outing', 24)).every((o) => o.of(Cat.shoes) != null), isTrue);
    expect(missingFor(closet().where((i) => i.cat == Cat.shoes).toList()), isNotNull); // a top and bottom are still needed
    final ev = eng().evaluate([closet()[0], closet()[2]], req('Casual Outing', 24));
    expect(ev.items.length, 2);
  });
}
