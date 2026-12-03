import 'dart:convert';
import 'package:http/http.dart' as http;

class GeoPlace {
  final String name, region, country, timezone;
  final double lat, lon;
  const GeoPlace(this.name, this.region, this.country, this.lat, this.lon, this.timezone);

  /// "Dehradun, Uttarakhand, India"
  String get label => [name, if (region.isNotEmpty && region != name) region, country].where((s) => s.isNotEmpty).join(', ');
}

List<GeoPlace> parseGeocode(String body) {
  final results = (jsonDecode(body) as Map<String, dynamic>)['results'];
  if (results is! List) return const [];
  return [
    for (final r in results.whereType<Map<String, dynamic>>())
      if (r['latitude'] is num && r['longitude'] is num && r['name'] != null)
        GeoPlace('${r['name']}', '${r['admin1'] ?? ''}', '${r['country'] ?? ''}', (r['latitude'] as num).toDouble(), (r['longitude'] as num).toDouble(), '${r['timezone'] ?? ''}'),
  ];
}

/// Open-Meteo's free geocoding API (no key). Returns [] for very short queries.
Future<List<GeoPlace>> searchCity(String query, {http.Client? client}) async {
  final q = query.trim();
  if (q.length < 2) return const [];
  final c = client ?? http.Client();
  final r = await c
      .get(Uri.https('geocoding-api.open-meteo.com', '/v1/search', {'name': q, 'count': '6', 'language': 'en', 'format': 'json'}))
      .timeout(const Duration(seconds: 8));
  if (r.statusCode != 200) throw Exception('City search failed (${r.statusCode})');
  return parseGeocode(r.body);
}
