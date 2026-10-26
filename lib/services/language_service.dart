import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/localization/app_strings.dart';

class LanguageService extends ChangeNotifier {
  static final LanguageService _instance = LanguageService._();
  factory LanguageService() => _instance;
  LanguageService._() {
    ready = _load();
  }
  LanguageService.forTesting() {
    ready = _load();
  }
  late final Future<void> ready;
  static const codes = ['en', 'fr', 'pt', 'sw'];
  static const _key = 'user_selected_language_code';
  String _code = 'en';
  String get currentCode => _code;
  Locale get currentLocale => Locale(_code);
  AppLanguage get currentLanguage =>
      supportedLanguages.firstWhere((l) => l.code == _code);
  List<AppLanguage> get supportedLanguages => AppStrings.supportedLanguages
      .where((l) => codes.contains(l.code))
      .toList();
  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final code = prefs.getString(_key);
      if (codes.contains(code)) {
        _code = code!;
        Intl.defaultLocale = _code;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> setLanguage(String code) async {
    if (!codes.contains(code)) throw ArgumentError('Unsupported app language');
    await ready;
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(_key, code)) {
      throw StateError('Language could not be saved');
    }
    _code = code;
    Intl.defaultLocale = code;
    notifyListeners();
  }

  String tr(String key) => AppStrings.get(key, lang: _code);
}
