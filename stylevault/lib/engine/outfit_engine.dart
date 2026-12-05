import 'dart:math';
import 'package:material_ui/material_ui.dart' show HSLColor;
import '../data/models.dart';

class Request {
  final String occasion, style;
  final double temp;
  final DateTime date;
  const Request(this.occasion, {this.style = '', this.temp = 24, required this.date});
}

class Outfit {
  final List<Item> items;
  final double score;
  final String why;
  final List<String> tags;
  const Outfit(this.items, this.score, this.why, this.tags);
  Item? of(Cat c) => items.where((i) => i.cat == c).firstOrNull;
  /// The "top slot": a top, or the dress / ethnic set when the outfit is a one-piece.
  Item? get primary => of(Cat.top) ?? of(Cat.dress) ?? of(Cat.ethnic);
  Item? get secondary => of(Cat.bottom);
  /// true when there is something to wear on the body (top + bottom, or a one-piece).
  bool get hasBase => (of(Cat.top) != null && of(Cat.bottom) != null) || of(Cat.dress) != null || of(Cat.ethnic) != null;
}

const occasionRange = <String, (int, int)>{
  'Office': (3, 5), 'Wedding': (4, 5), 'Party': (3, 4), 'Birthday': (2, 4), 'Date': (3, 4), 'College': (1, 3),
  'Festival': (3, 5), 'Travel': (1, 2), 'Casual Outing': (1, 3), 'Casual': (1, 3), 'Daily': (1, 4),
};

/// Activity labels on the planner -> engine occasion.
const activityOccasion = <String, String>{
  'Office': 'Office', 'Meeting': 'Office', 'College': 'College', 'Gym / Active': 'Travel',
  'Casual': 'Casual Outing', 'Party': 'Party', 'Relaxed': 'Casual Outing',
};

const _formalityKw = <(String, int)>[
  ('t-shirt', 1), ('hoodie', 1), ('shorts', 1), ('sundress', 2), ('kurti', 2), ('skirt', 2), ('flats', 2), ('sandal', 2),
  ('polo', 2), ('sweater', 2), ('jeans', 2), ('sneaker', 2),
  ('chino', 3), ('kurta', 3), ('salwar', 3), ('jumpsuit', 3), ('dress', 3), ('shirt', 3), ('jacket', 3), ('boot', 3),
  ('blazer', 4), ('trouser', 4), ('loafer', 4), ('heels', 4), ('anarkali', 4), ('saree', 4), ('sari', 4),
  ('sherwani', 5), ('lehenga', 5), ('gown', 5), ('formal', 5),
];

int formalityOf(Item i) {
  final t = '${i.subType} ${i.name}'.toLowerCase();
  for (final k in _formalityKw) {
    if (t.contains(k.$1)) return k.$2;
  }
  return i.formality;
}

const _neutrals = {'White', 'Black', 'Grey', 'Charcoal', 'Cream', 'Beige', 'Brown', 'Tan', 'Gold'};
/// Colours that flatter most people and are easy to combine; scored a little higher than the rest.
const _flattering = {'Navy', 'Burgundy', 'Olive', 'Rust', 'Cream', 'White'};
const _classic = [
  {'Navy', 'Beige'}, {'Navy', 'Cream'}, {'Olive', 'Cream'}, {'Olive', 'Beige'}, {'Burgundy', 'Black'},
  {'White', 'Navy'}, {'Rust', 'Denim'}, {'Black', 'White'},
];

String key(Item i) => i.id ?? i.name;
DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
bool _neutral(Item i) {
  final h = HSLColor.fromColor(i.color);
  return _neutrals.contains(i.colorName) || h.saturation < .18 || h.lightness < .12 || h.lightness > .9;
}

double _pair(Item a, Item b) {
  if (_classic.any((p) => p.contains(a.colorName) && p.contains(b.colorName))) return 1;
  final na = _neutral(a), nb = _neutral(b);
  if (na && nb) return .85;
  if (na || nb) return .8;
  final dh = (HSLColor.fromColor(a.color).hue - HSLColor.fromColor(b.color).hue).abs();
  final d = dh > 180 ? 360 - dh : dh;
  return d < 35 ? .7 : (d >= 150 ? .55 : .35);
}

