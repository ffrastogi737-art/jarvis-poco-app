import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'gemini.dart';

/// Order matters: "birthday party" must hit Birthday before Party. Includes Hinglish words.
const _keywords = <String, List<String>>{
  'Wedding': ['wedding', 'shaadi', 'shadi', 'marriage', 'sangeet', 'reception', 'baraat'],
  'Birthday': ['birthday', 'bday', 'b-day', 'janamdin'],
  'Festival': ['festival', 'diwali', 'holi', 'eid', 'puja', 'navratri', 'tyohar', 'tyauhar'],
  'Date': ['date', 'dinner', 'romantic', 'girlfriend'],
  'Office': ['office', 'work', 'meeting', 'interview', 'formal', 'presentation'],
  'College': ['college', 'class', 'campus', 'university', 'lecture'],
  'Travel': ['travel', 'trip', 'flight', 'airport', 'yatra', 'journey'],
  'Party': ['party', 'club', 'night out', 'celebration'],
  'Casual Outing': ['casual', 'outing', 'hangout', 'cafe', 'movie', 'walk', 'weekend', 'ghoomne'],
};

String? parseOccasion(String q) {
  final t = q.toLowerCase();
  for (final e in _keywords.entries) {
    if (e.value.any((k) => RegExp('\\b${RegExp.escape(k)}').hasMatch(t))) return e.key;
  }
  return null;
}

const _storage = FlutterSecureStorage();
Future<String?> readAiKey() async {
  try { return await _storage.read(key: 'gemini_key'); } catch (_) { return null; }
}
Future<void> writeAiKey(String? k) => k == null || k.isEmpty ? _storage.delete(key: 'gemini_key') : _storage.write(key: 'gemini_key', value: k);

/// Key saved on the phone (Settings) wins over the build-time GEMINI_API_KEY; null = on-device mode.
final geminiProvider = FutureProvider<Gemini?>((_) async {
  final saved = await readAiKey();
  final k = saved != null && saved.isNotEmpty ? saved : geminiEnvKey;
  return k.isEmpty ? null : Gemini(k);
});
