class CountryTransition {
  final String previousCountry;
  final String country;
  final bool notificationDue;
  const CountryTransition(this.previousCountry, this.country, {required this.notificationDue});
}
