class LegalLinks {
  const LegalLinks._();

  /// The App Store edition is built with pages of its own: these two describe
  /// every Sozo app and lead to their downloads.
  static const String terms = String.fromEnvironment(
    'SOZO_TERMS_URL',
    defaultValue: 'https://sozo.azamov.me/terms/',
  );
  static const String privacy = String.fromEnvironment(
    'SOZO_PRIVACY_URL',
    defaultValue: 'https://sozo.azamov.me/privacy/',
  );
}
