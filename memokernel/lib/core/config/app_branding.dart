/// Single source of truth for MemoKernel brand identity, external URLs,
/// and RevenueCat billing configuration.
/// Update values here to rebrand or point to a new environment across the entire app.
abstract final class AppBranding {
  static const String appName = 'MemoKernel';
  static const String appTagline = 'AI Second Brain';
  static const String appSubtitle = 'Persistent Memory · Reminders · Vault';
  static const String supportEmail = 'robiulsunyemon@gmail.com';
  static const String websiteUrl = 'https://memokernel.vercel.app';
  static const String privacyPolicyUrl = '$websiteUrl/privacy';
  static const String termsOfServiceUrl = '$websiteUrl/terms';
  static const String telegramBotUsername = 'memokernel_2026_bot';

  // RevenueCat Configuration (override via --dart-define in release builds)
  static const String revenueCatAndroidApiKey = String.fromEnvironment(
    'RC_ANDROID_API_KEY',
    defaultValue: 'test_OUbaswcnmkgWimEVxGNfqxbCJmh',
  );
  static const String revenueCatIosApiKey = String.fromEnvironment(
    'RC_IOS_API_KEY',
    defaultValue: 'test_OUbaswcnmkgWimEVxGNfqxbCJmh',
  );
  static const String revenueCatEntitlementId = 'MemoKernel Pro';

  // Google Sign-In Web OAuth Client ID (passed as serverClientId to receive idToken on Android)
  static const String googleServerClientId = String.fromEnvironment(
    'GOOGLE_SERVER_CLIENT_ID',
    defaultValue: '',
  );
}
