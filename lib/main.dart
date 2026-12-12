// pintu masuk utama pas app KateringKita pertama kali dibuka
// ngurusin setup awal tema & provider global sebelum UI jalan ke SplashScreen (gate server MySQL)

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/app_colors.dart';
import 'core/app_router.dart';
import 'core/app_theme.dart';
import 'providers/cart_provider.dart';
import 'providers/theme_provider.dart';

// fungsi paling awal yang jalan duluan pas aplikasi di-launch
void main() async {
  // wajib dipanggil dulu biar fitur native & async bisa jalan sebelum runApp
  WidgetsFlutterBinding.ensureInitialized();

  // cek di storage lokal, terakhir user pakai dark mode apa enggak
  final prefs = SharedPreferencesAsync();
  final isDarkInitial = await prefs.getBool(ThemeProvider.prefKey) ?? false;
  // langsung sinkronin warna global biar layar gak kedip putih pas dibuka
  AppColors.isDarkMode = isDarkInitial;

  // atur warna status bar atas & tombol navigasi bawah sesuai tema awal
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness:
          isDarkInitial ? Brightness.light : Brightness.dark,
      statusBarBrightness:
          isDarkInitial ? Brightness.dark : Brightness.light,
      systemNavigationBarColor:
          isDarkInitial ? AppColors.darkBackground : AppColors.lightBackground,
      systemNavigationBarIconBrightness:
          isDarkInitial ? Brightness.light : Brightness.dark,
    ),
  );

  // jalanin app dan bungkus pakai MultiProvider biar state global bisa diakses di mana aja
  runApp(
    MultiProvider(
      providers: [
        // provider buat ngatur ganti-ganti tema gelap/terang
        ChangeNotifierProvider(
          create: (_) => ThemeProvider(initialDark: isDarkInitial),
        ),
        // provider buat ngurus isi keranjang belanja
        ChangeNotifierProvider(create: (_) => CartProvider()),
      ],
      child: const KateringKitaApp(),
    ),
  );
}

// widget akar aplikasi yang megang konfigurasi tema dan rute halaman
class KateringKitaApp extends StatelessWidget {
  const KateringKitaApp({super.key});

  // rakit MaterialApp utama dan pantau perubahan tema secara live
  @override
  Widget build(BuildContext context) {
    // dengerin ThemeProvider, tiap dark mode berubah layar ini otomatis rebuild
    final themeProvider = context.watch<ThemeProvider>();
    // pastiin flag warna global ikut ke-update bareng provider
    AppColors.isDarkMode = themeProvider.isDarkMode;

    // konfigurasi utama app: judul, tema terang/gelap, rute awal, dan peta navigasi
    return MaterialApp(
      title: 'KateringKita',
      debugShowCheckedModeBanner: false,
      navigatorKey: AppRouter.navigatorKey,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeProvider.themeMode,
      initialRoute: AppRouter.initialRoute,
      routes: AppRouter.routes,
    );
  }
}
