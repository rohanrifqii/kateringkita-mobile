// pusat segala urusan nembak API backend (GET, POST, PATCH, PUT, DELETE)
// udah sekalian handle auto-detect IP server, selipin token JWT, sampe retry kalo koneksi putus
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_router.dart';
import '../core/app_routes.dart';
import '../data/token_store.dart';

// custom error kalo server bales status >= 400 atau koneksi ke backend putus
class ApiException implements Exception {
  // detail error: kode HTTP, pesan buat UI, kode error backend, sama tanda putus jaringan
  final int statusCode;
  final String message;
  final String? code;
  final bool isNetworkError;

  const ApiException({
    required this.statusCode,
    required this.message,
    this.code,
    this.isNetworkError = false,
  });

  // biar kalo error-nya di-print atau tampil di snackbar langsung keluar pesannya aja
  @override
  String toString() => message;
}

// client HTTP utama buat nyambungin app mobile (Android & Web) ke backend REST API (/api/v1)
class ApiClient {
  // private constructor biar class ini gak di-instansiasi, cukup panggil method static-nya
  ApiClient._();

  // URL produksi backend tim (Heroku)
  static const String productionBaseUrl =
      'https://ketring-45f82aef1ca0.herokuapp.com/api/v1';

  // key buat nyimpen IP/URL backend custom yang diinput manual user di pengaturan
  static const String _overridePrefKey = 'api_base_url_override';

  // bisa di-override pas run lewat --dart-define=API_BASE_URL=http://ip:5000/api/v1
  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL');

  // cache URL backend yang udah terbukti nyala biar gak ping ulang tiap request
  static String? _resolvedBaseUrl;

  // penanda apakah layar blokir server offline sedang tampil agar tidak double push
  static bool isOfflineScreenVisible = false;

  // batas tunggu request sebelum dianggap timeout (15 detik agar aman untuk cold start Heroku)
  static const Duration _timeout = Duration(seconds: 15);

  // daftar kandidat URL: default ke Heroku produksi (mobile/desktop) atau backend lokal->TiDB (web bebas CORS)
  static List<String> get _candidateBaseUrls {
    // kalo pas build dikasih env API_BASE_URL, pake itu aja
    if (_envBaseUrl.trim().isNotEmpty) {
      return [_normalizeBaseUrl(_envBaseUrl)];
    }
    // kalo jalan di browser (Flutter Web), prioritaskan backend lokal (CORS dev diizinkan) agar bebas CORS Heroku
    if (kIsWeb) {
      return const [
        'http://localhost:5000/api/v1',
        productionBaseUrl,
      ];
    }
    // kalo di Android/Desktop, default ke backend produksi Heroku (sesuai README), lalu fallback lokal
    return const [
      productionBaseUrl,
      'http://127.0.0.1:5000/api/v1', // USB (adb reverse tcp:5000 tcp:5000)
      'http://10.0.2.2:5000/api/v1', // Android Emulator (AVD)
    ];
  }

