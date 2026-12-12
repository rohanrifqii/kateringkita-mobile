/// Aturan validasi pembuatan kata sandi di seluruh alur aplikasi (Daftar, Reset, Ganti Password).
class PasswordValidator {
  PasswordValidator._();

  static bool hasMinLength(String value) => value.length >= 8;
  static bool hasUppercase(String value) => RegExp(r'[A-Z]').hasMatch(value);
  static bool hasDigit(String value) => RegExp(r'[0-9]').hasMatch(value);
  static bool hasNoSpaces(String value) => !RegExp(r'\s').hasMatch(value);

  static bool isValid(String value) => validate(value) == null;

  /// Mengembalikan pesan error spesifik bila belum memenuhi ketentuan, atau null jika valid.
  static String? validate(String value) {
    if (value.isEmpty) return 'Password wajib diisi.';
    if (!hasNoSpaces(value)) return 'Password tidak boleh mengandung spasi.';
    if (!hasMinLength(value)) return 'Password minimal 8 karakter.';
    if (!hasUppercase(value)) {
      return 'Password harus mengandung minimal 1 huruf kapital.';
    }
    if (!hasDigit(value)) {
      return 'Password harus mengandung minimal 1 angka.';
    }
    return null;
  }
}
