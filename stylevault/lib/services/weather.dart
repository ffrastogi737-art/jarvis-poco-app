import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart' show IconData, Icons;
import 'package:shared_preferences/shared_preferences.dart';

class Weather {
  final double temp;
  final int code;
  final Map<String, double> daily; // yyyy-MM-dd -> max temp
  const Weather(this.temp, this.code, [this.daily = const {}]);
  static const fallback = Weather(22, 2);

  String get condition => switch (code) {
        0 => 'Clear', 1 || 2 => 'Partly Cloudy', 3 => 'Cloudy', 45 || 48 => 'Foggy',
        >= 51 && <= 67 || >= 80 && <= 82 => 'Rainy', >= 71 && <= 77 => 'Snowy', >= 95 => 'Thunderstorm', _ => 'Cloudy',
      };
  IconData get icon => switch (code) {
        0 => Icons.wb_sunny, 1 || 2 => Icons.wb_cloudy, >= 51 && <= 67 || >= 80 && <= 82 => Icons.water_drop,
        >= 95 => Icons.thunderstorm, _ => Icons.cloud,
      };
  double tempOn(DateTime d) => daily['${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}'] ?? temp;

  static Weather parse(Map<String, dynamic> j) {
    final days = (j['daily']['time'] as List).cast<String>(), max = (j['daily']['temperature_2m_max'] as List);
    return Weather((j['current']['temperature_2m'] as num).toDouble(), (j['current']['weather_code'] as num).toInt(),
        {for (var i = 0; i < days.length; i++) days[i]: (max[i] as num).toDouble()});
  }
}

Uri _url(double lat, double lon) => Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': lat.toStringAsFixed(4), 'longitude': lon.toStringAsFixed(4),
      'current': 'temperature_2m,weather_code', 'daily': 'temperature_2m_max', 'forecast_days': '7', 'timezone': 'auto',
    });

/// Weather for the user's own city (from their profile). Cached 1 hour per place; falls back to the last cached
/// value (any age), then to a default, when offline. Cache keys are per place, so changing city never shows old weather.
Future<Weather> loadWeather(double lat, double lon, {http.Client? client}) async {
  final prefs = await SharedPreferences.getInstance();
  final k = 'wx_${lat.toStringAsFixed(2)}_${lon.toStringAsFixed(2)}';
  final cached = prefs.getString(k), ts = prefs.getInt('${k}_ts') ?? 0;
  Weather? old;
  if (cached != null) {
    try { old = Weather.parse(jsonDecode(cached)); } catch (_) {}
  }
  if (old != null && DateTime.now().millisecondsSinceEpoch - ts < 3600000) return old;
  try {
    final r = await (client ?? http.Client()).get(_url(lat, lon)).timeout(const Duration(seconds: 8));
    final w = Weather.parse(jsonDecode(r.body));
    await prefs.setString(k, r.body);
    await prefs.setInt('${k}_ts', DateTime.now().millisecondsSinceEpoch);
    return w;
  } catch (_) {
    return old ?? Weather.fallback;
  }
}
