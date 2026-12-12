import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kateringkita_pbl/models/user_model.dart';
import 'package:kateringkita_pbl/providers/theme_provider.dart';
import 'package:kateringkita_pbl/screens/profile/edit_profile_screen.dart';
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

  group('User.fromBackendJson profile fields', () {
    test('parses email_verified and avatar_url when provided', () {
      final user = User.fromBackendJson({
        'id': 7,
        'full_name': 'semangka',
        'email': 'Semangka@Example.COM',
        'phone': '085852157352',
        'email_verified': true,
        'avatar_url': 'https://cdn.example.com/users/7/avatar/photo.jpg',
      });

      expect(user.id, 7);
      expect(user.fullName, 'semangka');
      expect(user.email, 'semangka@example.com');
      expect(user.phone, '085852157352');
      expect(user.emailVerified, isTrue);
      expect(
        user.avatarUrl,
        'https://cdn.example.com/users/7/avatar/photo.jpg',
      );
    });

    test('defaults emailVerified to false and empty avatar_url to null', () {
      final user = User.fromBackendJson({
        'id': 8,
        'full_name': 'apel',
        'email': 'apel@example.com',
        'phone': '081234567890',
        'avatar_url': '   ',
      });

      expect(user.emailVerified, isFalse);
      expect(user.avatarUrl, isNull);

      final cleared = user.copyWith(avatarUrl: 'https://a.b/c.png').copyWith(
            clearAvatarUrl: true,
          );
      expect(cleared.avatarUrl, isNull);
    });
  });

  group('EditProfileScreen default initial avatar & real verification UI', () {
    testWidgets(
      'renders initial letter avatar S for semangka, no stock AI image, and real unverified email state without fake phone badge',
      (WidgetTester tester) async {
        const user = User(
          id: 1,
          fullName: 'semangka',
          email: 'semangka@example.com',
          phone: '085852157352',
          emailVerified: false,
          avatarUrl: null,
        );

        await tester.pumpWidget(
          _wrapWithProviders(
            const EditProfileScreen(
              initialUser: user,
              initialExtras: UserProfileExtras(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Default avatar uses uppercase initial of user's name
        expect(find.text('S'), findsOneWidget);

        // Default bio starts empty with 'Atur Sekarang' placeholder (same as Tanggal Lahir)
        expect(const UserProfileExtras().bio, isEmpty);
        expect(find.textContaining('Universitas Brawijaya'), findsNothing);
        expect(find.text('Atur Sekarang'), findsNWidgets(2));

        // No hardcoded stock photo asset
        final images = tester.widgetList<Image>(find.byType(Image));
        for (final img in images) {
          final provider = img.image;
          if (provider is AssetImage) {
            expect(provider.assetName, isNot(contains('avatar_abdurrahim')));
          }
        }

        // Email shows Verifikasi (unverified), Phone has NO fake Terverifikasi badge
        expect(find.text('Verifikasi'), findsOneWidget);
        expect(find.text('Terverifikasi'), findsNothing);
      },
    );

    testWidgets(
      'shows Terverifikasi badge only on verified email and not on phone',
      (WidgetTester tester) async {
        const user = User(
          id: 2,
          fullName: 'abdurrahim',
          email: 'abdurrahim.workspace@gmail.com',
          phone: '085852157352',
          emailVerified: true,
          avatarUrl: null,
        );

        await tester.pumpWidget(
          _wrapWithProviders(
            const EditProfileScreen(
              initialUser: user,
              initialExtras: UserProfileExtras(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('A'), findsOneWidget);
        expect(find.text('Terverifikasi'), findsOneWidget);
        expect(find.text('Verifikasi'), findsNothing);
      },
    );

    testWidgets(
      'avatar picker shows Galeri, Kamera, and Inisial Nama without Reset ke Foto Profil Default',
      (WidgetTester tester) async {
        const user = User(
          id: 3,
          fullName: 'semangka',
          email: 'semangka@example.com',
          phone: '085852157352',
          emailVerified: false,
          avatarUrl: null,
        );

        await tester.pumpWidget(
          _wrapWithProviders(
            const EditProfileScreen(
              initialUser: user,
              initialExtras: UserProfileExtras(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Ubah'));
        await tester.pumpAndSettle();

        expect(find.text('Pilih Foto dari Galeri'), findsOneWidget);
        expect(find.text('Ambil Foto dari Kamera'), findsOneWidget);
        expect(find.text('Gunakan Avatar Inisial Nama'), findsOneWidget);
        expect(find.text('Reset ke Foto Profil Default'), findsNothing);
      },
    );

    testWidgets(
      'email verification sheet uses real OTP flow without pre-filled 8842',
      (WidgetTester tester) async {
        const user = User(
          id: 4,
          fullName: 'semangka',
          email: 'semangka@example.com',
          phone: '085852157352',
          emailVerified: false,
          avatarUrl: null,
        );

        await tester.pumpWidget(
          _wrapWithProviders(
            const EditProfileScreen(
              initialUser: user,
              initialExtras: UserProfileExtras(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Verifikasi'));
        await tester.pumpAndSettle();

        expect(find.text('Status: Belum Diverifikasi'), findsOneWidget);
        expect(find.text('Kirim Kode OTP ke Email'), findsOneWidget);
        expect(find.textContaining('8842'), findsNothing);
      },
    );

    testWidgets(
      'completing OTP verification pops sheet without framework dependents assertion',
      (WidgetTester tester) async {
        const user = User(
          id: 5,
          fullName: 'semangka',
          email: 'abdurrahim@example.com',
          phone: '085852157352',
          emailVerified: false,
          avatarUrl: null,
        );

        String? requestedOtpEmail;
        String? submittedCode;

        await tester.pumpWidget(
          _wrapWithProviders(
            EditProfileScreen(
              initialUser: user,
              initialExtras: const UserProfileExtras(),
              requestEmailOtpFn: ({String? newEmail, String? currentPassword}) async {
                requestedOtpEmail = newEmail ?? user.email;
                return requestedOtpEmail!;
              },
              verifyEmailOtpFn: (code) async {
                submittedCode = code;
                return user.copyWith(emailVerified: true);
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Verifikasi'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Kirim Kode OTP ke Email'));
        await tester.pumpAndSettle();

        expect(requestedOtpEmail, 'abdurrahim@example.com');
        expect(find.text('Verifikasi Kode'), findsOneWidget);

        final otpField = find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              w.decoration?.labelText == 'Kode Verifikasi OTP (6 Digit)',
        );
        expect(otpField, findsOneWidget);
        await tester.tap(otpField);
        await tester.enterText(otpField, '328851');
        await tester.pump();

        await tester.tap(find.text('Verifikasi Kode'));

        // Pump frame-by-frame across exit animation to ensure no disposed controller / _dependents assertion
        await tester.pump();
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        expect(submittedCode, '328851');
        expect(find.text('Terverifikasi'), findsOneWidget);
        expect(find.text('Alamat email berhasil diverifikasi!'), findsOneWidget);
      },
    );

    testWidgets(
      'closing phone edit sheet after focusing input causes zero framework assertions',
      (WidgetTester tester) async {
        const user = User(
          id: 6,
          fullName: 'semangka',
          email: 'abdurrahim@example.com',
          phone: '085852157352',
          emailVerified: true,
          avatarUrl: null,
        );

        await tester.pumpWidget(
          _wrapWithProviders(
            const EditProfileScreen(
              initialUser: user,
              initialExtras: UserProfileExtras(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('No. Handphone'));
        await tester.pumpAndSettle();

        final phoneField = find.byWidgetPredicate(
          (w) =>
              w is TextField &&
              w.decoration?.labelText == 'Nomor WhatsApp Aktif',
        );
        expect(phoneField, findsOneWidget);
        await tester.tap(phoneField);
        await tester.enterText(phoneField, '081234567890');
        await tester.pump();

        await tester.tap(find.byIcon(Icons.close_rounded));
        await tester.pump();
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull);
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
