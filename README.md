# KateringKita Mobile (Flutter App)

Aplikasi mobile pembeli **KateringKita** untuk memesan paket katering dan danusan kampus secara instan. Aplikasi ini terhubung **100% langsung ke Backend REST API produksi & database MySQL/TiDB Cloud** serta terintegrasi dengan pembayaran otomatis Midtrans.

| Layanan | Alamat Produksi |
| --- | --- |
| **Backend REST API** | `https://ketring-45f82aef1ca0.herokuapp.com/api/v1` |
| **Health Check** | `https://ketring-45f82aef1ca0.herokuapp.com/api/v1/health` |
| **Dashboard Web Merchant & Admin** | `https://ketringkita.edufin.app` |

---

## Fitur Utama

1. **Autentikasi, Profil & Keamanan**
   - Registrasi & Login dengan validator kata sandi **4 aturan** (minimal 8 karakter, minimal 1 huruf kapital, minimal 1 angka, tanpa spasi).
   - Verifikasi email nyata menggunakan kode OTP 6 digit serta Lupa Kata Sandi via OTP email.
   - Avatar inisial nama bawaan yang dapat diperbarui melalui kamera/galeri ke Cloudflare R2, serta pengisian bio profil opsional.
2. **Katalog Live, Varian Menu, Promo & Pop-Up Harian**
   - Sinkronisasi langsung daftar menu, stok harian real-time, pilihan varian/tambahan (`menu_options` beserta biaya tambahan `extra_price` yang otomatis dihitung hingga Checkout), 7 kategori resmi, biaya layanan server (`/meta/settings`), profil dapur, ulasan, serta daftar Menu & Dapur Favorit.
   - Carousel banner beranda dengan dukungan klaim voucher promo langsung serta **Pop-Up Promo Harian** (`/popup`) maksimal 1 kali per hari.
3. **Asisten AI Danusan & Paket Lintas Dapur**
   - Terhubung ke katalog aktif dan dapur yang sedang buka untuk memilih mode **Profit Maksimal** (1 menu paling menguntungkan) atau **Variasi Menu** (hingga 5 menu beragam sesuai modal & target porsi).
   - Dukungan **Paket Lintas Dapur** untuk meninjau porsi, mengatur jumlah pesanan, dan melakukan checkout per dapur.
4. **Checkout, Peta Titik Temu & Pembayaran Midtrans**
   - Peta interaktif **OpenStreetMap** (`flutter_map` + Nominatim) untuk menentukan titik pengantaran.
   - Pasang voucher dapur maupun voucher platform pada halaman Checkout lengkap dengan **Holding Timer**.
   - Pembayaran nyata via **QRIS**, **Virtual Account** (BCA, BNI, BRI), dan **COD**, dengan verifikasi pembayaran otomatis oleh Midtrans melalui polling `GET /orders/:code`.
   - Pelacakan pesanan (`Aktif`, `Selesai`, `Batal`), konfirmasi terima barang, dan pemberian ulasan bintang menu & dapur.
5. **Panduan Pengguna Baru Interaktif**
   - Tur multi-tab otomatis (**8 langkah**) mencakup Home, Asisten AI + Paket Lintas Dapur, Pesanan, Favorit, hingga Profil.
   - Tur kontekstual (**4 langkah**) saat pertama kali membuka halaman Checkout, serta tombol bantuan **`?`** di Asisten AI, Checkout, dan **Panduan Aplikasi** di Profil.
   - Dukungan tampilan **Mode Terang & Mode Gelap**.

---

## Cara Install APK (Untuk Pengguna & Penguji)

1. Buka halaman **[Releases](https://github.com/rohanrifqii/kateringkita-mobile/releases)** pada repository ini.
2. Unduh berkas APK rilis terbaru (`KateringKita-v1.1.0.apk`).
3. Buka berkas APK tersebut di perangkat Android Anda (izinkan pemasangan dari sumber tidak dikenal bila diminta).
4. Pastikan perangkat terhubung ke internet agar aplikasi dapat mengambil katalog, mengirim OTP email, dan memproses pembayaran Midtrans.

---

## Panduan Developer

### Spesifikasi Lingkungan
- **Flutter SDK:** `3.47.x` (`stable`)
- **Dart SDK:** `^3.13.4`
- **JDK:** `Java 17`
- **Arsitektur API Client:** `lib/services/api_client.dart` (secara default di Android mengarah ke Backend Produksi Heroku, dan dapat diarahkan ke backend lokal via `--dart-define=API_BASE_URL=http://IP_KAMU:5000/api/v1` atau Pengaturan IP Server).

### Menjalankan Secara Lokal
```bash
git clone https://github.com/rohanrifqii/kateringkita-mobile.git
cd kateringkita-mobile
flutter pub get
flutter run
```

### Pengujian & Build APK Release
```bash
# Menjalankan seluruh unit & widget test
flutter test --no-pub

# Analisis statis Dart/Flutter
dart analyze

# Membangun APK release produksi
flutter build apk --release
```
Hasil build APK akan tersimpan di `build/app/outputs/flutter-apk/app-release.apk`.
