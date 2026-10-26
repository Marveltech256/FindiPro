import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AccountSnapshotStore {
  static String key(String actor, String scope) =>
      'market_cache_${sha256.convert(utf8.encode(actor))}_${sha256.convert(utf8.encode(scope))}';
  Future<void> save(String actor, String scope, Object value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        key(actor, scope),
        jsonEncode(
            {'at': DateTime.now().toUtc().toIso8601String(), 'value': value}));
  }

  Future<dynamic> load(String actor, String scope) async {
    final prefs = await SharedPreferences.getInstance();
    final k = key(actor, scope);
    final raw = prefs.getString(k);
    if (raw == null) return null;
    try {
      final row = jsonDecode(raw);
      final age = DateTime.now().toUtc().difference(DateTime.parse(row['at']));
      if (age.isNegative || age > const Duration(days: 1)) {
        await prefs.remove(k);
        return null;
      }
      return row['value'];
    } catch (_) {
      await prefs.remove(k);
      return null;
    }
  }

  Future<void> clearActor(String actor) async {
    final prefs = await SharedPreferences.getInstance();
    final prefix = 'market_cache_${sha256.convert(utf8.encode(actor))}_';
    for (final key in prefs.getKeys().where((k) => k.startsWith(prefix))) {
      await prefs.remove(key);
    }
  }

  Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    for (final k
        in prefs.getKeys().where((k) => k.startsWith('market_cache_'))) {
      await prefs.remove(k);
    }
  }
}
