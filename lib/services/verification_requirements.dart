/// Configurable FindiPro review policy, not a statement of legal requirements.
/// Country is the saved service country, never IP location or nationality.
class VerificationRequirements {
  final String countryCode;
  final String identityLabel;
  final String businessGuidance;
  const VerificationRequirements(
      this.countryCode, this.identityLabel, this.businessGuidance);
  static VerificationRequirements forCountry(String? code) {
    final country = (code ?? '').trim().toUpperCase();
    final identity = switch (country) {
      'UG' => 'National ID or passport (Uganda service area)',
      'KE' => 'National ID or passport (Kenya service area)',
      _ => 'Government-issued identity document or passport',
    };
    return VerificationRequirements(country, identity,
        'Business registration or relevant professional credentials may be reviewed separately where appropriate. Identity approval does not certify a business or professional licence.');
  }

  String get guidance =>
      '$identityLabel. Upload a readable identity page/front; add the reverse if the document is two-sided. $businessGuidance';
}
