// brankas buat nyimpen data sensitif (token JWT, email sesi, password) secara terenkripsi
// pakai Keychain di iOS & Keystore di Android biar gak gampang diintip app lain

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

// pembungkus FlutterSecureStorage khusus ngurus kredensial & sesi login user
class TokenStore {
  // instance penyimpanan aman terenkripsi
  static const _storage = FlutterSecureStorage();
  // nama kunci buat nyimpen token login & email yang lagi aktif
  static const _tokenKey = 'access_token';
  static const _sessionEmailKey = 'session_email';
  // bikin nama kunci password unik per email biar bisa nyimpen lebih dari 1 akun
  static String _pwdKey(String email) => 'pwd_${email.trim().toLowerCase()}';

  // ---------------- SESSION ----------------
  // simpan token JWT + email user yang baru aja berhasil login
  static Future<void> saveSession(String token, String email) async {
    await _storage.write(key: _tokenKey, value: token);
    await _storage.write(
        key: _sessionEmailKey, value: email.trim().toLowerCase());
  }

  // baca token JWT yang lagi kesimpen (balikin null kalo belum login)
  static Future<String?> readToken() => _storage.read(key: _tokenKey);

  // baca email akun siapa yang lagi megang sesi login sekarang
  static Future<String?> readSessionEmail() =>
      _storage.read(key: _sessionEmailKey);

  // bersihin token & email sesi biar beneran logout (password gak dihapus biar gampang login lagi)
  static Future<void> logout() async {
    await _storage.delete(key: _tokenKey);
    await _storage.delete(key: _sessionEmailKey);
  }

  // ---------------- PASSWORD ----------------
  // simpan password akun di storage terenkripsi berdasarkan emailnya
  static Future<void> savePassword(String email, String password) =>
      _storage.write(key: _pwdKey(email), value: password);

  // ambil lagi password yang pernah disimpen buat email tertentu
  static Future<String?> readPassword(String email) =>
      _storage.read(key: _pwdKey(email));
}