  // rapihin input URL: hapus slash belakang, pastiin ada http://, dan selalu diakhiri /api/v1
  static String _normalizeBaseUrl(String raw) {
    var trimmed = raw.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) return '';
    // tambahin http:// kalo user cuma ngetik IP:port doang
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    if (trimmed.endsWith('/api/v1')) return trimmed;
    return '$trimmed/api/v1';
  }

  // ambil URL custom yang disimpen user di SharedPreferences (balikin null kalo mode otomatis)
  static Future<String?> getCustomBaseUrl() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_overridePrefKey);
    if (saved == null || saved.trim().isEmpty) return null;
    return saved;
  }

  // simpan URL server custom dari user, atau hapus kalo kosong biar balik ke mode otomatis
  static Future<void> setCustomBaseUrl(String? url) async {
    final prefs = await SharedPreferences.getInstance();
    if (url == null || url.trim().isEmpty) {
      await prefs.remove(_overridePrefKey);
      _resolvedBaseUrl = null;
    } else {
      final normalized = _normalizeBaseUrl(url);
      await prefs.setString(_overridePrefKey, normalized);
      _resolvedBaseUrl = normalized;
    }
  }

  // nge-ping /health bentar (maks 8 detik agar aman saat Heroku cold start) buat ngecek backend DAN MySQL beneran hidup
  static Future<bool> _pingHealth(String base) async {
    try {
      final res = await http
          .get(Uri.parse('$base/health'))
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return false;
      final decoded = jsonDecode(res.body);
      if (decoded is! Map<String, dynamic>) return false;
      final data = decoded['data'];
      if (data is! Map<String, dynamic>) return false;
      return data['status'] == 'ok' && data['db'] == 'ok';
    } catch (_) {
      return false;
    }
  }

  // nyari URL backend yang aktif terus di-cache biar request selanjutnya gak nunggu lagi
  static Future<String> resolveBaseUrl({bool forceRefresh = false}) async {
    // kalo udah ada cache dan gak dipaksa scan ulang, langsung pake
    if (!forceRefresh && _resolvedBaseUrl != null) {
      return _resolvedBaseUrl!;
    }

    // cek dulu apakah user pernah nyimpen URL custom
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_overridePrefKey);
    if (saved != null && saved.trim().isNotEmpty) {
      final normalized = _normalizeBaseUrl(saved);
      if (await _pingHealth(normalized)) {
        _resolvedBaseUrl = normalized;
        return normalized;
      }
      // kalo URL custom gagal diakses, lanjut coba kandidat otomatis dulu sebelum nyerah
    }

    final candidates = _candidateBaseUrls;
    // kalo kandidat cuma 1 (misal Flutter Web atau env), langsung pake gak usah ping
    if (candidates.length == 1) {
      _resolvedBaseUrl = candidates.first;
      return _resolvedBaseUrl!;
    }

    // ping semua kandidat barengan (paralel) biar cepet (< 2 detik), ambil yg pertama nyala
    final results = await Future.wait(candidates.map(_pingHealth));
    for (var i = 0; i < candidates.length; i++) {
      if (results[i]) {
        _resolvedBaseUrl = candidates[i];
        return candidates[i];
      }
    }

    // kalo semua mati, fallback ke URL custom dulu (kalo ada) biar pesan errornya sesuai setting user
    if (saved != null && saved.trim().isNotEmpty) {
      _resolvedBaseUrl = _normalizeBaseUrl(saved);
      return _resolvedBaseUrl!;
    }

    _resolvedBaseUrl = candidates.first;
    return _resolvedBaseUrl!;
  }

  // paksa scan ulang URL server + cek status nyala/matinya buat tombol status server di UI
  static Future<({bool ok, String baseUrl})> checkBackendStatus() async {
    final base = await resolveBaseUrl(forceRefresh: true);
    final ok = await _pingHealth(base);
    return (ok: ok, baseUrl: base);
  }

  // helper singkat buat ngecek doang apakah backend lagi bisa dijangkau
  static Future<bool> isBackendReachable() async {
    final status = await checkBackendStatus();
    return status.ok;
  }

  // bikin header JSON standar + selipin token login di Authorization biar server tau ini siapa
  static Future<Map<String, String>> _headers({
    bool auth = true,
    Map<String, String>? extra,
  }) async {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (auth) {
      final token = await TokenStore.readToken();
      // cuma selipin kalo tokennya JWT beneran, bukan token dummy mode dev
      if (token != null && token.isNotEmpty && !token.startsWith('dev-token-')) {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    if (extra != null) headers.addAll(extra);
    return headers;
  }

  // cek user sekarang lagi login pake JWT asli backend atau cuma sesi lokal/dev
  static Future<bool> hasBackendToken() async {
    final token = await TokenStore.readToken();
    return token != null && token.isNotEmpty && !token.startsWith('dev-token-');
  }

  // nembak request GET ke backend (bisa bawa query params opsional)
  static Future<Map<String, dynamic>> get(
    String path, {
    Map<String, String>? query,
    bool auth = true,
    bool redirectOnError = true,
  }) {
    return _sendWithAutoRetry(
      (base) async {
        final uri = Uri.parse('$base$path').replace(queryParameters: query);
        return http.get(uri, headers: await _headers(auth: auth));
      },
      redirectOnError: redirectOnError,
    );
  }

  // nembak request POST (kirim data JSON baru, plus bisa selipin extraHeaders kayak Idempotency-Key)
  static Future<Map<String, dynamic>> post(
    String path, {
    Object? body,
    bool auth = true,
    Map<String, String>? extraHeaders,
  }) {
    return _sendWithAutoRetry((base) async {
      final uri = Uri.parse('$base$path');
      return http.post(
        uri,
        headers: await _headers(auth: auth, extra: extraHeaders),
        body: body != null ? jsonEncode(body) : null,
      );
    });
  }

  // nembak request PATCH buat update sebagian field di server
  static Future<Map<String, dynamic>> patch(
    String path, {
    Object? body,
    bool auth = true,
  }) {
    return _sendWithAutoRetry((base) async {
      final uri = Uri.parse('$base$path');
      return http.patch(
        uri,
        headers: await _headers(auth: auth),
        body: body != null ? jsonEncode(body) : null,
      );
    });
  }

  // nembak request PUT buat ganti/update data utuh di server
  static Future<Map<String, dynamic>> put(
    String path, {
    Object? body,
    bool auth = true,
  }) {
    return _sendWithAutoRetry((base) async {
      final uri = Uri.parse('$base$path');
      return http.put(
        uri,
        headers: await _headers(auth: auth),
        body: body != null ? jsonEncode(body) : null,
      );
    });
  }

  // nembak request DELETE buat hapus data di server
  static Future<Map<String, dynamic>> delete(
    String path, {
    bool auth = true,
  }) {
    return _sendWithAutoRetry((base) async {
      final uri = Uri.parse('$base$path');
      return http.delete(uri, headers: await _headers(auth: auth));
    });
  }

  static void _redirectToOfflineScreen(
    String baseUrl,
    String message, {
    bool isMaintenance = false,
  }) {
    if (isOfflineScreenVisible) return;
    isOfflineScreenVisible = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppRouter.navigatorKey.currentState?.pushNamedAndRemoveUntil(
        AppRoutes.serverOffline,
        (route) => false,
        arguments: {
          'baseUrl': baseUrl,
          'message': message,
          'isMaintenance': isMaintenance,
        },
      );
    });
  }

  // kirim request; kalo kena error jaringan (misal kabel USB dicabut / IP pindah),
  // otomatis scan ulang kandidat URL sekali terus retry; kalo tetap mati, MySQL mati, atau MAINTENANCE -> blokir ke ServerOfflineScreen
  static Future<Map<String, dynamic>> _sendWithAutoRetry(
    Future<http.Response> Function(String baseUrl) requestBuilder, {
    bool redirectOnError = true,
  }) async {
    var activeBase = await resolveBaseUrl();
    try {
      return await _send(() => requestBuilder(activeBase), activeBase);
    } on ApiException catch (e) {
      var lastError = e;
      if (e.isNetworkError) {
        final refreshedBase = await resolveBaseUrl(forceRefresh: true);
        if (refreshedBase != activeBase) {
          activeBase = refreshedBase;
          try {
            return await _send(() => requestBuilder(activeBase), activeBase);
          } on ApiException catch (retryErr) {
            lastError = retryErr;
          }
        }
      }

      if (!redirectOnError) {
        throw lastError;
      }

      if (lastError.statusCode == 503 && lastError.code == 'MAINTENANCE') {
        _redirectToOfflineScreen(
          activeBase,
          lastError.message,
          isMaintenance: true,
        );
      } else if (lastError.isNetworkError) {
        _redirectToOfflineScreen(activeBase, lastError.message);
      } else if ((lastError.statusCode == 503 &&
              lastError.code == 'SERVICE_UNAVAILABLE') ||
          lastError.statusCode == 500) {
        final alive = await _pingHealth(activeBase);
        if (!alive) {
          _redirectToOfflineScreen(
            activeBase,
            lastError.statusCode == 500
                ? 'Layanan sedang tidak tersedia. Silakan coba beberapa saat lagi.'
                : lastError.message,
          );
        }
      }
      throw lastError;
    }
  }

  // eksekutor utama HTTP: pasang timeout, decode JSON, cek status code, dan lempar ApiException kalo gagal
  static Future<Map<String, dynamic>> _send(
    Future<http.Response> Function() request,
    String baseUrl,
  ) async {
    try {
      // jalankan request dengan batas timeout biar app gak nge-freeze
      final res = await request().timeout(_timeout);
      // kalo respon kosong (204 No Content atau body kosong), langsung balikin map kosong kalo 2xx
      if (res.statusCode == 204 || res.body.trim().isEmpty) {
        if (res.statusCode >= 200 && res.statusCode < 300) {
          return <String, dynamic>{};
        }
        throw ApiException(
          statusCode: res.statusCode,
          message: 'Gagal memproses permintaan (${res.statusCode}).',
        );
      }

      // ubah JSON mentah dari server jadi Map biar gampang diolah
      final decoded = jsonDecode(res.body);
      final map = decoded is Map<String, dynamic>
          ? decoded
          : <String, dynamic>{'data': decoded};

      // status 2xx berarti sukses, langsung balikin datanya
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return map;
      }

      // status >= 400: bongkar pesan error dari server (prioritasin error validasi field kalo ada)
      final errObj = map['error'];
      String message = 'Terjadi kesalahan pada server (${res.statusCode}).';
      String? code;
      if (errObj is Map<String, dynamic>) {
        code = errObj['code']?.toString();
        final baseMsg = errObj['message']?.toString();
        final fields = errObj['fields'];
        if (fields is Map && fields.isNotEmpty) {
          final firstList = fields.values.first;
          if (firstList is List && firstList.isNotEmpty) {
            message = firstList.first.toString();
          } else if (baseMsg != null && baseMsg.isNotEmpty) {
            message = baseMsg;
          }
        } else if (baseMsg != null && baseMsg.isNotEmpty) {
          message = baseMsg;
        }
      }
      throw ApiException(
        statusCode: res.statusCode,
        message: message,
        code: code,
      );
    } on ApiException {
      // kalo udah ApiException, terusin aja jangan ketimpa catch bawah
      rethrow;
    } on TimeoutException {
      // server kelamaan gak bales -> reset cache URL & lempar error jaringan buat UI
      _resolvedBaseUrl = null;
      throw const ApiException(
        statusCode: 0,
        message:
            'Koneksi terlalu lama. Periksa jaringan internetmu lalu coba lagi.',
        isNetworkError: true,
      );
    } catch (_) {
      // koneksi ditolak / gak ada internet / server mati -> reset cache URL juga
      _resolvedBaseUrl = null;
      throw const ApiException(
        statusCode: 0,
        message:
            'Tidak dapat terhubung ke internet. Pastikan Wi-Fi atau paket data kamu aktif.',
        isNetworkError: true,
      );
    }
  }

  // generator UUID v4 random buat header Idempotency-Key pas checkout biar gak kejadian dobel order
  static String generateUuidV4() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    // set bit versi 4 & variant sesuai standar RFC 4122
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final h = bytes.map(hex).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20, 32)}';
  }
}
