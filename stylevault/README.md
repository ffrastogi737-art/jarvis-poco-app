# StyleVault

Personal wardrobe + outfit planner (Flutter, Android). Local-first: SQLite + photos in app storage.

- Build: `flutter pub get && flutter test && flutter build apk --release`
- CI builds the APK on every push (Actions → "StyleVault APK" → artifact `stylevault-apk`).
- Optional AI chat: Settings → paste your own Claude API key (never required).
- Backup/restore: Settings → zip of items, photos and saved looks.
