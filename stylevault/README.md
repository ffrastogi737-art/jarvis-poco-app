# StyleVault

Personal wardrobe + outfit planner (Flutter, Android). Local-first: SQLite + photos in app storage.

- Build: `flutter pub get && flutter test && flutter build apk --release`
- CI builds the APK on every push (Actions → "StyleVault APK" → artifact `stylevault-apk`).
- Gemini (optional): build with `--dart-define=GEMINI_API_KEY=...` (CI reads the `GEMINI_API_KEY` repo secret),
  or paste a key in Settings (overrides the built-in one). The app lists the models your key can use and tries steady free-tier ones first, falling back on quota/paid-only errors
  (force one with `--dart-define=GEMINI_MODEL=...`).
  Gemini tags photos and picks Today's Look / chat outfits from your own items only; anything it invents is rejected
  and the on-device engine is used instead.
- Backup/restore: Settings → zip of items, photos and saved looks.