/// [a] is the top or the one-piece; [b] is the bottom (null for a one-piece).
double _harmony(Item a, Item? b, Item? s, Item? o) {
  var sum = 0.0, w = 0.0; // shoes are optional: each pairing counts only when that piece is there
  if (b != null) { sum += 3 * _pair(a, b); w += 3; }
  if (s != null) { if (b != null) { sum += _pair(a, s) + _pair(b, s); w += 2; } else { sum += 3 * _pair(a, s); w += 3; } }
  if (o != null) { sum += 2 * _pair(o, a) + (b != null ? _pair(o, b) : 0); w += b != null ? 3 : 2; }
  if (w == 0) return .5;
  final bold = [a, ?b, ?s, ?o].where((i) => !_neutral(i) && !_flattering.contains(i.colorName) && HSLColor.fromColor(i.color).saturation > .55).length;
  return (sum / w - (bold > 1 ? .25 * (bold - 1) : 0)).clamp(0.0, 1.0);
}

double _fresh(Item i, DateTime d) {
  final rec = i.lastWorn == null ? 1.0 : min(_day(d).difference(_day(i.lastWorn!)).inDays, 14) / 14;
  return .5 * rec.clamp(0.0, 1.0) + .5 * (1 - min(i.timesWorn, 20) / 20);
}

class OutfitEngine {
  final Random rng;
  OutfitEngine([Random? rng]) : rng = rng ?? Random();

  bool _recent(Item i, DateTime d) {
    if (i.lastWorn == null) return false;
    final n = _day(d).difference(_day(i.lastWorn!)).inDays;
    return n >= 0 && n < 3;
  }

  /// All valid outfits for the request, best first.
  List<Outfit> rank(List<Item> all, Request r, {Set<String> banTops = const {}, Set<String> banBottoms = const {}}) {
    final wardrobe = all.where((i) => !i.hidden).toList();
    final (lo, hi) = occasionRange[r.occasion] ?? (1, 4);
    List<Item> pool(Cat c, {Set<String> ban = const {}}) {
      var l = wardrobe.where((i) => i.cat == c && !ban.contains(key(i))).toList();
      final fresh = l.where((i) => !_recent(i, r.date)).toList();
      if (fresh.isNotEmpty) l = fresh; // shortcut: only drops recently worn items when alternatives exist
      final fit = l.where((i) => formalityOf(i) >= lo - 1 && formalityOf(i) <= hi + 1).toList();
      return fit.isNotEmpty ? fit : l;
    }

    final tops = pool(Cat.top, ban: banTops), bottoms = pool(Cat.bottom, ban: banBottoms), shoes = pool(Cat.shoes);
    final shoeOpts = shoes.isEmpty ? <Item?>[null] : <Item?>[...shoes]; // no shoes in the closet: outfits still get made
    final onePieces = [...pool(Cat.dress, ban: banTops), ...pool(Cat.ethnic, ban: banTops)];
    final outers = r.temp > 26 ? <Item>[] : pool(Cat.outer);
    final outerOpts = <Item?>[if (r.temp >= 16 || outers.isEmpty) null, ...outers];
    final acc = _accessories(wardrobe, r.date);
    final out = <Outfit>[];
    for (final t in tops) {
      for (final b in bottoms) {
        for (final s in shoeOpts) {
          for (final o in outerOpts) {
            out.add(_score(t, b, s, o, acc, r, lo, hi));
          }
        }
      }
    }
    for (final p in onePieces) {
      for (final s in shoeOpts) {
        for (final o in outerOpts) {
          out.add(_score(p, null, s, o, acc, r, lo, hi));
        }
      }
    }
    out.sort((a, b) => b.score.compareTo(a.score));
    return out;
  }

  List<Item> _accessories(List<Item> w, DateTime d) {
    final a = w.where((i) => i.cat == Cat.accessory).toList()..sort((x, y) => _fresh(y, d).compareTo(_fresh(x, d)));
    final seen = <String>{};
    return [for (final i in a) if (seen.add(i.subType.isEmpty ? i.name : i.subType)) i].take(2).toList();
  }

