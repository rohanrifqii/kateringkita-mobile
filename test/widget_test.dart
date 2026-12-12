import 'package:flutter_test/flutter_test.dart';
import 'package:kateringkita_pbl/main.dart';
import 'package:kateringkita_pbl/providers/cart_provider.dart';
import 'package:kateringkita_pbl/providers/theme_provider.dart';
import 'package:kateringkita_pbl/screens/splash/server_offline_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
      'SplashScreen blocks access to ServerOfflineScreen when backend/MySQL is off',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (_) => ThemeProvider(initialDark: false),
          ),
          ChangeNotifierProvider(create: (_) => CartProvider()),
        ],
        child: const KateringKitaApp(),
      ),
    );
    expect(find.byType(KateringKitaApp), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    expect(find.byType(ServerOfflineScreen), findsOneWidget);
    expect(find.text('Yah, Koneksi Terputus'), findsOneWidget);
    expect(find.text('Coba Lagi'), findsOneWidget);
    expect(find.textContaining('MySQL'), findsNothing);
    expect(find.textContaining('Endpoint Server'), findsNothing);
    expect(find.text('Pengaturan IP Server'), findsNothing);
  });
}
