/// Utility pemformat mata uang Rupiah (IDR)
class AppCurrency {
  /// Memformat angka ke format Rupiah Indonesia, contoh: Rp 250, Rp 25.000, -Rp 3.000
  static String format(num amount) {
    final int rounded = amount.round();
    if (rounded == 0) return 'Rp 0';
    final bool isNegative = rounded < 0;
    final String s = rounded.abs().toString();
    final buffer = StringBuffer();
    int count = 0;
    for (int i = s.length - 1; i >= 0; i--) {
      buffer.write(s[i]);
      count++;
      if (count % 3 == 0 && i != 0) {
        buffer.write('.');
      }
    }
    final formatted = buffer.toString().split('').reversed.join('');
    return isNegative ? '-Rp $formatted' : 'Rp $formatted';
  }
}
