import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/l10n/app_localizations.dart';

/// Manages global app language (null = auto-detect system device language).
class LocaleCubit extends Cubit<Locale?> {
  static const _storageKey = 'memokernel_locale_code';

  LocaleCubit() : super(null) {
    _loadSavedLocale();
  }

  Future<void> _loadSavedLocale() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_storageKey);
    if (saved != null && saved.isNotEmpty) {
      final supported = AppLocalizations.supportedLanguages.any((l) => l.code == saved);
      if (supported) {
        emit(Locale(saved));
      }
    }
  }

  Future<void> setLocale(String? languageCode) async {
    final prefs = await SharedPreferences.getInstance();
    if (languageCode == null || languageCode.isEmpty) {
      await prefs.remove(_storageKey);
      emit(null);
      return;
    }
    await prefs.setString(_storageKey, languageCode);
    emit(Locale(languageCode));
  }
}
