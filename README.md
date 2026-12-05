<p align="center">
  <img src="assets/branding/memora_app_icon.png" alt="Memora duck logo" width="190" />
</p>

<h1 align="center">💜 Memora</h1>

<p align="center">
  <strong>Remember. Connect. Care.</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Flutter-Mobile_App-7B4BC4?style=for-the-badge&amp;logo=flutter&amp;logoColor=white" alt="Flutter mobile app" />
  <img src="https://img.shields.io/badge/Supabase-Backend-9A72D8?style=for-the-badge&amp;logo=supabase&amp;logoColor=white" alt="Supabase backend" />
  <img src="https://img.shields.io/badge/Status-Active_Development-B69AF3?style=for-the-badge" alt="Active development" />
</p>

<p align="center">
  <strong>A calmer way to remember routines, stay connected, and coordinate care.</strong>
</p>

---

Memora is a Flutter mobile application that helps people living with memory
loss stay connected with a trusted caregiver. It combines daily medication and
routine support with consent-based location sharing, SOS alerts, and caregiver
follow-up.

> [!IMPORTANT]
> Memora is a support tool. It is not an emergency service, medical device,
> diagnostic product, or replacement for professional care. Do not rely on it
> as the only way to contact emergency services.

> [!WARNING]
> Memora is in development and not ready for real patients. Push notifications
> need extra setup, the privacy policy and terms are drafts, and Google Play may
> not allow its location features. Read [the Google Play guide](docs/PLAY_STORE.md)
> before planning a release.

## 💜 What is implemented

### Patient experience

- Email/password and Google sign-in
- Today's medicines, with taken, skipped and undo
- Daily routines, and reminders for medicines and routines on the phone
- SOS alerts, plus quick calls and texts to emergency contacts. An unsent SOS
  is saved and retried while Memora is running, including after it is reopened.
- Optional location in SOS texts: a map link with its time and accuracy. It is
  off until the patient agrees, and they must tap **Send** themselves.
- Emergency contacts available offline, once they have been loaded on that phone
- A Medical ID to show someone who is helping
- A profile with a photo and health details
- Optional location sharing, with a clear explanation first. Location is never
  collected until the patient agrees on that phone, and a notification shows
  while it is being shared.
- Up to 12 hours of unsent locations, saved while sharing is running and added
  to the trail later. They never create alerts. Uploading them needs migration
  `0025`.
- Invitation codes for caregivers, and the option to remove their access

### Caregiver experience

- Connect to one or more patients with invitation codes, and switch between them
- A simple Home screen with urgent alerts, one clear status, battery level, and
  the medicines that need attention
- A map with the patient's last location, 12-hour trail and safe zone, and a
  **Retry** button when the location cannot be loaded
- Alerts for SOS, missed doses, leaving the safe zone, an offline phone and low
  battery, with acknowledge and resolve actions
- Medicines with chosen days, times and end dates, plus routines and 7 days of
  dose history
