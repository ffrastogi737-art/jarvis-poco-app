/// Order matters: "birthday party" must hit Birthday before Party. Includes Hinglish words.
const _keywords = <String, List<String>>{
  'Wedding': ['wedding', 'shaadi', 'shadi', 'marriage', 'sangeet', 'reception', 'baraat'],
  'Birthday': ['birthday', 'bday', 'b-day', 'janamdin'],
  'Festival': ['festival', 'diwali', 'holi', 'eid', 'puja', 'navratri', 'tyohar', 'tyauhar'],
  'Date': ['date', 'dinner', 'romantic', 'girlfriend', 'boyfriend'],
  'Office': ['office', 'work', 'meeting', 'interview', 'formal', 'presentation'],
  'College': ['college', 'class', 'campus', 'university', 'lecture'],
  'Travel': ['travel', 'trip', 'flight', 'airport', 'yatra', 'journey'],
  'Party': ['party', 'club', 'night out', 'celebration'],
  'Casual Outing': ['casual', 'outing', 'hangout', 'cafe', 'movie', 'walk', 'weekend', 'ghoomne'],
};

/// Local (no-AI) understanding of "what should I wear for …": used when the AI is unavailable.
String? parseOccasion(String q) {
  final t = q.toLowerCase();
  for (final e in _keywords.entries) {
    if (e.value.any((k) => RegExp('\\b${RegExp.escape(k)}').hasMatch(t))) return e.key;
  }
  return null;
}
