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

## 💜 What is implemented

### Patient experience

- Email/password sign-up and login
- Google sign-in through Supabase Auth
- Daily medication schedule with dose reporting
- Daily routines with completion tracking
- SOS alert creation
- Optional location sharing
- Caregiver invitation creation
- Account settings and sign-out

### Caregiver experience

- Secure connection to a patient using an invitation code
- Patient status dashboard
- Medication and routine overview
- Medication schedule creation
- Alert acknowledgement and resolution
- Shared-location and safe-zone view
- Safe-zone radius updates
- Caregiver profile and emergency-contact view

### Platform and data

- Supabase Authentication and PostgreSQL persistence
- Row Level Security policies for patient/caregiver access
- Realtime refreshes for patient, medication, routine, location, and alert data
- Database-backed invitation, SOS, dose, routine, and safe-zone actions
- Separate debug fallback data when Supabase configuration is omitted
- Android and iOS app icons and OAuth callback handling

## ✨ Technology

| Area | Technology |
| --- | --- |
| Client | Flutter and Dart |
| State management | Riverpod |
| Navigation | GoRouter |
| Backend | Supabase Auth, PostgreSQL, PostGIS, and Realtime |
| Security | Supabase Row Level Security and database functions |
| Tests | Flutter test |

## 🗂️ Project structure

```text
lib/
  app/                    Theme and routing
  core/
    config/               Build-time configuration
    models/               Domain models
    providers/            Session and care state
    repositories/         Repository contract and Supabase implementation
  features/
    auth/                 Login and sign-up
    patient/              Today, SOS, and settings
    caregiver/            Dashboard, location, alerts, schedules, and profile
supabase/
  migrations/             Schema, RLS policies, functions, and persisted actions
assets/branding/          Memora icon assets
test/                     Provider and widget tests
```

## 🛠️ Prerequisites

- Flutter SDK compatible with Dart `^3.12.2`
- Android Studio or Xcode for mobile builds
- A Supabase project
- Node.js/npm for running the Supabase CLI with `npx`
- Windows Developer Mode when building Flutter plugins on Windows

Verify the local toolchain:

```console
flutter doctor
flutter pub get
```

## 🟣 Supabase setup

Use a separate Supabase project for each environment. Never place the service
role key in the Flutter app or commit it to source control.

1. Sign in and link this repository to the intended Supabase project:

   ```console
   npx supabase@latest login
   npx supabase@latest link --project-ref YOUR_PROJECT_REF
   ```

2. Check the pending migrations, then apply them:

   ```console
   npx supabase@latest db push --dry-run
   npx supabase@latest db push
   npx supabase@latest migration list
   ```

   The remote column in `migration list` should contain every local migration
   from `0001` through `0023`.

3. Check the resulting database schema:

   ```console
   npx supabase@latest db lint --linked
   ```

4. In the Supabase dashboard, copy the project URL and the public publishable
   key from the project's API settings. Do not use the secret or service-role
   key.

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

## 🔔 Push notifications (caregivers, Android)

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

3. Apply the migration and deploy the function:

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
flutter analyze
flutter test
```

Build an Android APK with staging configuration:

```console
flutter build apk --release --dart-define-from-file=config/staging.json
```

For Google Play, create an app bundle instead:

```console
flutter build appbundle --release --dart-define-from-file=config/production.json
```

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

Never edit a migration that has already been applied to a shared environment.
Create a new numbered migration for every schema or policy change.

## 🚀 Production checklist

Before distributing Memora to real users:

- Apply and verify all migrations in a dedicated production Supabase project.
- Confirm RLS policies using separate patient and caregiver test accounts.
- Configure production Google OAuth credentials and redirect URLs.
- Add production Android signing and iOS distribution configuration.
- Replace the placeholder package/bundle identifiers where required.
- Add crash reporting, operational monitoring, and a support contact.
- Implement and verify push-notification delivery for background alerts.
- Complete privacy, consent, data-retention, account-deletion, and incident-response policies.
- Test accessibility, offline/error states, and the full SOS workflow on real devices.
- Perform a security review before handling real health or precise-location data..

For the broader scope, architecture decisions, and release gates, see
[PLAN.md](PLAN.md).

## 📄 License

No open-source license has been declared. Unless a license is added, the source
code remains under its existing copyright terms.
