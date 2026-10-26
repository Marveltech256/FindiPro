import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';

class SavedProviderService {
  final String? Function() _currentUserId;

  SavedProviderService({String? Function()? currentUserId})
      : _currentUserId =
            currentUserId ?? (() => FirebaseAuth.instance.currentUser?.uid);

  String get _key {
    final uid = _currentUserId();
    return uid == null ? 'saved_providers:guest' : 'saved_providers:user:$uid';
  }

  Future<List<String>> getSavedIds() async {
    final key = _key;
    final prefs = await SharedPreferences.getInstance();
    // The old shared key has no reliable owner; do not attribute it to whoever
    // signs in next. Leave it untouched rather than leaking another user's list.
    return prefs.getStringList(key) ?? [];
  }

  Future<void> toggle(String id) async {
    if (id.trim().isEmpty) return;
    final key = _key;
    final prefs = await SharedPreferences.getInstance();
    final ids = List<String>.from(prefs.getStringList(key) ?? []);

    if (ids.contains(id)) {
      ids.remove(id);
    } else {
      ids.add(id);
    }

    await prefs.setStringList(key, ids);
  }
}
