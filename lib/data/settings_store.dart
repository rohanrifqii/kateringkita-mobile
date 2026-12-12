// penyimpan titik lokasi pengantaran aktif, riwayat lokasi, & buku alamat favorit
// datanya dipisah per akun (berdasarkan email sesi) biar gak kecampur pas ganti akun

import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'token_store.dart';

// cetakan data 1 entri lokasi buat disimpen dalam bentuk JSON di SharedPreferences
class StoredLocationEntry {
  final String id;
  final String name;
  final String fullAddress;
  final String distance;
  final double latitude;
  final double longitude;
  final String? recipient;
  final String? phone;
  final String updatedAt;

  const StoredLocationEntry({
    required this.id,
    required this.name,
    required this.fullAddress,
    required this.distance,
    required this.latitude,
    required this.longitude,
    this.recipient,
    this.phone,
    this.updatedAt = 'Baru saja',
  });

  // ubah objek lokasi jadi Map biar gampang di-encode jadi teks JSON
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'fullAddress': fullAddress,
        'distance': distance,
        'latitude': latitude,
        'longitude': longitude,
        'recipient': recipient,
        'phone': phone,
        'updatedAt': updatedAt,
      };

  // bangun lagi objek lokasi dari Map JSON (kalo koordinat hilang, pakai default Malang)
  factory StoredLocationEntry.fromJson(Map<String, dynamic> json) {
    return StoredLocationEntry(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      fullAddress: (json['fullAddress'] ?? '').toString(),
      distance: (json['distance'] ?? '').toString(),
      latitude: (json['latitude'] is num)
          ? (json['latitude'] as num).toDouble()
          : SettingsStore.defaultLat,
      longitude: (json['longitude'] is num)
          ? (json['longitude'] as num).toDouble()
          : SettingsStore.defaultLng,
      recipient: json['recipient']?.toString(),
      phone: json['phone']?.toString(),
      updatedAt: (json['updatedAt'] ?? 'Tersimpan').toString(),
    );
  }
}

// gudang pengaturan alamat pengantaran & riwayat lokasi yang terikat ke akun aktif
class SettingsStore {
  static final _prefs = SharedPreferencesAsync();

  // teks & koordinat default (area Kota Malang) pas user belum pernah set alamat
  static const defaultMeetingPoint = 'Pilih Lokasi Pengantaran';
  static const defaultMeetingAddress =
      'Belum ada lokasi yang diatur. Ketuk untuk memilih titik lokasi di peta.';
  static const defaultLat = -7.9467;
  static const defaultLng = 112.6138;

  // bikin akhiran kunci unik dari email user biar data tiap akun gak tabrakan
  static Future<String> _userScope() async {
    final email = await TokenStore.readSessionEmail();
    // kalo belum login, masukin ke ruang 'guest'
    if (email == null || email.trim().isEmpty) {
      return 'guest';
    }
    // ganti karakter selain huruf/angka jadi underscore biar aman buat nama key
    return email.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_');
  }

  // cek apakah user sekarang udah pernah ngatur titik pengantaran minimal 1 kali
  static Future<bool> hasUserSetLocation() async {
    final scope = await _userScope();
    final saved = await _prefs.getString('loc_active_name_$scope');
    return saved != null && saved.trim().isNotEmpty;
  }

  // simpan titik lokasi aktif baru; kalo sebelumnya udah ada yang beda, lempar yang lama ke riwayat
  static Future<void> saveMeetingPoint(
    String value, {
    String? fullAddress,
    double? latitude,
    double? longitude,
    String? distance,
  }) async {
    final scope = await _userScope();
    final cleanName = value.trim();
    // nama lokasinya kosong, gak usah disimpen
    if (cleanName.isEmpty) return;

    // baca dulu data lokasi aktif yang lama sebelum ditimpa
    final prevName = await _prefs.getString('loc_active_name_$scope');
    final prevAddr = await _prefs.getString('loc_active_addr_$scope');
    final prevLat = await _prefs.getDouble('loc_active_lat_$scope');
    final prevLng = await _prefs.getDouble('loc_active_lng_$scope');
    final prevDist = await _prefs.getString('loc_active_dist_$scope');

    // kalo lokasi lama ada dan beda dari yang baru, pindahin lokasi lama ke daftar riwayat
    if (prevName != null &&
        prevName.trim().isNotEmpty &&
        prevName.trim().toLowerCase() != cleanName.toLowerCase()) {
      final historyList = await loadLocationHistory();
      final prevEntry = StoredLocationEntry(
        id: 'hist_${DateTime.now().millisecondsSinceEpoch}',
        name: prevName,
        fullAddress: prevAddr ?? '$prevName, Kota Malang',
        distance: prevDist ?? '',
        latitude: prevLat ?? defaultLat,
        longitude: prevLng ?? defaultLng,
        updatedAt: 'Pernah digunakan',
      );

      // buang yang namanya kembar & jangan sampai lokasi aktif sekarang ikut nongol di riwayat
      historyList.removeWhere(
        (e) =>
            e.name.trim().toLowerCase() == prevName.trim().toLowerCase() ||
            e.name.trim().toLowerCase() == cleanName.toLowerCase(),
      );
      historyList.insert(0, prevEntry);

      // mentok simpan 10 riwayat terakhir aja biar storage gak penuh
      final trimmed = historyList.take(10).toList();
      await _saveHistoryRaw(scope, trimmed);
    } else {
      // kalo lokasi baru kebetulan ada di daftar riwayat, hapus dari situ biar gak dobel
      final historyList = await loadLocationHistory();
      final beforeLen = historyList.length;
      historyList.removeWhere(
        (e) => e.name.trim().toLowerCase() == cleanName.toLowerCase(),
      );
      if (historyList.length != beforeLen) {
        await _saveHistoryRaw(scope, historyList);
      }
    }

    // baru deh simpan detail lokasi aktif terbaru milik user ini ke storage
    await _prefs.setString('loc_active_name_$scope', cleanName);
    if (fullAddress != null && fullAddress.isNotEmpty) {
      await _prefs.setString('loc_active_addr_$scope', fullAddress);
    }
    if (latitude != null) {
      await _prefs.setDouble('loc_active_lat_$scope', latitude);
    }
    if (longitude != null) {
      await _prefs.setDouble('loc_active_lng_$scope', longitude);
    }
    if (distance != null && distance.isNotEmpty) {
      await _prefs.setString('loc_active_dist_$scope', distance);
    }
  }

