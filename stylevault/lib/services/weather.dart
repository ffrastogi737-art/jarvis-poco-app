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

// shortcut: fixed Dehradun coordinates instead of device GPS; add geolocator when you travel a lot.
const _url = 'https://api.open-meteo.com/v1/forecast?latitude=30.3165&longitude=78.0322'
    '&current=temperature_2m,weather_code&daily=temperature_2m_max&forecast_days=7&timezone=auto';

/// Cached for 1 hour; falls back to the last cached value (any age), then to a default, when offline.
Future<Weather> loadWeather() async {
  final prefs = await SharedPreferences.getInstance();
  final cached = prefs.getString('wx'), ts = prefs.getInt('wx_ts') ?? 0;
  Weather? old;
  if (cached != null) {
    try { old = Weather.parse(jsonDecode(cached)); } catch (_) {}
  }
  if (old != null && DateTime.now().millisecondsSinceEpoch - ts < 3600000) return old;
  try {
    final r = await http.get(Uri.parse(_url)).timeout(const Duration(seconds: 8));
    final w = Weather.parse(jsonDecode(r.body));
    await prefs.setString('wx', r.body);
    await prefs.setInt('wx_ts', DateTime.now().millisecondsSinceEpoch);
    return w;
  } catch (_) {
    return old ?? Weather.fallback;
  }
}
