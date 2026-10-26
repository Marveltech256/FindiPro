import 'package:shared_preferences/shared_preferences.dart';
import '../models/country_transition.dart';

class CountryTransitionService {
  Future<CountryTransition?> updateCountry(String code, {DateTime? now}) async {
    code = code.trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{2}$').hasMatch(code)) throw ArgumentError('Invalid country code');
    final prefs = await SharedPreferences.getInstance();
    final previous = prefs.getString('discovery_country');
    await prefs.setString('discovery_country', code);
    if (previous == null || previous == code) return null;
    final notified = prefs.getInt('country_change_notified_at');
    final due = notified == null || (now ?? DateTime.now()).millisecondsSinceEpoch-notified >= const Duration(hours:24).inMilliseconds;
    return CountryTransition(previous,code,notificationDue:due);
  }

  // Call only after notification delivery, not when a change is merely detected.
  Future<void> markNotified({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('country_change_notified_at',(now ?? DateTime.now()).millisecondsSinceEpoch);
  }
}
