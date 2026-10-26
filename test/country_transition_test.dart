import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:findipro/services/country_transition_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('first detection is silent, travel changes immediately, notifications are limited to 24 hours', () async {
    final service = CountryTransitionService();
    final now = DateTime.utc(2026,10,14);
    expect(await service.updateCountry('UG',now:now),isNull);
    expect((await service.updateCountry('KE',now:now))!.notificationDue,isTrue);
    await service.markNotified(now:now);
    expect((await service.updateCountry('RW',now:now.add(const Duration(hours:23))))!.notificationDue,isFalse);
    expect((await service.updateCountry('TZ',now:now.add(const Duration(hours:25))))!.notificationDue,isTrue);
    expect(await service.updateCountry('TZ'),isNull);
  });
}
