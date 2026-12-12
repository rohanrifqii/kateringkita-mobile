import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kateringkita_pbl/providers/theme_provider.dart';
import 'package:kateringkita_pbl/screens/auth/login_screen.dart';
import 'package:kateringkita_pbl/screens/auth/signup_screen.dart';
import 'package:kateringkita_pbl/screens/profile/profile_screen.dart';
import 'package:kateringkita_pbl/screens/splash/server_offline_screen.dart';
import 'package:kateringkita_pbl/screens/splash/splash_screen.dart';
import 'package:kateringkita_pbl/widgets/server_config_dialog.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrapWithProviders(Widget child) {
  return ChangeNotifierProvider(
    create: (_) => ThemeProvider(initialDark: false),
    child: MaterialApp(home: child),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Pre-release end-user UI polish', () {
    testWidgets(
      'SplashScreen is clean, animated, and free of Menyiapkan Dapur Kampus & home indicator',
      (WidgetTester tester) async {
        await tester.pumpWidget(_wrapWithProviders(const SplashScreen()));
        await tester.pump(const Duration(milliseconds: 600));

        expect(find.text('KateringKita'), findsOneWidget);
        expect(find.text('Simple shopping experience'), findsOneWidget);
        expect(find.textContaining('Menyiapkan Dapur Kampus'), findsNothing);
        expect(
          find.byWidgetPredicate(
            (w) => w is Container && w.constraints?.maxWidth == 134,
          ),
          findsNothing,
        );

        // Unmount SplashScreen before test ends so _navigationTimer cancels cleanly in dispose().
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
      },
    );

    testWidgets(
      'LoginScreen and SignUpScreen omit ServerConfigButton and home indicator bar',
      (WidgetTester tester) async {
        await tester.pumpWidget(_wrapWithProviders(const LoginScreen()));
        await tester.pumpAndSettle();

        expect(find.byType(ServerConfigButton), findsNothing);
        expect(find.byIcon(Icons.dns_outlined), findsNothing);
        expect(
          find.byWidgetPredicate(
            (w) => w is Container && w.constraints?.maxWidth == 134,
          ),
          findsNothing,
        );

        await tester.pumpWidget(_wrapWithProviders(const SignUpScreen()));
        await tester.pumpAndSettle();

        expect(find.byType(ServerConfigButton), findsNothing);
        expect(find.byIcon(Icons.dns_outlined), findsNothing);
        expect(
          find.byWidgetPredicate(
            (w) => w is Container && w.constraints?.maxWidth == 134,
          ),
          findsNothing,
        );
      },
    );

    testWidgets(
      'ProfileScreen Password & Keamanan removes PIN Transaksi & Biometrik toggle',
      (WidgetTester tester) async {
        await tester.pumpWidget(_wrapWithProviders(const ProfileScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Password & Keamanan'), findsOneWidget);
        expect(find.text('Kelola kata sandi akun'), findsOneWidget);
        expect(find.textContaining('PIN Transaksi'), findsNothing);
        expect(find.textContaining('Biometrik'), findsNothing);

        await tester.ensureVisible(find.text('Password & Keamanan'));
        await tester.tap(find.text('Password & Keamanan'));
        await tester.pumpAndSettle();

        expect(find.text('Ubah Password Akun'), findsOneWidget);
        expect(find.textContaining('PIN Transaksi'), findsNothing);
        expect(find.textContaining('Biometrik'), findsNothing);
        expect(find.byIcon(Icons.fingerprint_rounded), findsNothing);
      },
    );

    testWidgets(
      'ServerOfflineScreen renders consumer-friendly offline message without technical jargon',
      (WidgetTester tester) async {
        await tester.pumpWidget(_wrapWithProviders(const ServerOfflineScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Yah, Koneksi Terputus'), findsOneWidget);
        expect(
          find.text(
            'Periksa kembali koneksi Wi-Fi atau paket data kamu, lalu coba muat ulang.',
          ),
          findsOneWidget,
        );
        expect(find.text('Coba Lagi'), findsOneWidget);
        expect(find.textContaining('MySQL'), findsNothing);
        expect(find.textContaining('Laragon'), findsNothing);
        expect(find.textContaining('Endpoint Server'), findsNothing);
        expect(find.text('Pengaturan IP Server'), findsNothing);
      },
    );
  });
}