  // ambil nama titik pengantaran aktif; kalo belum diatur kasih teks ajakan default
  static Future<String> loadMeetingPoint() async {
    final scope = await _userScope();
    final saved = await _prefs.getString('loc_active_name_$scope');
    if (saved == null || saved.trim().isEmpty) {
      return defaultMeetingPoint;
    }
    return saved;
  }

  // ambil teks alamat lengkap aktif; kalo kosong balikin pesan default
  static Future<String> loadMeetingAddress() async {
    final scope = await _userScope();
    final saved = await _prefs.getString('loc_active_addr_$scope');
    if (saved == null || saved.trim().isEmpty) {
      return defaultMeetingAddress;
    }
    return saved;
  }

  // ambil pasangan koordinat (lat, lng) aktif, fallback ke titik default Malang
  static Future<(double, double)> loadMeetingCoordinates() async {
    final scope = await _userScope();
    final lat = await _prefs.getDouble('loc_active_lat_$scope') ?? defaultLat;
    final lng = await _prefs.getDouble('loc_active_lng_$scope') ?? defaultLng;
    return (lat, lng);
  }

  // ---------------- RIWAYAT LOKASI PER USER ----------------

  // baca daftar riwayat lokasi dari string JSON di storage lokal
  static Future<List<StoredLocationEntry>> loadLocationHistory() async {
    final scope = await _userScope();
    final raw = await _prefs.getString('loc_history_list_$scope');
    // belum ada riwayat sama sekali, balikin list kosong
    if (raw == null || raw.isEmpty) return [];
    try {
      // bongkar JSON jadi list objek StoredLocationEntry
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => StoredLocationEntry.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    // kalo JSON rusak atau gagal decode, amanin balikin kosong aja
    return [];
  }

  // ubah list riwayat jadi string JSON lalu tulis ke SharedPreferences
  static Future<void> _saveHistoryRaw(
    String scope,
    List<StoredLocationEntry> entries,
  ) async {
    final raw = jsonEncode(entries.map((e) => e.toJson()).toList());
    await _prefs.setString('loc_history_list_$scope', raw);
  }

  // hapus satu item riwayat lokasi tertentu berdasarkan ID-nya
  static Future<void> deleteHistoryEntry(String id) async {
    final scope = await _userScope();
    final list = await loadLocationHistory();
    list.removeWhere((e) => e.id == id);
    await _saveHistoryRaw(scope, list);
  }

  // hapus total semua riwayat lokasi milik user yang lagi login
  static Future<void> clearLocationHistory() async {
    final scope = await _userScope();
    await _prefs.remove('loc_history_list_$scope');
  }

  // ---------------- ALAMAT FAVORIT TERSIMPAN PER USER ----------------

  // baca daftar alamat tersimpan (rumah, kantor, kos, dll) dari JSON lokal
  static Future<List<StoredLocationEntry>> loadSavedAddresses() async {
    final scope = await _userScope();
    final raw = await _prefs.getString('loc_saved_addresses_$scope');
    if (raw == null || raw.isEmpty) return [];
    try {
      // decode teks JSON jadi list alamat favorit
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => StoredLocationEntry.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (_) {}
    return [];
  }

  // simpan seluruh buku alamat tersimpan milik user dalam format JSON
  static Future<void> saveAddressBook(List<StoredLocationEntry> entries) async {
    final scope = await _userScope();
    final raw = jsonEncode(entries.map((e) => e.toJson()).toList());
    await _prefs.setString('loc_saved_addresses_$scope', raw);
  }
}
