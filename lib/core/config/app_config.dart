class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );

  /// OAuth client ID of the "Web application" client in Google Cloud. When
  /// set, Android uses the native Google account picker; otherwise Google
  /// sign-in falls back to the browser flow.
  static const googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
  );
  static const careTimezone = String.fromEnvironment(
    'CARE_TIMEZONE',
    defaultValue: 'Asia/Kolkata',
  );

  /// Firebase Android app values, from google-services.json. Used only for
  /// caregiver push notifications; when missing, push is turned off and the
  /// rest of the app works as before.
  static const firebaseApiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const firebaseAppId = String.fromEnvironment('FIREBASE_APP_ID');
  static const firebaseMessagingSenderId = String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
  );
  static const firebaseProjectId = String.fromEnvironment(
    'FIREBASE_PROJECT_ID',
  );

  static bool get hasFirebaseConfiguration =>
      firebaseApiKey.trim().isNotEmpty &&
      firebaseAppId.trim().isNotEmpty &&
      firebaseMessagingSenderId.trim().isNotEmpty &&
      firebaseProjectId.trim().isNotEmpty;

  /// Shown in the privacy policy and terms. The name should match the
  /// developer name on Google Play. All three are public.
  static const publisherName = String.fromEnvironment('PUBLISHER_NAME');
  static const supportEmail = String.fromEnvironment('SUPPORT_EMAIL');
  static const legalEffectiveDate = String.fromEnvironment(
    'LEGAL_EFFECTIVE_DATE',
  );

  static bool get hasLegalDetails =>
      publisherName.trim().isNotEmpty &&
      supportEmail.trim().isNotEmpty &&
      legalEffectiveDate.trim().isNotEmpty;

  static bool get hasSupabaseConfiguration =>
      supabaseUrl.trim().isNotEmpty && supabasePublishableKey.trim().isNotEmpty;

  const AppConfig._();
}
