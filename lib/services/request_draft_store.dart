import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Account/provider-scoped on-device drafts, retained for seven days.
/// No automatic network submission. The caller must keep a stable request UUID.
class RequestDraftStore {
  final Future<SharedPreferences> Function() preferences;
  final DateTime Function() clock;
  RequestDraftStore(
      {Future<SharedPreferences> Function()? preferences,
      DateTime Function()? clock})
      : preferences = preferences ?? SharedPreferences.getInstance,
        clock = clock ?? DateTime.now;
  String _key(String actor, String provider) {
    if (actor.trim().isEmpty || provider.trim().isEmpty) {
      throw ArgumentError('Draft owner required');
    }
    return 'service_draft_v2_${sha256.convert(utf8.encode(actor))}_${sha256.convert(utf8.encode(provider))}';
  }

  Future<Map<String, dynamic>?> load(String actor, String provider) async {
    final prefs = await preferences();
    final key = _key(actor, provider);
    final raw = prefs.getString(key);
    if (raw == null) return null;
    try {
      final value = jsonDecode(raw) as Map<String, dynamic>;
      final saved = DateTime.parse(value['saved_at']);
      final age = clock().toUtc().difference(saved);
      if (age.isNegative || age > const Duration(days: 7)) {
        await prefs.remove(key);
        return null;
      }
      return Map<String, dynamic>.from(value['data']);
    } catch (_) {
      await prefs.remove(key);
      return null;
    }
  }

  Future<void> save(
      String actor, String provider, Map<String, dynamic> data) async {
    final raw = jsonEncode(
        {'saved_at': clock().toUtc().toIso8601String(), 'data': data});
    if (raw.length > 24000) throw ArgumentError('Draft too large');
    if (!await (await preferences()).setString(_key(actor, provider), raw)) {
      throw StateError('Draft could not be saved');
    }
  }

  Future<void> clear(String actor, String provider) async {
    await (await preferences()).remove(_key(actor, provider));
  }

  Future<void> clearActor(String actor) async {
    final prefs = await preferences();
    final prefix = 'service_draft_v2_${sha256.convert(utf8.encode(actor))}_';
    for (final key in prefs.getKeys().where((k) => k.startsWith(prefix))) {
      await prefs.remove(key);
    }
  }

  Future<void> clearAll() async {
    final prefs = await preferences();
    for (final key
        in prefs.getKeys().where((k) => k.startsWith('service_draft_v2_'))) {
      await prefs.remove(key);
    }
  }
}
