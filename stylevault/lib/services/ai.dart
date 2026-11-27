import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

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

/// Optional LLM that only rephrases the reply; the outfit itself always comes from the local engine.
abstract class AiProvider {
  Future<String> phrase(String question, String occasion, List<String> items, String why);
}

class ClaudeProvider implements AiProvider {
  final String key;
  ClaudeProvider(this.key);
  @override
  Future<String> phrase(String question, String occasion, List<String> items, String why) async {
    final r = await http.post(
      Uri.parse('https://api.anthropic.com/v1/messages'),
      headers: {'x-api-key': key, 'anthropic-version': '2023-06-01', 'content-type': 'application/json'},
      body: jsonEncode({
        'model': 'claude-haiku-5-5', 'max_tokens': 200,
        'system': 'You are a warm, concise personal stylist for Krishna. Reply in 2 short sentences, max 40 words. Use only the items given.',
        'messages': [{'role': 'user', 'content': 'Question: $question\nOccasion: $occasion\nOutfit: ${items.join(', ')}\nReason: $why'}],
      }),
    ).timeout(const Duration(seconds: 15));
    if (r.statusCode != 200) throw Exception('AI ${r.statusCode}');
    return (jsonDecode(r.body)['content'][0]['text'] as String).trim();
  }
}

const _storage = FlutterSecureStorage();
Future<String?> readAiKey() async {
  try { return await _storage.read(key: 'ai_key'); } catch (_) { return null; }
}
Future<void> writeAiKey(String? k) => k == null || k.isEmpty ? _storage.delete(key: 'ai_key') : _storage.write(key: 'ai_key', value: k);

/// null = no key set, use the rule-based reply.
final aiProvider = FutureProvider<AiProvider?>((_) async {
  final k = await readAiKey();
  return k == null || k.isEmpty ? null : ClaudeProvider(k);
});
