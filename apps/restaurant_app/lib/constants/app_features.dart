/// Switches for parts of the UI that are built but not offered yet.
abstract final class AppFeatures {
  /// Tax ID and business registration number, in onboarding and Business
  /// Profile. Hidden because we do not collect them yet; set to true to bring
  /// both back. Values already saved are kept while hidden.
  static const collectTaxAndRegistrationIds = false;
}
