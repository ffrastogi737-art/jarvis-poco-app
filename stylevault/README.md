# StyleVault

Personal wardrobe + AI outfit planner (Flutter, Android). Multi-user, cloud-synced, offline-first.

- **Accounts:** Supabase Auth (Google + email). First sign-in asks name, wardrobe type, city, style.
- **Data:** SQLite on the phone (instant, works offline) ⇄ Supabase Postgres + private Storage (background sync, last-write-wins).
- **AI:** Gemini is only ever called by the `gemini-proxy` Edge Function (key stays on the server; free/trial quota enforced there).
- **Weather:** Open-Meteo for the user's own city.

Setup (Supabase, Google login, secrets, deploy): see `supabase/SETUP.md`.

```
supabase/migrations/001_init.sql   tables, RLS, trial trigger, quota functions, private bucket
supabase/functions/gemini-proxy    tag_photo | todays_look | stylist_chat   (Deno)
supabase/functions/delete-account  deletes photos + login + all data       (Deno)
supabase/tests                     SQL security/quota regression test       (run.sh)
lib/backend    auth, profile, entitlement, config      lib/data    sqlite, sync engine, session
lib/engine     outfit engine (top+bottom, dress, ethnic set)   lib/screens, lib/widgets
```

Build locally: `flutter pub get && flutter test && flutter build apk --release --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=... --dart-define=GOOGLE_WEB_CLIENT_ID=...`
Tests: `flutter test` (app), `STYLEVAULT_NO_SERVE=1 deno test ...` per function, `supabase/tests/run.sh` (needs Postgres).
CI (`.github/workflows/stylevault.yml`) runs all of them and builds the APK.