  /// [t] = top or one-piece; [b] = bottom (null when [t] is a one-piece).
  Outfit _score(Item t, Item? b, Item? s, Item? o, List<Item> acc, Request r, int lo, int hi) {
    final core = [t, ?b, ?s, ?o];
    final harmony = _harmony(t, b, s, o);
    final fs = core.map(formalityOf).toList();
    double fit(int f) => f >= lo && f <= hi ? 1 : max(0, 1 - .35 * (f < lo ? lo - f : f - hi));
    final spread = fs.reduce(max) - fs.reduce(min);
    final occ = min(1.0, fs.map(fit).reduce((a, b) => a + b) / fs.length * (1 - .08 * spread) + (core.any((i) => i.occasions.contains(r.occasion)) ? .1 : 0) +
        (t.cat == Cat.ethnic && (r.occasion == 'Wedding' || r.occasion == 'Festival') ? .15 : 0));
    final body = [t, ?b, ?o];
    final skin = body.map((i) => _flattering.contains(i.colorName) ? 1.0 : (_neutral(i) ? .7 : .4)).reduce((a, b) => a + b) / body.length;
    final fresh = core.map((i) => _fresh(i, r.date)).reduce((a, b) => a + b) / core.length;
    final style = r.style.isEmpty ? .7 : core.where((i) => i.styles.contains(r.style)).length / core.length;
    final weather = r.temp < 16 ? (o != null ? 1.0 : .2) : 1.0;
    final score = 100 * (.35 * harmony + .25 * occ + .10 * skin + .15 * fresh + .10 * style + .05 * weather);
    final avgF = fs.reduce((a, b) => a + b) / fs.length;
    final pairing = harmony > .9 ? 'a classic colour pairing' : harmony > .7 ? 'a balanced colour pairing' : 'a bold, confident contrast';
    final pair = b?.name ?? s?.name;
    final why = '${pair == null ? t.name : '${t.name} with $pair'} is $pairing. '
        '${b == null ? 'A complete look that stays' : s != null ? '${s.name} keeps it' : 'The look stays'} ${avgF >= 3.5 ? 'polished' : 'relaxed'} for ${r.occasion.toLowerCase()}. '
        '${o != null ? 'The ${o.name} adds a layer for ${r.temp.round()}°C.' : r.temp > 26 ? 'Light layers suit the ${r.temp.round()}°C heat.' : 'Comfortable at ${r.temp.round()}°C.'}'
        '${fresh > .8 ? ' It uses pieces you have not worn lately.' : ''}';
    final tags = [if (harmony > .75) 'Colour Harmony', if (weather >= .9) 'Weather Ready', if (avgF <= 3) 'Comfortable', if (fresh > .8) 'Fresh Pick', if (skin > .8) 'Flattering Colours'];
    return Outfit([...core, ...acc], score, why, tags);
  }

  /// Scores a given set of items (e.g. chosen by Gemini) with the same rules; [why] replaces the template text.
  Outfit evaluate(List<Item> items, Request r, {String? why}) {
    Item? one(Cat c) => items.where((i) => i.cat == c).firstOrNull;
    final base = one(Cat.top) ?? one(Cat.dress) ?? one(Cat.ethnic)!;
    final (lo, hi) = occasionRange[r.occasion] ?? (1, 4);
    final o = _score(base, base.cat == Cat.top ? one(Cat.bottom) : null, one(Cat.shoes), one(Cat.outer), items.where((i) => i.cat == Cat.accessory).toList(), r, lo, hi);
    return why == null ? o : Outfit(o.items, o.score, why, o.tags);
  }

  /// Random pick from the top 5, weighted by score.
  Outfit? pick(List<Outfit> ranked) {
    if (ranked.isEmpty) return null;
    final top = ranked.take(5).toList();
    var x = rng.nextDouble() * top.fold<double>(0, (a, o) => a + max(o.score, 1));
    for (final o in top) {
      x -= max(o.score, 1);
      if (x <= 0) return o;
    }
    return top.last;
  }

