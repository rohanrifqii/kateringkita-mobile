import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kateringkita_pbl/core/password_validator.dart';
import 'package:kateringkita_pbl/providers/theme_provider.dart';
import 'package:kateringkita_pbl/screens/auth/reset_password_screen.dart';
import 'package:kateringkita_pbl/screens/auth/signup_screen.dart';
import 'package:kateringkita_pbl/screens/profile/profile_screen.dart';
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

  group('PasswordValidator unit tests', () {
    test('rejects empty, short, missing uppercase, missing digit, and spaces', () {
      expect(PasswordValidator.validate(''), 'Password wajib diisi.');
      expect(PasswordValidator.validate('Ab12345'), 'Password minimal 8 karakter.');
      expect(
        PasswordValidator.validate('abcd1234'),
        'Password harus mengandung minimal 1 huruf kapital.',
      );
      expect(
        PasswordValidator.validate('Abcdefgh'),
        'Password harus mengandung minimal 1 angka.',
      );
      expect(
        PasswordValidator.validate('Abcd 1234'),
        'Password tidak boleh mengandung spasi.',
      );
      expect(
        PasswordValidator.validate(' Abcd1234'),
        'Password tidak boleh mengandung spasi.',
      );
      expect(
        PasswordValidator.validate('Abcd1234 '),
        'Password tidak boleh mengandung spasi.',
      );
      expect(
        PasswordValidator.validate('Abcd\t1234'),
        'Password tidak boleh mengandung spasi.',
      );
    });

    test('accepts strong passwords meeting all 4 criteria', () {
      expect(PasswordValidator.validate('Abcd1234'), isNull);
      expect(PasswordValidator.validate('Katering2026!'), isNull);
      expect(PasswordValidator.validate('A1234567'), isNull);
      expect(PasswordValidator.isValid('Abcd1234'), isTrue);
    });
  });

  group('Password validation UI & live checklist integration', () {
    testWidgets(
      'SignUpScreen shows 4 live rules and rejects lowercase-only or spaced password',
      (WidgetTester tester) async {
        await tester.pumpWidget(_wrapWithProviders(const SignUpScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Minimal 8 karakter'), findsOneWidget);
        expect(find.text('Minimal 1 huruf kapital (A-Z)'), findsOneWidget);
        expect(find.text('Minimal 1 angka (0-9)'), findsOneWidget);
        expect(find.text('Tidak boleh mengandung spasi'), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(TextField, 'Masukkan nama lengkap'),
          'Abdurrahim',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Masukkan email student UB'),
          'abdur@student.ub.ac.id',
        );
        await tester.enterText(
          find.widgetWithText(TextField, '08xx-xxxx-xxxx'),
          '081234567890',
        );
        final pwdField = find.widgetWithText(TextField, 'Buat kata sandi aman');
        await tester.enterText(pwdField, 'abcd1234');
        await tester.pump();

        await tester.ensureVisible(find.text('I agree to Terms & Conditions'));
        await tester.tap(find.text('I agree to Terms & Conditions'));
        await tester.pump();

        await tester.ensureVisible(find.text('Sign Up'));
        await tester.tap(find.text('Sign Up'));
        await tester.pumpAndSettle();

        expect(
          find.text('Password harus mengandung minimal 1 huruf kapital.'),
          findsOneWidget,
        );

        await tester.enterText(pwdField, 'Abcd 1234');
        await tester.pump();
        await tester.ensureVisible(find.text('Sign Up'));
        await tester.tap(find.text('Sign Up'));
        await tester.pumpAndSettle();

        expect(
          find.text('Password tidak boleh mengandung spasi.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'ResetPasswordScreen shows checklist and rejects invalid password inline',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          _wrapWithProviders(const ResetPasswordScreen()),
        );
        await tester.pumpAndSettle();

        expect(find.text('Minimal 8 karakter'), findsOneWidget);
        expect(find.text('Minimal 1 huruf kapital (A-Z)'), findsOneWidget);
        expect(find.text('Minimal 1 angka (0-9)'), findsOneWidget);
        expect(find.text('Tidak boleh mengandung spasi'), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(TextField, 'Enter new password'),
          'Abcd 1234',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Re-enter new password'),
          'Abcd 1234',
        );
        await tester.pump();

        await tester.ensureVisible(find.text('Save New Password'));
        await tester.tap(find.text('Save New Password'));
        await tester.pumpAndSettle();

        expect(
          find.text('Password tidak boleh mengandung spasi.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'ProfileScreen Change Password sheet enforces uppercase, digit, 8+ chars, and no spaces',
      (WidgetTester tester) async {
        await tester.pumpWidget(_wrapWithProviders(const ProfileScreen()));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Password & Keamanan'));
        await tester.tap(find.text('Password & Keamanan'));
        await tester.pumpAndSettle();

        expect(find.text('Minimal 8 karakter'), findsOneWidget);
        expect(find.text('Minimal 1 huruf kapital (A-Z)'), findsOneWidget);
        expect(find.text('Minimal 1 angka (0-9)'), findsOneWidget);
        expect(find.text('Tidak boleh mengandung spasi'), findsOneWidget);

        await tester.enterText(
          find.widgetWithText(TextField, 'Password Saat Ini'),
          'OldPass1',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Password Baru'),
          'Abcd1234 ',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Konfirmasi Password Baru'),
          'Abcd1234 ',
        );
        await tester.pump();

        await tester.tap(find.text('Simpan Password Baru'));
        await tester.pump();

        expect(
          find.text('Password tidak boleh mengandung spasi.'),
          findsOneWidget,
        );
      },
    );
  });
}
