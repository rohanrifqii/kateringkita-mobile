// jembatan urusan akun (daftar, login, profil, ganti/lupa password, logout) 100% ke backend MySQL
// tidak menyimpan cache user di SQLite lokal agar data selalu bersumber dari server

import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/user_model.dart';
import '../services/api_client.dart';
import '../services/catalog_service.dart';
import '../services/order_service.dart';
import 'liked_store.dart';
import 'token_store.dart';

// pengelola semua alur autentikasi dan profil user murni lewat REST API server MySQL
class AuthRepository {
  const AuthRepository();

  // nyimpen sementara kode OTP terakhir yang lolos verifikasi buat dipakai pas reset password
  static String? lastVerifiedOtpCode;

  // cache sesi memori runtime (hilang saat app ditutup, selalu diverifikasi ulang ke /me saat startup)
  static User? _sessionUser;
  static User? get cachedSessionUser => _sessionUser;

  // daftarin akun pembeli baru ke backend MySQL; balikin null kalo sukses, atau teks error kalo gagal
  Future<String?> register({
    required String fullName,
    required String email,
    required String phone,
    required String password,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final normalizedPhone =
        OrderService.normalizePhoneForBackend(phone) ?? phone.trim();

    try {
      await ApiClient.post(
        '/auth/customer/register',
        auth: false,
        body: {
          'full_name': fullName.trim(),
          'email': cleanEmail,
          'phone': normalizedPhone,
          'password': password,
        },
      );
      await TokenStore.savePassword(cleanEmail, password);
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  // login ke backend MySQL buat dapetin token JWT asli dan nyatet sesi mobile
  Future<String?> login({
    required String email,
    required String password,
  }) async {
    final identifier = email.trim();

    try {
      final res = await ApiClient.post(
        '/auth/login',
        auth: false,
        body: {
          'identifier': identifier,
          'password': password,
          'client': 'mobile',
        },
      );

      final data = res['data'] is Map<String, dynamic>
          ? res['data'] as Map<String, dynamic>
          : <String, dynamic>{};
      final token = data['token']?.toString();
      final userMap = data['user'] is Map<String, dynamic>
          ? data['user'] as Map<String, dynamic>
          : <String, dynamic>{};

      if (token == null || token.isEmpty) {
        return 'Respons login server tidak valid.';
      }

      final role = userMap['role']?.toString().trim().toLowerCase();
      if (role != null && role.isNotEmpty && role != 'customer') {
        try {
          await ApiClient.post(
            '/auth/logout',
            auth: false,
            extraHeaders: {'Authorization': 'Bearer $token'},
          );
        } catch (_) {}
        return 'Akun penjual/admin tidak dapat masuk di aplikasi pembeli. Gunakan web dashboard.';
      }

      final serverPhone = (userMap['phone'] ?? '').toString();
      final fallbackEmail = identifier.contains('@')
          ? identifier.toLowerCase()
          : '$serverPhone@kateringkita.local';

      final user = User.fromBackendJson(userMap, fallbackEmail: fallbackEmail);
      _sessionUser = user;

      await TokenStore.savePassword(user.email, password);
      await TokenStore.saveSession(token, user.email);
      try {
        await LikedStore.fetchFavoritesFromBackend();
      } catch (_) {}
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  // cek siapa user yang lagi login sekarang langsung dari endpoint /me MySQL (tanpa fallback lokal)
  Future<User?> currentUser() async {
    final token = await TokenStore.readToken();
    final email = await TokenStore.readSessionEmail();
    if (token == null ||
        email == null ||
        token.isEmpty ||
        token.startsWith('dev-token-')) {
      await TokenStore.logout();
      _sessionUser = null;
      return null;
    }

    try {
      final res = await ApiClient.get('/me');
      final data = res['data'] is Map<String, dynamic>
          ? res['data'] as Map<String, dynamic>
          : <String, dynamic>{};
      final userMap = data['user'] is Map<String, dynamic>
          ? data['user'] as Map<String, dynamic>
          : null;
      if (userMap != null) {
        final user = User.fromBackendJson(userMap, fallbackEmail: email);
        if (user.email.isNotEmpty && user.email != email) {
          await TokenStore.saveSession(token, user.email);
        }
        _sessionUser = user;
        return user;
      }
      return null;
    } on ApiException catch (e) {
      if (e.statusCode == 401 || e.statusCode == 403) {
        await TokenStore.logout();
        _sessionUser = null;
        return null;
      }
      // server atau MySQL mati -> wajib lempar ke pemanggil (tidak fallback ke lokal)
      rethrow;
    }
  }

  // minta server kirim kode OTP 6 digit ke email user buat alur lupa password
  static Future<String?> requestPasswordResetOtp(String email) async {
    try {
      await ApiClient.post(
        '/auth/password/forgot',
        auth: false,
        body: {'email': email.trim().toLowerCase()},
      );
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  // cek ke server apakah kode OTP 6 digit yang diketik user valid
  static Future<String?> verifyPasswordResetOtp({
    required String email,
    required String code,
  }) async {
    try {
      await ApiClient.post(
        '/auth/password/verify',
        auth: false,
        body: {
          'email': email.trim().toLowerCase(),
          'code': code.trim(),
        },
      );
      lastVerifiedOtpCode = code.trim();
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  // eksekusi ganti password baru di server MySQL pakai kode OTP yang udah diverifikasi
  Future<String?> resetPassword({
    required String email,
    required String newPassword,
    String? otpCode,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    final code = (otpCode ?? lastVerifiedOtpCode ?? '').trim();

    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      return 'Kode OTP tidak valid atau sudah kedaluwarsa. Silakan verifikasi ulang.';
    }

    try {
      await ApiClient.post(
        '/auth/password/reset',
        auth: false,
        body: {
          'email': cleanEmail,
          'code': code,
          'password': newPassword,
        },
      );
      lastVerifiedOtpCode = null;
      await TokenStore.savePassword(cleanEmail, newPassword);
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  static Future<User?> _syncSessionUserFromResponse(
    Map<String, dynamic> res, {
    String? fallbackEmail,
    String? previousEmail,
    String? suppliedPassword,
  }) async {
    final data = res['data'] is Map<String, dynamic>
        ? res['data'] as Map<String, dynamic>
        : <String, dynamic>{};
    final userMap = data['user'] is Map<String, dynamic>
        ? data['user'] as Map<String, dynamic>
        : null;
    if (userMap == null) return null;

    final prev = previousEmail?.trim().toLowerCase() ?? '';
    final user = User.fromBackendJson(
      userMap,
      fallbackEmail: fallbackEmail ?? prev,
    );
    _sessionUser = user;

    if (user.email.isNotEmpty) {
      final token = await TokenStore.readToken();
      if (token != null && token.isNotEmpty) {
        if (prev.isNotEmpty && user.email != prev) {
          final pwdToSave =
              (suppliedPassword != null && suppliedPassword.isNotEmpty)
                  ? suppliedPassword
                  : await TokenStore.readPassword(prev);
          if (pwdToSave != null && pwdToSave.isNotEmpty) {
            await TokenStore.savePassword(user.email, pwdToSave);
          }
        } else if (suppliedPassword != null && suppliedPassword.isNotEmpty) {
          await TokenStore.savePassword(user.email, suppliedPassword);
        }
        await TokenStore.saveSession(token, user.email);
      }
    }
    return user;
  }

  // update nama, no WhatsApp, dan email user langsung ke backend MySQL (/me)
  Future<User?> updateProfile({
    required String oldEmail,
    required String fullName,
    required String phone,
    required String newEmail,
    String? currentPassword,
  }) async {
    final cleanOld = oldEmail.trim().toLowerCase();
    final cleanNew = newEmail.trim().toLowerCase();
    final normalizedPhone =
        OrderService.normalizePhoneForBackend(phone) ?? phone.trim();

    final savedPassword = await TokenStore.readPassword(cleanOld);
    final passwordToSend =
        (currentPassword != null && currentPassword.isNotEmpty)
            ? currentPassword
            : savedPassword;

    final payload = <String, dynamic>{
      'full_name': fullName.trim(),
      if (normalizedPhone.isNotEmpty) 'phone': normalizedPhone,
      if (cleanNew.isNotEmpty && cleanNew != cleanOld) 'email': cleanNew,
      if (passwordToSend != null && passwordToSend.isNotEmpty)
        'current_password': passwordToSend,
    };

    final res = await ApiClient.patch('/me', body: payload);
    final updated = await _syncSessionUserFromResponse(
      res,
      fallbackEmail: cleanNew.isNotEmpty ? cleanNew : cleanOld,
      previousEmail: cleanOld,
      suppliedPassword: passwordToSend,
    );
    return updated ?? await currentUser();
  }

  // minta server kirim kode OTP 6 digit ke email akun (atau email baru bila ingin ganti email)
  static Future<String> requestEmailVerificationOtp({
    String? newEmail,
    String? currentPassword,
  }) async {
    final currentEmail =
        (_sessionUser?.email ?? await TokenStore.readSessionEmail() ?? '')
            .trim()
            .toLowerCase();
    final targetEmail = newEmail?.trim().toLowerCase();
    final isChanging = targetEmail != null &&
        targetEmail.isNotEmpty &&
        targetEmail != currentEmail;

    final body = <String, dynamic>{};
    if (isChanging) {
      body['email'] = targetEmail;
      final savedPassword = currentEmail.isNotEmpty
          ? await TokenStore.readPassword(currentEmail)
          : null;
      final passwordToSend =
          (currentPassword != null && currentPassword.isNotEmpty)
              ? currentPassword
              : savedPassword;
      if (passwordToSend != null && passwordToSend.isNotEmpty) {
        body['current_password'] = passwordToSend;
      }
    } else if (targetEmail != null && targetEmail.isNotEmpty) {
      body['email'] = targetEmail;
    }

    final res = await ApiClient.post('/me/email/otp', body: body);
    final data = res['data'] is Map<String, dynamic>
        ? res['data'] as Map<String, dynamic>
        : <String, dynamic>{};
    final sentTo = data['email']?.toString().trim() ?? '';
    if (sentTo.isNotEmpty) return sentTo;
    return isChanging ? targetEmail : currentEmail;
  }

  // verifikasi kode OTP 6 digit dari email agar status email_verified di backend jadi true
  static Future<User?> verifyEmailVerificationOtp(String code) async {
    final prevEmail =
        (_sessionUser?.email ?? await TokenStore.readSessionEmail() ?? '')
            .trim()
            .toLowerCase();
    final res = await ApiClient.post(
      '/me/email/verify',
      body: {'code': code.trim()},
    );
    final updated = await _syncSessionUserFromResponse(
      res,
      fallbackEmail: prevEmail,
      previousEmail: prevEmail,
    );
    return updated ?? await const AuthRepository().currentUser();
  }

  // unggah foto profil ke R2 via presigned URL (POST /me/avatar -> PUT R2 -> PATCH /me)
  static Future<User?> uploadProfileAvatar({
    required Uint8List bytes,
    required String contentType,
  }) async {
    if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
      throw const ApiException(
        statusCode: 400,
        message: 'Ukuran foto minimal 1 byte dan maksimal 5 MB.',
      );
    }

    final res = await ApiClient.post(
      '/me/avatar',
      body: {
        'content_type': contentType,
        'size': bytes.length,
      },
    );
    final data = res['data'] is Map<String, dynamic>
        ? res['data'] as Map<String, dynamic>
        : <String, dynamic>{};
    final uploadUrl = data['upload_url']?.toString().trim() ?? '';
    final publicUrl = data['public_url']?.toString().trim() ?? '';
    if (uploadUrl.isEmpty || publicUrl.isEmpty) {
      throw const ApiException(
        statusCode: 500,
        message: 'URL unggah foto dari server tidak valid.',
      );
    }

    final putRes = await http
        .put(
          Uri.parse(uploadUrl),
          headers: {'Content-Type': contentType},
          body: bytes,
        )
        .timeout(const Duration(seconds: 30));

    if (putRes.statusCode < 200 || putRes.statusCode >= 300) {
      throw ApiException(
        statusCode: putRes.statusCode,
        message: 'Gagal mengunggah foto ke penyimpanan (${putRes.statusCode}).',
      );
    }

    final patchRes = await ApiClient.patch(
      '/me',
      body: {'avatar_url': publicUrl},
    );
    final updated = await _syncSessionUserFromResponse(
      patchRes,
      fallbackEmail: _sessionUser?.email ?? '',
    );
    return updated ?? await const AuthRepository().currentUser();
  }

  // hapus foto profil custom di backend agar kembali ke avatar inisial nama
  static Future<User?> clearProfileAvatar() async {
    final patchRes = await ApiClient.patch(
      '/me',
      body: {'avatar_url': null},
    );
    final updated = await _syncSessionUserFromResponse(
      patchRes,
      fallbackEmail: _sessionUser?.email ?? '',
    );
    return updated ?? await const AuthRepository().currentUser();
  }

  // ubah password akun lewat menu pengaturan (wajib masukin password lama)
  Future<String?> changePassword({
    required String email,
    required String currentPassword,
    required String newPassword,
  }) async {
    final cleanEmail = email.trim().toLowerCase();
    try {
      await ApiClient.put(
        '/me/password',
        body: {
          'current_password': currentPassword,
          'new_password': newPassword,
        },
      );
      await TokenStore.savePassword(cleanEmail, newPassword);
      return null;
    } on ApiException catch (e) {
      return e.message;
    }
  }

  // logout user: matiin sesi di server dulu, baru bersihin token & cache memori
  Future<void> logout() async {
    if (await ApiClient.hasBackendToken()) {
      try {
        await ApiClient.post('/auth/logout');
      } catch (_) {}
    }
    _sessionUser = null;
    LikedStore.clear();
    CatalogService.clearCache();
    await TokenStore.logout();
  }
}
