/// The person using the app. Stored in Supabase `profiles` and cached on the phone, so the app works offline.
class UserProfile {
  final String displayName, gender, city, timezone, styleIdentity, fitPreference;
  final double? lat, lon;
  const UserProfile({
    this.displayName = '', this.gender = 'other', this.city = '', this.lat, this.lon,
    this.timezone = '', this.styleIdentity = 'Smart Casual', this.fitPreference = 'Regular',
  });

  String get firstName {
    final n = displayName.trim();
    return n.isEmpty ? 'there' : n.split(RegExp(r'\s+')).first;
  }

  String get initial => displayName.trim().isEmpty ? '?' : displayName.trim()[0].toUpperCase();
  bool get hasLocation => lat != null && lon != null;

  UserProfile copyWith({String? displayName, String? gender, String? city, double? lat, double? lon, String? timezone, String? styleIdentity, String? fitPreference}) =>
      UserProfile(
        displayName: displayName ?? this.displayName, gender: gender ?? this.gender, city: city ?? this.city,
        lat: lat ?? this.lat, lon: lon ?? this.lon, timezone: timezone ?? this.timezone,
        styleIdentity: styleIdentity ?? this.styleIdentity, fitPreference: fitPreference ?? this.fitPreference,
      );

  /// Row for the `profiles` table.
  Map<String, dynamic> toRow(String uid) => {
        'id': uid, 'display_name': displayName, 'gender': gender, 'city': city, 'lat': lat, 'lon': lon,
        'timezone': timezone, 'style_identity': styleIdentity, 'fit_preference': fitPreference,
      };

  factory UserProfile.fromRow(Map<String, dynamic> r) => UserProfile(
        displayName: '${r['display_name'] ?? ''}',
        gender: const ['men', 'women', 'other'].contains(r['gender']) ? r['gender'] as String : 'other',
        city: '${r['city'] ?? ''}', lat: (r['lat'] as num?)?.toDouble(), lon: (r['lon'] as num?)?.toDouble(),
        timezone: '${r['timezone'] ?? ''}',
        styleIdentity: '${r['style_identity'] ?? 'Smart Casual'}', fitPreference: '${r['fit_preference'] ?? 'Regular'}',
      );
}

const styleIdentities = ['Minimalist Rich', 'Old Money', 'Quiet Luxury', 'Smart Casual', 'Casual Chic', 'Streetwear', 'Indian Ethnic', 'Boho'];
const fitPreferences = ['Regular', 'Tailored', 'Relaxed'];

/// Style identity -> the style tag stored on items.
String styleTag(String identity) => switch (identity) {
      'Streetwear' => 'Streetwear',
      'Indian Ethnic' => 'Ethnic',
      'Casual Chic' || 'Boho' => 'Casual',
      _ => 'Smart Casual',
    };