  /// Plans each unlocked day; no repeated top in the week, a bottom at most twice. Locked days are kept.
  List<Outfit?> week(List<Item> w, List<DayInput> days) {
    final tops = <String>{}, bottomUse = <String, int>{};
    void use(Outfit o) {
      final t = o.primary, b = o.secondary;
      if (t != null) tops.add(key(t));
      if (b != null) bottomUse[key(b)] = (bottomUse[key(b)] ?? 0) + 1;
    }
    for (final d in days) { if (d.locked != null) use(d.locked!); }
    return [
      for (final d in days)
        if (d.locked != null) d.locked else _planDay(w, d, tops, bottomUse, use),
    ];
  }

  Outfit? _planDay(List<Item> w, DayInput d, Set<String> tops, Map<String, int> bottomUse, void Function(Outfit) use) {
    final r = Request(activityOccasion[d.activity] ?? 'Casual Outing', temp: d.temp, date: d.date);
    final full = {for (final e in bottomUse.entries) if (e.value >= 2) e.key};
    var ranked = rank(w, r, banTops: tops, banBottoms: full);
    if (ranked.isEmpty) ranked = rank(w, r, banTops: tops); // too few bottoms: allow a third repeat
    if (ranked.isEmpty) ranked = rank(w, r); // fewer tops than days: repeating beats an empty day
    final o = pick(ranked);
    if (o != null) use(o);
    return o;
  }
}

class DayInput {
  final DateTime date;
  final String activity;
  final double temp;
  final Outfit? locked;
  const DayInput(this.date, this.activity, this.temp, {this.locked});
}

/// Holds a ranked list so "Try Another" gives the next best outfit not shown yet.
class LookSession {
  final OutfitEngine engine;
  final List<Outfit> ranked;
  final _shown = <int>{};
  LookSession(this.engine, this.ranked);

  Outfit? first() {
    final o = engine.pick(ranked);
    if (o != null) _shown.add(ranked.indexOf(o));
    return o;
  }

  Outfit? next() {
    for (var i = 0; i < ranked.length; i++) {
      if (_shown.add(i)) return ranked[i];
    }
    return null;
  }
}

String? missingFor(List<Item> w) {
  final v = w.where((i) => !i.hidden);
  bool has(Cat c) => v.any((i) => i.cat == c);
  final need = <String>[
    if (!(has(Cat.top) && has(Cat.bottom)) && !has(Cat.dress) && !has(Cat.ethnic))
      has(Cat.top) ? 'a bottom' : has(Cat.bottom) ? 'a top' : 'a top and bottom (or a dress / ethnic set)',
  ];
  return need.isEmpty ? null : 'Add ${need.join(' and ')} to generate outfits.';
}

/// One-paragraph summary of the wardrobe's style mix and main colours (no API needed).
String styleSummary(List<Item> w) {
  final clothes = w.where((i) => i.cat != Cat.accessory).toList();
  if (clothes.isEmpty) return 'Add your first pieces and I will describe your style here.';
  String bucket(Item i) => formalityOf(i) <= 2 ? 'Casual' : formalityOf(i) == 3 ? 'Smart Casual' : 'Formal';
  final styles = <String, int>{}, colours = <String, int>{};
  for (final i in clothes) {
    styles.update(bucket(i), (v) => v + 1, ifAbsent: () => 1);
    colours.update(i.colorName, (v) => v + 1, ifAbsent: () => 1);
  }
  final st = styles.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  final co = (colours.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(3).map((e) => e.key.toLowerCase()).toList();
  int n(Cat c) => clothes.where((i) => i.cat == c).length;
  final parts = [
    if (n(Cat.top) > 0) '${n(Cat.top)} tops',
    if (n(Cat.bottom) > 0) '${n(Cat.bottom)} bottoms',
    if (n(Cat.dress) > 0) '${n(Cat.dress)} dresses',
    if (n(Cat.ethnic) > 0) '${n(Cat.ethnic)} ethnic sets',
  ];
  final palette = co.length == 1 ? co.first : '${co.sublist(0, co.length - 1).join(', ')} and ${co.last}';
  final second = st.length > 1 ? ' ${st[1].key} is your secondary style,' : '';
  return 'Your wardrobe is mostly ${st.first.key}, built on $palette.$second with ${parts.isEmpty ? 'a few pieces' : parts.length == 1 ? parts.first : '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}'} to mix.';
}
