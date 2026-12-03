# StyleVault — backend setup checklist (no coding needed)

You do these once. Everything is copy‑paste. Allow about 45 minutes.
Replace `<PROJECT_REF>` with the short code in your Supabase project's URL (`https://<PROJECT_REF>.supabase.co`).

## A. Create the project and the database  (Supabase Dashboard)
1. Go to **supabase.com → Sign in → New project**. Name it `stylevault`, pick a region close to your users
   (e.g. *Mumbai / ap-south-1*), set a database password and **save it somewhere safe**. Wait until it says "Project is ready".
2. Left menu → **SQL Editor → New query**. Open `stylevault/supabase/migrations/001_init.sql` from this repo, copy **all** of it,
   paste it in, press **Run**. You should see *Success. No rows returned*.
   (Safe to run again.) Check: **Table Editor** lists `profiles, entitlements, items, looks, plans`; **Storage** shows a private bucket `wardrobe`.

## B. Email login
3. **Authentication → Sign In / Providers → Email** is on by default. Under it you can switch **Confirm email** on (recommended
   for a public app) or off (easier for testing). The app handles both.

## C. Google login
4. **Google Cloud Console** (console.cloud.google.com) → create/choose a project →
   **APIs & Services → OAuth consent screen**: *External*, app name `StyleVault`, your support email, save.
   Before launch click **Publish app** (otherwise only your test users can sign in).
5. **APIs & Services → Credentials → Create credentials → OAuth client ID → Web application**.
   Name `StyleVault Supabase`. Under *Authorized redirect URIs* add `https://<PROJECT_REF>.supabase.co/auth/v1/callback`.
   Create → **copy the Client ID and the Client secret**.
6. Same page → **Create credentials → OAuth client ID → Android**. Package name `com.krishna.stylevault`.
   SHA‑1 = the fingerprint of your **release key** (step H below; for Play Store also add Play's own "App signing key" SHA‑1 later).
7. Back in Supabase: **Authentication → Sign In / Providers → Google → Enable**. Paste the *Web* Client ID and Client secret.
   In **Authorized Client IDs** paste the *Web* Client ID again. Turn **ON** *Skip nonce checks*. **Save**.

## D. The AI key (stays on the server — never inside the app)
8. Create a Gemini key at **aistudio.google.com/apikey**.
9. Supabase → **Edge Functions → Secrets → Add new secret**: name `GEMINI_API_KEY`, value = your key → Save.

## E. Deploy the two server functions
10. Supabase → **Edge Functions → Deploy a new function → Via Editor**.
    Name: `gemini-proxy` (exactly). Delete the sample code, paste all of `stylevault/supabase/functions/gemini-proxy/index.ts`, **Deploy**.
11. Open the function's settings and switch **Verify JWT** OFF (the function checks the user's login itself — this avoids a
    key‑format problem at Supabase's front door). Save.
12. Repeat 10–11 for the name `delete-account` with `stylevault/supabase/functions/delete-account/index.ts`.
    (Command‑line alternative: `supabase functions deploy gemini-proxy --no-verify-jwt` and the same for `delete-account`.)

## F. Connect the app (GitHub)
13. Supabase → **Project Settings → API** (or *API Keys*): copy the **Project URL** and the **anon / publishable key**
    (never the `service_role` key).
14. GitHub repo → **Settings → Secrets and variables → Actions → New repository secret**. Add:
    | Name | Value |
    |---|---|
    | `SUPABASE_URL` | the Project URL |
    | `SUPABASE_ANON_KEY` | the anon / publishable key |
    | `GOOGLE_WEB_CLIENT_ID` | the *Web* Client ID from step 5 |
15. **Actions → StyleVault → Run workflow**. When it is green, open the run → **Artifacts → stylevault-apk** → install it.

## H. Your permanent signing key (needed so Google login keeps working, and for the Play Store)
16. On a computer with Java: `keytool -genkeypair -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`
    (choose a password; **back up the .jks file and the password — if you lose them you cannot update the app**).
17. Show its fingerprint: `keytool -list -v -keystore upload-keystore.jks -alias upload` → copy the **SHA1** → paste it into the *Android*
    OAuth client (step 6).
18. Make the file text: Linux/Mac `base64 -w0 upload-keystore.jks`, Windows PowerShell
    `[Convert]::ToBase64String([IO.File]::ReadAllBytes("upload-keystore.jks"))`. Add GitHub secrets:
    `ANDROID_KEYSTORE_BASE64` (that text), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` (= `upload`),
    `ANDROID_KEY_PASSWORD` (same as the password unless you chose another). Run the workflow again.

## G. Check that it all works
- Install the APK → **Continue with Google** (or create an email account) → the 4‑question onboarding.
- Add a clothing photo → in Supabase **Table Editor → items** the row appears, and **Storage → wardrobe → `<your id>/`** holds the photo.
- **Settings** shows your email and *Pro Trial — 30 days left*.
- Test the free plan: in **Table Editor → entitlements** set your row's `trial_ends_at` to yesterday → you get 3 AI calls a day, then
  the message *Upgrade to Pro to unlock unlimited AI styling*. (Set it back afterwards.)
- **Settings → Delete Account & All Data** → the user disappears from **Authentication → Users** and the Storage folder is empty.

## Before a public launch — please check
- **Open‑Meteo** (weather + city search): its free service is for **non‑commercial** use; a paid app needs their commercial plan
  (<https://open-meteo.com/en/pricing>).
- **Gemini free tier**: read Google's current terms on using the free tier for a public app with users' photos; enable billing for production.
- **Package name** `com.krishna.stylevault` can never be changed after publishing — decide the final one first.
- Play Store needs a **privacy policy URL** and the in‑app account deletion (done: Settings → Delete Account & All Data).
- Subscriptions (taking payment) are not built yet: the `entitlements` table is ready for it.
