import 'package:intl/intl.dart';
import '../core/config/country_config.dart';

/// Formatting only: this never converts currencies or initiates payment.
class MarketplaceFormat {
  static const timezones = {
    'UG': 'Africa/Kampala',
    'KE': 'Africa/Nairobi',
    'TZ': 'Africa/Dar_es_Salaam',
    'RW': 'Africa/Kigali',
    'NG': 'Africa/Lagos',
    'GH': 'Africa/Accra',
    'ZA': 'Africa/Johannesburg',
    'US': 'America/New_York',
    'GB': 'Europe/London'
  };
  static const zeroDecimals = {'UGX', 'RWF', 'XAF', 'XOF', 'JPY'};
  static String money(num amount, String currency, {String? locale}) {
    if (!amount.isFinite) throw ArgumentError('Invalid amount');
    final code = currency.trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(code)) {
      throw ArgumentError('Invalid currency');
    }
    return NumberFormat.currency(
            locale: locale ?? Intl.defaultLocale ?? 'en',
            name: code,
            symbol: code,
            decimalDigits: zeroDecimals.contains(code) ? 0 : 2)
        .format(amount);
  }

  static String phone(String input, String? countryCode) {
    var value = input.trim().replaceAll(RegExp(r'[\s()\-]'), '');
    if (value.startsWith('00')) value = '+${value.substring(2)}';
    if (value.startsWith('+')) {
      if (!RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(value)) {
        throw ArgumentError('Use an international phone number');
      }
      return value;
    }
    if (!CountryConfig.isSupported(countryCode)) {
      throw ArgumentError('Include the international country code');
    }
    final prefix = CountryConfig.getCountry(countryCode).phonePrefix;
    if (value.startsWith('0')) value = value.substring(1);
    final result = prefix + value;
    final lengths = {
      'UG': 9,
      'KE': 9,
      'TZ': 9,
      'RW': 9,
      'GH': 9,
      'NG': 10,
      'ZA': 9
    };
    if (!RegExp(r'^[0-9]+$').hasMatch(value) ||
        (lengths.containsKey(countryCode) &&
            value.length != lengths[countryCode]) ||
        !RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(result)) {
      throw ArgumentError('Check the phone number and country code');
    }
    return result;
  }

  static String addressLabel(String? country) =>
      switch (country?.toUpperCase()) {
        'KE' => 'Estate / village, ward, town / county',
        'UG' => 'Village / neighborhood, town / district',
        'TZ' => 'Street / village, ward, district',
        'RW' => 'Village, cell / sector, district',
        _ => 'Neighborhood / village, city / district, region'
      };
}
