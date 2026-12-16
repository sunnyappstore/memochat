import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/storage/token_storage.dart';

class ThemeCubit extends Cubit<ThemeMode> {
  final TokenStorage _tokenStorage;

  ThemeCubit(this._tokenStorage) : super(ThemeMode.light);

  Future<void> loadSavedTheme() async {
    final isDark = await _tokenStorage.isDarkMode();
    emit(isDark ? ThemeMode.dark : ThemeMode.light);
  }

  Future<void> toggleTheme() async {
    final nextDark = state != ThemeMode.dark;
    await _tokenStorage.setDarkMode(nextDark);
    emit(nextDark ? ThemeMode.dark : ThemeMode.light);
  }
}
