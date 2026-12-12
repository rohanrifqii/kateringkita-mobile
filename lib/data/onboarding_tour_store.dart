import 'package:shared_preferences/shared_preferences.dart';

/// Penyimpan status panduan tur pengguna baru (scoped per email akun).
/// Akun lama tidak dipaksa menonton tur kecuali diminta lewat "Panduan Aplikasi".
class OnboardingTourStore {
  OnboardingTourStore._();

  static String _scope(String email) {
    final clean = email.trim().toLowerCase();
    if (clean.isEmpty) return 'default';
    return clean.replaceAll(RegExp(r'[^a-z0-9]'), '_');
  }

  static String _pendingKey(String email) => 'tour_pending_${_scope(email)}';
  static String _completedKey(String email) => 'tour_completed_${_scope(email)}';
  static String _checkoutPendingKey(String email) =>
      'checkout_tour_pending_${_scope(email)}';
  static String _checkoutCompletedKey(String email) =>
      'checkout_tour_completed_${_scope(email)}';

  /// Tandai akun yang baru saja mendaftar agar tur panduan utama & tur checkout otomatis muncul pertama kali.
  static Future<void> markPendingForNewUser(String email) async {
    final clean = email.trim().toLowerCase();
    if (clean.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_pendingKey(clean), true);
      await prefs.setBool(_completedKey(clean), false);
      await prefs.setBool(_checkoutPendingKey(clean), true);
      await prefs.setBool(_checkoutCompletedKey(clean), false);
    } catch (_) {}
  }

  /// Cek apakah akun saat ini perlu langsung diajak tur pertama kali.
  static Future<bool> shouldStartTour(String? email) async {
    final clean = (email ?? '').trim().toLowerCase();
    if (clean.isEmpty) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final pending = prefs.getBool(_pendingKey(clean)) ?? false;
      final completed = prefs.getBool(_completedKey(clean)) ?? false;
      return pending && !completed;
    } catch (_) {
      return false;
    }
  }

  /// Tandai tur utama telah selesai atau dilewati agar tidak muncul berulang saat buka aplikasi.
  static Future<void> markCompleted(String? email) async {
    final clean = (email ?? '').trim().toLowerCase();
    if (clean.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_pendingKey(clean), false);
      await prefs.setBool(_completedKey(clean), true);
    } catch (_) {}
  }

  /// Cek apakah akun baru pertama kali masuk ke halaman Checkout.
  static Future<bool> shouldStartCheckoutTour(String? email) async {
    final clean = (email ?? '').trim().toLowerCase();
    if (clean.isEmpty) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final pending = prefs.getBool(_checkoutPendingKey(clean)) ?? false;
      final completed = prefs.getBool(_checkoutCompletedKey(clean)) ?? false;
      return pending && !completed;
    } catch (_) {
      return false;
    }
  }

  /// Tandai tur halaman Checkout sudah dilihat/dilewati agar tidak muncul berulang.
  static Future<void> markCheckoutTourCompleted(String? email) async {
    final clean = (email ?? '').trim().toLowerCase();
    if (clean.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_checkoutPendingKey(clean), false);
      await prefs.setBool(_checkoutCompletedKey(clean), true);
    } catch (_) {}
  }
}
