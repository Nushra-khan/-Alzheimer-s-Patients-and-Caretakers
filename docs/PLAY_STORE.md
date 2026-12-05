# Publishing Memora on Google Play

Based on Google's pages as read on 30 November 2026. Google changes its rules
often, so check the linked pages and Play Console again before submitting.
This is not legal advice. Memora handles health information and precise
location, so ask a qualified lawyer to review the privacy policy and terms.

## 1. Settle these first

### Tracking an adult may not be allowed

Google's [stalkerware policy](https://support.google.com/googleplay/android-developer/answer/9888380?hl=en)
only names parents monitoring their children and companies monitoring
employees as acceptable. It says such apps "cannot be used to track anyone
else (a spouse, for example) even with their knowledge and permission,
regardless if persistent notification is displayed."

The pages we read do not mention caregivers, dementia care or family location
sharing that the person starts themselves. Google's
[foreground service page](https://support.google.com/googleplay/android-developer/answer/13392821?hl=en)
does list user-initiated location sharing as a use case, but that does not
override the stalkerware policy. **Do not assume Memora is allowed.**

1. Before investing in a release, ask Google Play policy support, and keep
   its answer. An answer may still not guarantee approval.
2. Describe the app honestly: the patient turns on sharing, sees a
   notification while it is on, can stop it at any time, and chooses their
   caregivers. Include that some patients have dementia and may need help to
   understand and agree.
3. Never market Memora as a way to track, monitor or watch someone, and never
   hide features to get approval.
4. If Google says no, consider publishing a version without live location,
   location history or safe zones. That version would also need its location
   permissions, disclosures and policy text removed.

**Monitoring flag:** it has not been added. Declaring it makes the stalkerware
policy apply, and Google's pages disagree about it. The
[help page](https://support.google.com/googleplay/android-developer/answer/12955211?hl=en)
shows a `<meta-data>` tag with `child_monitoring`, `enterprise_management` or
`other`, while the
[Android reference](https://developer.android.com/guide/topics/manifest/application-element)
shows an `<application>` attribute with `parental_control`,
`enterprise_management` or `other`. With `other`, Google decides whether the
app qualifies for an exemption. Ask about this too. Do not use
`child_monitoring`, `parental_control` or `enterprise_management`, because
they do not describe Memora.

### You may need an organization account

Google requires an
[organization account](https://support.google.com/googleplay/android-developer/answer/13634885?hl=en)
for "health apps, such as medical apps and human subjects research apps". It
does not say exactly which health apps this covers. Organization accounts need
a D-U-N-S number. Confirm this **before paying for an account**. The
publisher's name, the Play developer name and the legal documents should match.

A [new personal account](https://support.google.com/googleplay/android-developer/answer/14151465?hl=en)
(created after 13 November 2023), if one is allowed, also needs a closed test
with at least 12 testers who stay opted in for 14 days in a row.

### Still missing before real patients use it

- [ ] Choose the publisher and a public support email that someone checks.
- [ ] Get legal advice on consent by people with dementia, who may decide for
      them, health data, location data and the countries you will launch in.
- [ ] Keep a record on the server of who agreed to which terms, policy and
      location explanation, and when. Today the app asks for agreement but
      does not save agreement to the terms and policy. Agreement to location
      sharing is saved only on that phone.
- [ ] Ask existing users to agree too. The new checkbox is only shown when an
      account is created.
- [ ] Decide how long to keep location history and technical records. Neither
      is deleted automatically, and some technical records stay after an
      account is deleted. Update the database and the policy together.
- [ ] Decide who handles deletion requests, how they check who is asking, and
      how quickly they reply.
- [ ] Replace the Firebase key that was exposed, and finish and test push
      notifications. Until then, do not advertise alerts when the app is
      closed.
- [ ] Use a separate production Supabase project with every migration applied.
      Test backups, deletion and access rules, and get a security review.
- [ ] Check the [OpenStreetMap tile policy](https://operations.osmfoundation.org/policies/tiles/)
      and choose a map provider suited to the expected number of users.
- [ ] Check that each Android permission is needed, including ones added by
      packages (such as biometrics). Google says health apps should not request
      permissions they do not need.

## 2. What is already prepared

| Item | Status |
|---|---|
| App ID | `com.alzheimers.care`. It cannot be changed after publishing. |
| Target Android version | API 36, as [required since 31 August 2026](https://support.google.com/googleplay/android-developer/answer/11926878?hl=en). Check again before uploading. |
| Privacy policy and terms | In the app, before and after login. Drafts until the publisher, email and date are set. |
| Account deletion | In the app, plus a web page ready to build and publish. |
| Location explanation | Shown before Android asks for permission. Location is never collected before the patient agrees on that phone. |
| Medical disclaimer | In the app and in the terms. Also add it to the store description. |
| Device backups | Turned off for Memora's private data. |
| Signing | Play Store builds use a separate upload key. Test builds keep the debug key. |

## 3. Publish the legal pages

1. Review `assets/legal/privacy.md` and `assets/legal/terms.md` with a lawyer.
   The app and the website both use these files.
2. Create `config/production.json`. Git ignores it. **Never put a private key,
   service-role key or other secret in it:** its values can end up in the app.

   ```json
   {
     "SUPABASE_URL": "https://YOUR_PRODUCTION_PROJECT.supabase.co",
     "SUPABASE_PUBLISHABLE_KEY": "YOUR_PUBLISHABLE_KEY",
     "GOOGLE_WEB_CLIENT_ID": "YOUR_WEB_CLIENT_ID",
     "FIREBASE_API_KEY": "",
     "FIREBASE_APP_ID": "",
     "FIREBASE_MESSAGING_SENDER_ID": "",
     "FIREBASE_PROJECT_ID": "",
     "PUBLISHER_NAME": "The exact legal name",
     "SUPPORT_EMAIL": "A public email address",
     "LEGAL_EFFECTIVE_DATE": "1 January 2027",
     "PRIVACY_POLICY_URL": "",
     "ACCOUNT_DELETION_URL": ""
   }
   ```

3. Build the pages:

   ```console
   node tool/build_legal_site.mjs config/production.json
   ```

4. Put the files from `build/legal_site` on a public website. Anyone must be
   able to open them without signing in, from any country. They cannot be PDFs
   or editable documents
   ([User Data policy](https://support.google.com/googleplay/android-developer/answer/10144311?hl=en)).
5. Add the addresses of `privacy.html` and `delete-account.html` to the config
   and to Play Console. Google requires
   [deletion both in the app and on the web](https://support.google.com/googleplay/android-developer/answer/13327111?hl=en).

## 4. Build the app bundle

Google Play needs an app bundle (`.aab`), not the APK used for testing.

1. Raise the number after `+` in `version:` in `pubspec.yaml` before every
   upload, for example `1.0.0+2`.
2. Run the tests, then build:

   ```console
   flutter test
   powershell -ExecutionPolicy Bypass -File tool\build_play_release.ps1 -KeyProperties "C:\PRIVATE\memora-upload-key.properties"
   ```

   Add `-Flutter C:\flutter\bin\flutter.bat` if Flutter is not on your PATH.
3. Upload `build/app/outputs/bundle/release/app-release.aab` to **internal
   testing** first.
4. Turn on Play App Signing. Then add **both** certificates' SHA-1 values to
   the Android OAuth client settings in Google Cloud (a separate client for
   each, if needed): the upload key and Google's app signing key. Otherwise,
   native Google sign-in can fail in the Play Store version.

**Back up the upload key and its settings file in two safe, private places.**
Anyone who has both can sign uploads as you. Never add them to Git, email or
chat. If a key is lost or exposed, ask for an upload key reset in Play Console.

A phone with a test build must remove it before installing the Play Store
version, because the signing keys are different. Online account data is not
affected.

## 5. Play Console forms

### Store listing

Short description (80 characters maximum):

> Medicine reminders, SOS and care tools for people with dementia and carers.

Use this as a starting point. **Remove anything that does not work in the
version you upload.**

> Memora helps people living with memory loss and the caregivers they choose
> manage everyday care together.
>
> • See today's medicines and routines, and get reminders on the patient's phone
> • Record medicines as taken or skipped
> • Send an SOS alert in the app, or call an emergency contact
> • Keep a Medical ID to show someone who is helping
> • Patients can choose to share their location with linked caregivers. A
>   notification shows while sharing is on, and they can stop at any time.
> • See the shared location and get safe-zone alerts in the app
>
> Memora is not a medical device and does not diagnose, treat, cure, or prevent any medical condition.
> Always consult a healthcare professional for medical advice, diagnosis, or
> treatment. Memora is not an emergency service. In an emergency, call your
> local emergency number.

Check Play Console for the current icon, feature graphic and screenshot sizes.
Use made-up people in every image, and make sure images show only features that
work.

### Data safety (draft answers)

Check every answer against the exact build, its packages and Google's
definitions. Include collection done by Supabase, Google sign-in, Firebase and
OpenStreetMap. The form, the app and the privacy policy must agree.

| Data | In Memora |
|---|---|
| Name, email, user ID | Account and app features |
| Phone number, address, other details | Optional profile information |
| Health information | Patient details, medicines, doses, routines |
| Precise location | Optional. Sharing with caregivers and adding it to SOS texts each need their own agreement. Up to 12 hours of unsent locations are encrypted on the phone and sent later. |
| Approximate location | Check the rules for reduced-accuracy permission and the map area sent to OpenStreetMap |
| Photos | Optional profile photo |
| Other people's details | Emergency contacts and doctor, typed in by a user. Memora does not read the phone's contacts. |
| App activity | Care actions, alerts and responses. Check which Google categories fit. |
| Device or other IDs | Push notification ID, when push is set up. Check Firebase's current data list. |
| Battery level | Sent with location. Check which Google category fits. |

- **Encrypted while being sent:** yes for the app's configured HTTPS services;
  check every package. Text messages sent from the phone's own app are
  separate. They can include a location if the patient has agreed and taps
  Send. Memora does not request `SEND_SMS`.
- **Users can request deletion:** yes, in the app and on the web page. Explain
  which records are kept.
- **Sold or used for ads:** no.
- **Shared:** use Google's definitions. Service providers and sharing that a
  user starts can have exceptions. Check OpenStreetMap carefully, because its
  servers receive the viewer's internet address and map area.

### Other forms

- **Health apps declaration:** required even for a
  [closed test](https://support.google.com/googleplay/android-developer/answer/14738291?hl=en).
  Review *Diseases and Conditions Management*, *Healthcare Services and
  Management*, and *Medication and Treatment Management*. Choose *Medical
  Device Apps* only if the app is regulated as one. Ask a lawyer about this.
- **Location foreground service:** review *Background Location Updates:
  User-initiated location sharing*. Explain what stops working for the user if
  sharing is delayed or interrupted. The
  [required video](https://support.google.com/googleplay/android-developer/answer/13392821?hl=en)
  should show the patient opening Settings, turning on **Share location**,
  reading the explanation, tapping **I agree**, allowing location, seeing the
  notification and turning sharing off. Check whether safe zones also need the
  geofencing declaration and a separate video. The app does not request
  `ACCESS_BACKGROUND_LOCATION`.
- **Exact alarms:** the app uses `SCHEDULE_EXACT_ALARM` for medicine reminders
  when the user allows it. Check the current policy and any declaration.
- **App access:** give reviewers working patient and caregiver test accounts
  that are linked and contain only made-up data. Explain each step, including
  SOS. Never use a real patient's account, or the demo password in this
  repository, for a public production project.
- **Target audience:** adults aged 18 and over.
- **Ads:** none.
- **Content rating, government apps, financial features** and any other form
  Play Console shows: answer them for the exact version being uploaded.
- **Developer verification:** finish identity checks and
  [register the app](https://support.google.com/googleplay/android-developer/answer/17134731?hl=en).

## 6. Final checks

- [ ] Google has answered the stalkerware, monitoring flag and account-type
      questions.
- [ ] A lawyer has reviewed the policy, terms, consent and launch countries.
- [ ] Both public pages open on a phone that is not signed in, and the support
      email works.
- [ ] Sign-up, Google sign-in, linking, removing a caregiver, reminders, SOS,
      location on and off, safe zones and account deletion work in the version
      installed **from Google Play**.
- [ ] The location explanation appears before Android's permission request on
      a new phone, and **Not now** leaves location sharing off. The same is
      true for **Add location to SOS texts**.
- [ ] SOS texts show the right location, or say that it is old or unavailable.
      Locations saved offline appear on the trail later without false alerts.
- [ ] Tested with large text, TalkBack, no internet and low battery, and on
      several phones.
- [ ] Crash reporting, monitoring, support and a plan for serious problems are
      ready. Add any new data collection to the policy and Data safety form.
- [ ] Internal testing, then closed testing, then a small staged release.
