import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../core/platform/platform_file_web.dart';
import '../core/utils/uuid_utils.dart';
import '../core/platform/image_preparation_web.dart';

/// Bounded browser storage; a quota error is surfaced before the draft is saved.
class DraftPhotoStore {
  Future<String> retain(File source,
      {required String actor, required String requestId}) async {
    if (actor.isEmpty || !UuidUtils.isValidUuid(requestId)) {
      throw ArgumentError('Invalid draft owner or request');
    }
    if (await source.length() > 12 * 1024 * 1024) {
      throw ArgumentError('Choose a smaller photograph');
    }
    final prepared = await preparePlatformImage(source, lowData: true);
    final bytes = await prepared.readAsBytes();
    if (bytes.length > 512 * 1024) {
      throw StateError('Choose a smaller photograph for your browser draft');
    }
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs
        .getKeys()
        .where((k) => k.startsWith(browserDraftPrefix))
        .fold<int>(0, (n, k) => n + (prefs.getString(k)?.length ?? 0));
    if (stored + base64Encode(bytes).length > 2800000) {
      throw StateError('Browser draft storage is full');
    }
    final key =
        '$browserDraftPrefix${UuidUtils.firebaseUidToUuid(actor)}/$requestId/${const Uuid().v4()}';
    if (!await prefs.setString(
        key,
        jsonEncode({
          'at': DateTime.now().toUtc().toIso8601String(),
          'bytes': base64Encode(bytes)
        }))) {
      throw StateError('Browser could not save this photograph');
    }
    return key;
  }

  Future<void> clearActor(String actor) async {
    if (actor.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final prefix =
        '$browserDraftPrefix${UuidUtils.firebaseUidToUuid(actor)}/';
    for (final key
        in prefs.getKeys().where((k) => k.startsWith(prefix)).toList()) {
      await prefs.remove(key);
    }
  }

  Future<void> expire({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    final clock = now ?? DateTime.now();
    for (final key in prefs
        .getKeys()
        .where((k) => k.startsWith(browserDraftPrefix))
        .toList()) {
      try {
        final at = DateTime.parse(jsonDecode(prefs.getString(key)!)['at']);
        final age = clock.difference(at);
        if (!age.isNegative && age <= const Duration(days: 7)) continue;
      } catch (_) {}
      await prefs.remove(key);
    }
  }
}