- Patient health details, emergency contacts, and the caregiver's own profile
- Push notification code for Android, with setup checks and a test alert. It
  **does not send anything until it is set up**; see [Push notifications](#push-notifications).

### Design and accessibility

- A floating, frosted tab bar, large page titles, and the user's profile picture
  in the header
- Lavender theme based on the Memora icon. Android uses the bundled Inter font;
  iOS is set up to use its system font.
- Layouts for large text. Tests check the main screens for cut-off content and
  split words up to 2x text size, and for contrast at normal text size.
- Status is always written in words as well as shown with color, and SOS is
  always red

### Privacy and safety

- Draft privacy policy and terms, available before and after login
- Agreement to both when creating an account. This is **not saved on the server
  yet**, and existing users are not asked.
- Location agreement saved on the phone for each user. Withdrawing it stops
  location updates from that phone and deletes unsent locations. Location in
  SOS texts needs a separate agreement.
- Emergency contacts and unsent locations encrypted on the patient's phone, and
  deleted when they sign out. An unsent SOS is not encrypted by Memora.
- Account deletion in the app, and a tool that builds a public page for
  deletion requests
- Android backups turned off for Memora's private app data

> [!NOTE]
> **Updating an older version:** location sharing pauses until the patient opens
> **Today > Review**, taps **I agree**, and allows location if Android asks.
> This includes patients who agreed before offline locations were added.
> Until then, caregivers get no new locations, battery levels or safe-zone
> alerts from that phone. SOS still works, but does not send a new location.

### Platform and data

- Supabase Authentication, PostgreSQL storage, and private profile photos
- Row Level Security policies for patient/caregiver access
- Realtime updates while the app is open
- Trusted database functions for care actions and alerts
- Checks every 5 minutes for missed doses and offline phones, when `pg_cron` is
  available
- Sample data in debug builds when Supabase is not configured
- Android and iOS app icons and OAuth callback handling

## ✨ Technology

| Area | Technology |
| --- | --- |
| Client | Flutter and Dart |
| State management | Riverpod |
| Navigation | GoRouter |
| Backend | Supabase Auth, PostgreSQL, PostGIS, Storage, Realtime, and Edge Functions |
| Private data on the phone | flutter_secure_storage |
| Maps and location | flutter_map, OpenStreetMap tiles, and Geolocator |
| Notifications | Local reminders; Firebase Cloud Messaging for caregiver alerts (setup required) |
| Security | Supabase Row Level Security and database functions |
| Tests | Flutter test |

## 🗂️ Project structure

```text
lib/
  app/                    Theme, routing, header, and tab bar
  core/
    config/               Build-time configuration
    location/             Location permission, agreement, and tracking
    models/               Domain models
    photos/               Profile photo picker
    providers/            Session and care state
    push/                 Caregiver push notifications
    reminders/            Medicine and routine reminders
    repositories/         Repository contract and Supabase implementation
    sos/                  Saving and retrying SOS alerts, and SOS texts
    storage/              Encrypted data kept on the phone
  features/
    auth/                 Login, sign-up, role choice, and password reset
    caregiver/            Home, location, alerts, schedules, and profile
    legal/                Privacy policy, terms, and agreement
    patient/              Today, SOS, settings, and location explanation
    profile/              Patient profile, Medical ID, and account settings
supabase/
  functions/              Edge Function that sends push notifications
  migrations/             Schema, RLS policies, and trusted functions
  seed/                   Optional demo accounts, for test projects only
assets/
  branding/               Memora icons and images
  fonts/                  Inter font and its license
  legal/                  Draft privacy policy and terms
docs/PLAY_STORE.md        Google Play guide and open risks
tool/                     Legal page and Google Play build tools
test/                     Unit, widget, accessibility, and consent tests
```

## 🛠️ Prerequisites

- Flutter with Dart `^3.12.2`. The current Android setup was built with
  Flutter 3.50.1, Gradle 9.5.0 and Android Gradle Plugin 9.1.1.
- Android Studio or Xcode for mobile builds
- A Supabase project
- Node.js/npm for the Supabase CLI and the legal page tool
- PowerShell for the Google Play build tool
- Windows Developer Mode when building Flutter plugins on Windows

Verify the local toolchain:

```console
flutter doctor
flutter pub get
```

<a id="supabase-setup"></a>

## 🟣 Supabase setup

Use a separate Supabase project for each environment. Never place the service
role key in the Flutter app or commit it to source control.

1. Sign in and link this repository to the intended Supabase project:

   ```console
   npx supabase@latest login
   npx supabase@latest link --project-ref YOUR_PROJECT_REF
   ```

2. Check the pending migrations, then apply them.

   > [!CAUTION]
   > If any migrations were run by hand in the SQL Editor, the Supabase CLI does
   > not know about them, and `db push` may try to run them again. Compare
   > `migration list` with the actual database and fix the migration history
   > first. Check what each pending migration does, and back up any database
   > that has real data.

   ```console
   npx supabase@latest migration list
   npx supabase@latest db push --dry-run
   npx supabase@latest db push
   npx supabase@latest migration list
   ```

   The remote column in `migration list` should contain every local migration
   from `0001` through `0025`. Migration `0024` prepares the database for push
   notifications, but does not set them up by itself. `0025` does not need
   `0024`.

3. Check the resulting database schema:

   ```console
   npx supabase@latest db lint --linked
   ```

4. In the Supabase dashboard, copy the project URL and the public publishable
   key from the project's API settings. Do not use the secret or service-role
   key.

### Demo accounts (test projects only)

To try the app with a linked patient and caregiver, run
`supabase/seed/demo_users.sql` once in the SQL Editor of a **test** project.
The login details are in that file and are public, so never use these accounts
in a project with real users. Remove them with `demo_users_cleanup.sql`.

## ⚙️ App configuration

Create `config/staging.json`. The `config/*.json` pattern is ignored by Git so
environment values are not accidentally committed.

```json
{
  "SUPABASE_URL": "https://YOUR_PROJECT_REF.supabase.co",
  "SUPABASE_PUBLISHABLE_KEY": "YOUR_PUBLIC_PUBLISHABLE_KEY",
  "CARE_TIMEZONE": "Asia/Kolkata",
  "GOOGLE_WEB_CLIENT_ID": "YOUR_WEB_CLIENT_ID.apps.googleusercontent.com"
}
```

| Optional setting | Used for |
| --- | --- |
| `GOOGLE_WEB_CLIENT_ID` | Native Google sign-in on Android |
| `CARE_TIMEZONE` | Care schedule time zone (default: `Asia/Kolkata`) |
| `FIREBASE_*` | Caregiver push notifications |
| `PUBLISHER_NAME`, `SUPPORT_EMAIL`, `LEGAL_EFFECTIVE_DATE` | Details shown publicly in the policy and terms. Until all three are set, both are marked as drafts. |

Google Play builds also need `PRIVACY_POLICY_URL` and `ACCOUNT_DELETION_URL`.

**Never put a private key, service-role key, access token or password in these
files.** Git ignores them, but their values can end up inside the app.

Run Memora on a connected device:

```console
flutter devices
flutter run -d DEVICE_ID --dart-define-from-file=config/staging.json
```

If the configuration is omitted, debug builds use local demonstration data.
Release builds intentionally fail at startup when the Supabase URL or
publishable key is missing.

## 🔐 Google sign-in

Android uses Google's native account picker. The web build and iOS use the
browser flow through Supabase, which returns to the app at:

```text
io.supabase.memora://login-callback   (Android/iOS)
http://localhost:3000                 (local web build; add your deployed URL too)
```

1. In Google Cloud, create an OAuth client of type **Web application**. Add
   `https://YOUR_PROJECT_REF.supabase.co/auth/v1/callback` as an authorized
   redirect URI. Keep its client ID and secret.
2. Create an OAuth client of type **Android** with the app's package name and
   the SHA-1 of every signing key you use (debug now, release and Play App
   Signing later). Get the debug SHA-1 with `cd android && ./gradlew signingReport`.
3. In **Supabase Dashboard > Authentication > Providers > Google**, enable
   Google, enter the web client ID and secret, and add the Android client ID to
   the client IDs list (comma-separated after the web client ID).
4. Under **Authentication > URL Configuration**, add
   `io.supabase.memora://login-callback`, `io.supabase.memora://reset-password`,
   and each web origin (for example `http://localhost:3000`) to the allowed
   redirect URLs.
5. Add the web client ID to `config/staging.json`:

   ```json
   "GOOGLE_WEB_CLIENT_ID": "YOUR_WEB_CLIENT_ID.apps.googleusercontent.com"
   ```

   Without it, Android falls back to the browser flow.

Run the web build on a fixed port so it matches the redirect URL:

```console
flutter run -d chrome --web-port 3000 --dart-define-from-file=config/staging.json
```

<a id="push-notifications"></a>

## 🔔 Push notifications (caregivers, Android)

> [!IMPORTANT]
> The code is included, but alerts are not sent until every step below is done
> and tested on real phones. Until then, caregivers must keep Memora open to see
> alerts.

Alerts are queued in `notification_outbox` by the database. The
`send-notifications` Edge Function sends them through Firebase Cloud
Messaging. Migration `0024_push_notifications.sql` wakes it right away and
pg_cron retries every minute. Without the Firebase values below, push is off
and the rest of the app works as before.

1. In the Firebase console, create a project. Add an **Android app** with the
   package name `com.alzheimers.care` and download `google-services.json`.
   Copy these values from it into `config/staging.json`:

   | Config key | `google-services.json` field |
   |---|---|
   | `FIREBASE_API_KEY` | `client[0].api_key[0].current_key` |
   | `FIREBASE_APP_ID` | `client[0].client_info.mobilesdk_app_id` |
   | `FIREBASE_MESSAGING_SENDER_ID` | `project_info.project_number` |
   | `FIREBASE_PROJECT_ID` | `project_info.project_id` |

   The Gradle `google-services` plugin is not used, so the file itself does
   not go into the project.

2. In **Project settings > Service accounts**, generate a private key. Keep
   this file private; it never goes in the app or in Git.

3. Follow the migration checks in [Supabase setup](#supabase-setup), then apply
   migration `0024` and deploy the function:

   ```console
   npx supabase@latest db push
   npx supabase@latest secrets set FIREBASE_SERVICE_ACCOUNT="$(cat service-account.json)"
   npx supabase@latest secrets set PUSH_DISPATCH_SECRET=LONG_RANDOM_VALUE
   npx supabase@latest functions deploy send-notifications --no-verify-jwt
   ```

4. In the Supabase SQL Editor, tell the database where to send and the same
   secret:

   ```sql
   select vault.create_secret('https://YOUR_PROJECT_REF.supabase.co', 'memora_project_url');
   select vault.create_secret('LONG_RANDOM_VALUE', 'memora_push_dispatch_secret');
   ```

5. Rebuild the app. On the caregiver's **Profile** tab, the Notifications card
   checks each phone setting and has a **Send test alert** button.

SOS and safe-zone exits use the **Emergency alerts** channel, which plays the
alarm sound. Do Not Disturb lets alarms through by default. When the caregiver
grants Memora Do Not Disturb access from the card, the channel also overrides
Do Not Disturb when alarms are muted.

## ✅ Quality checks

Run these checks before opening a pull request or creating a release:

```console
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-fatal-infos
flutter test
```

Errors and warnings must be fixed. Informational notices, such as Flutter's
deprecation messages, do not fail the check.

The tests cover care actions, alerts, location agreement, map behavior, legal
pages, large text, contrast and navigation. They do not replace testing on real
phones or testing the database's access rules.

## 📦 Android builds

### Test on a phone

```console
flutter build apk --release --dart-define-from-file=config/staging.json
```

This APK is signed with the debug key of the computer that builds it. It is for
testing, not for Google Play. To update the app without uninstalling it, build
every test version with the same key.

### Google Play

**Read [docs/PLAY_STORE.md](docs/PLAY_STORE.md) first.** Google's policy on
tracking adults may not allow Memora, and an organization account may be
required. Having a signed build does not mean Google will approve the app.

1. Have the policy and terms reviewed, then complete `config/production.json`.
2. Build the public legal pages, put them on a public website, and add their
   addresses to the config:

   ```console
   node tool/build_legal_site.mjs config/production.json
   ```

3. Raise the number after `+` in the `version:` line of `pubspec.yaml`.
4. Build the signed app bundle:

   ```console
   powershell -ExecutionPolicy Bypass -File tool\build_play_release.ps1 -KeyProperties "C:\PRIVATE\memora-upload-key.properties"
   ```

   This checks the required settings and public pages before building. Do not
   run `flutter build appbundle` directly for Google Play: it skips these
   checks and, without the upload key settings, signs with the debug key.

Keep the upload key and its settings file outside the project, and back them up
in two safe, private places. Never commit or share them.

## 🗄️ Database migrations

| Migration | Purpose |
| --- | --- |
| `0001_core_schema.sql` | Core care, medication, location, alert, notification, audit, and RLS schema |
| `0002_trusted_actions.sql` | Trusted database actions for dose, SOS, and caregiver alert workflows |
| `0003_auth_profiles.sql` | Creates patient or caregiver records after Supabase sign-up |
| `0004_linked_profile_access.sql` | Allows linked users to read the profiles and device data they need |
| `0005_care_invitations.sql` | Secure patient invitation creation and caregiver acceptance |
| `0006_persist_care_actions.sql` | Persists medication creation, routine completion, location sharing, and safe-zone updates |
| `0007_caregiver_revocation.sql` | Lets a patient revoke caregiver access and records the action in the audit log |
| `0008_medication_deactivation.sql` | Safely deactivates medication schedules while preserving dose history |
| `0009_medication_editing.sql` | Allows authorized caregivers to update active medication details with an audit record |
| `0010_routine_management.sql` | Adds audited caregiver actions to create, edit, and deactivate routine schedules |
| `0011_emergency_contact_management.sql` | Adds validated and audited emergency-contact management through trusted functions |
| `0012_dose_status_corrections.sql` | Adds patient-authorized taken, skipped, and corrected dose transitions with idempotent events |
| `0013_restrict_direct_care_writes.sql` | Removes direct client writes that bypass validated and audited care-management functions |
| `0014_daily_dose_generation.sql` | Creates each day's doses for daily medication schedules and marks missed doses overdue with a caregiver alert |
| `0015_account_role_selection.sql` | Lets accounts created with Google choose patient or caregiver instead of defaulting to caregiver |
| `0016_location_tracking.sql` | Records patient locations, checks the safe zone, raises safe-zone exit and device-offline alerts, and lets caregivers create or move the safe zone |
| `0017_medication_time_updates.sql` | Lets caregivers change a medication's daily time and moves today's pending dose |
| `0018_profiles_and_account_deletion.sql` | Adds patient profile details, caregiver profiles, private profile photos (storage bucket and policies), and secure account deletion |
| `0019_safe_zone_attribution.sql` | Records who configured the active Home safe zone and when it was changed |
| `0020_scheduled_care_checks.sql` | Runs dose, overdue and phone-offline checks on the server every 5 minutes with pg_cron |
| `0021_low_battery_alerts.sql` | Alerts caregivers when the patient's phone battery drops to 15% or lower |
| `0022_location_trail.sql` | Returns the patient's recent positions so caregivers can see where they have been |
| `0023_medication_weekdays.sql` | Lets medicines run on chosen weekdays and stop on an end date; dose creation follows them |
| `0024_push_notifications.sql` | Saves caregiver notification tokens and prepares queued alerts for sending, with retries and a record of each attempt |
| `0025_past_locations.sql` | Adds locations recorded while offline to the trail without changing the patient's status or creating alerts, and records when sharing was turned on |

Never edit a migration that has already been applied to a shared environment.
Create a new numbered migration for every schema or policy change.

## 🚀 Production checklist

Before distributing Memora to real users:

- [ ] Get answers from Google Play about its tracking policy, the monitoring
      flag and the account type needed.
- [ ] Choose the publisher and a public support email, and have a lawyer review
      the policy, terms and consent by people with dementia.
- [ ] Save each person's agreement on the server, and ask existing users to agree.
- [ ] Decide how long to keep location history and technical records. Neither is
      deleted automatically. Account deletion removes a patient's location
      history, but some technical records remain.
- [ ] Publish the privacy and account deletion pages, and decide who handles
      requests.
- [ ] Apply and verify all migrations in a separate production Supabase project.
      Test access rules, backups and account deletion.
- [ ] Replace any exposed Firebase service account key, then set up and test
      push notifications with the app open, in the background and closed.
- [ ] Set up Google sign-in for production, including the SHA-1 values of both
      the upload key and Google's app signing key.
- [ ] Choose a map provider that suits the expected number of users.
- [ ] Add crash reporting, monitoring, support, and a plan for serious problems.
- [ ] Test accessibility, offline use, location and the full SOS process on
      real phones.
- [ ] Complete a security review before handling real health or location data.
- [ ] For iOS, add signing, the required privacy messages, push notification
      support if needed, and tests on real iPhones.

See [docs/PLAY_STORE.md](docs/PLAY_STORE.md) for the full Google Play checklist.

For the broader scope, architecture decisions, and release gates, see
[PLAN.md](PLAN.md).

## 📄 License

No open-source license has been declared. Unless a license is added, the source
code remains under its existing copyright terms.

The bundled Inter font has its own license, the
[SIL Open Font License 1.1](assets/fonts/Inter-LICENSE.txt).
