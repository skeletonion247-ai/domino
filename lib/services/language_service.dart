import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Simple language controller for the Domino app.
///
/// English is the default. Arabic (`ar`) is available as a second language.
/// The choice is persisted in [SharedPreferences] and broadcast through
/// [isArabic] so the UI rebuilds when it changes.
class LanguageService extends ChangeNotifier {
  LanguageService._();
  static final LanguageService instance = LanguageService._();

  static const _key = 'app_language';
  bool _isArabic = false;

  bool get isArabic => _isArabic;
  Locale get locale => _isArabic ? const Locale('ar') : const Locale('en');

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _isArabic = prefs.getString(_key) == 'ar';
    notifyListeners();
  }

  Future<void> setArabic(bool value) async {
    _isArabic = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, value ? 'ar' : 'en');
    notifyListeners();
  }

  Future<void> toggle() => setArabic(!_isArabic);
}