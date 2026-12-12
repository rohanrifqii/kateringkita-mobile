// pengatur tema gelap (dark mode) & terang (light mode) di seluruh app
// pilihannya ikut disimpen ke SharedPreferences biar gak kereset pas app ditutup

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/app_colors.dart';

// provider tema yang nyimpen status dark mode dan ngabarin semua layar tiap berubah
class ThemeProvider extends ChangeNotifier {
  // kunci penyimpanan pilihan tema di memori lokal HP
  static const String prefKey = 'app_pref_dark';

  // status mode gelap yang lagi aktif sekarang
  bool _isDarkMode;
  // getter buat ngecek app lagi mode gelap apa terang
  bool get isDarkMode => _isDarkMode;

  // ubah boolean jadi ThemeMode yang dimengerti MaterialApp
  ThemeMode get themeMode => _isDarkMode ? ThemeMode.dark : ThemeMode.light;

  // pas provider dibuat, langsung sinkronin warna global pakai tema awal
  ThemeProvider({bool initialDark = false}) : _isDarkMode = initialDark {
    AppColors.isDarkMode = initialDark;
  }

  // ganti mode gelap/terang, simpan ke HP, lalu suruh semua layar ganti baju
  Future<void> setDarkMode(bool value) async {
    // kalo statusnya udah sama ya gak usah capek-capek update lagi
    if (_isDarkMode == value && AppColors.isDarkMode == value) return;
    _isDarkMode = value;
    AppColors.isDarkMode = value;
    // tunggu pilihan tema kelar disimpen ke memori HP biar awet
    await SharedPreferencesAsync().setBool(prefKey, value);
    // sesuaikan juga warna status bar & navigation bar HP
    _updateSystemOverlay();
    // teriak ke seluruh halaman biar temanya langsung berubah barengan
    notifyListeners();
  }

  // atur warna ikon status bar atas & nav bar bawah biar tetap kebaca di gelap/terang
  void _updateSystemOverlay() {
    SystemChrome.setSystemUIOverlayStyle(
      SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness:
            _isDarkMode ? Brightness.light : Brightness.dark,
        statusBarBrightness:
            _isDarkMode ? Brightness.dark : Brightness.light,
        systemNavigationBarColor:
            _isDarkMode ? AppColors.darkBackground : AppColors.lightBackground,
        systemNavigationBarIconBrightness:
            _isDarkMode ? Brightness.light : Brightness.dark,
      ),
    );
  }
}
