// service peta interaktif pake OpenStreetMap, Nominatim Geocoding, dan GPS HP (gratis tanpa API key)
// ngurus hitung jarak, estimasi waktu antar, zona gratis ongkir, search alamat, sama deteksi GPS
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

// wadah hasil pencarian tempat atau reverse geocoding (koordinat -> alamat lengkap)
class GeocodedPlace {
  final String title;
  final String fullAddress;
  final LatLng position;
  final String distanceText;
  final String etaText;
  final bool isFreeDeliveryZone;

  const GeocodedPlace({
    required this.title,
    required this.fullAddress,
    required this.position,
    required this.distanceText,
    required this.etaText,
    required this.isFreeDeliveryZone,
  });
}

// kumpulan helper peta OpenStreetMap, GPS, dan Nominatim khusus kawasan Kampus UB & Malang
class MapService {
  // kalkulator jarak antar dua titik koordinat lat/lng
  static const Distance _distanceCalc = Distance();

  // titik pusat default di kawasan Kampus UB & Lowokwaru, Kota Malang
  static const LatLng ubCampusCenter = LatLng(-7.9518, 112.6138);
  static const LatLng defaultMalangPoint = LatLng(-7.9467, 112.6138);

  // URL tile peta utama (OpenStreetMap standar, warna penuh & detail jalan lengkap)
  static const String osmStandardTileUrl =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  // URL tile alternatif gaya Humanitarian/HOT (warna lebih hangat & bersih)
  static const String osmWarmTileUrl =
      'https://a.tile.openstreetmap.fr/hot/{z}/{x}/{y}.png';

  // identitas package buat header request ke server OpenStreetMap biar gak kena blokir
  static const String userAgentPackageName = 'com.kateringkita.ub.mobile';

  // hitung jarak dalam meter dari titik asal (defaultnya dari pusat Kampus UB)
  static double calculateDistanceMeters(LatLng target, {LatLng? from}) {
    final origin = from ?? ubCampusCenter;
    return _distanceCalc.as(LengthUnit.Meter, origin, target);
  }

  // rapihin angka jarak biar enak dibaca di UI (contoh: "250 m" atau "1.4 km")
  static String formatDistance(LatLng target, {LatLng? from}) {
    final meters = calculateDistanceMeters(target, from: from);
    if (meters < 1000) {
      return '${meters.round()} m';
    }
    final km = meters / 1000.0;
    return '${km.toStringAsFixed(1)} km';
  }

  // taksiran waktu antar berdasarkan jarak dari pusat kampus
  static String estimateEta(LatLng target) {
    final meters = calculateDistanceMeters(target);
    if (meters <= 600) return '5-8 mnt';
    if (meters <= 1800) return '8-12 mnt';
    if (meters <= 3500) return '12-18 mnt';
    return '18-25 mnt';
  }

  // cek apakah titik ini masuk zona gratis ongkir (maks radius 2,5 km dari Kampus UB)
  static bool isWithinFreeDeliveryZone(LatLng target) {
    final meters = calculateDistanceMeters(target);
    return meters <= 2500;
  }

  // ubah koordinat pin peta jadi nama tempat & alamat lengkap lewat API OpenStreetMap Nominatim
  static Future<GeocodedPlace> reverseGeocode(LatLng point) async {
    final distText = formatDistance(point);
    final etaText = estimateEta(point);
    final freeZone = isWithinFreeDeliveryZone(point);

    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse'
        '?format=jsonv2'
        '&lat=${point.latitude}'
        '&lon=${point.longitude}'
        '&zoom=18'
        '&addressdetails=1'
        '&accept-language=id',
      );

      // nembak Nominatim wajib pasang User-Agent jelas biar gak ditolak server OSM (timeout 5 detik)
      final response = await http.get(
        uri,
        headers: {
          'User-Agent': 'KateringKitaApp/1.0 (UniversitasBrawijaya; Malang)',
          'Accept': 'application/json',
        },
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        // bongkar JSON hasil geocoding jadi komponen alamat (gedung, jalan, kelurahan, kota)
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final displayName = (data['display_name'] ?? '').toString().trim();
        final nameField = (data['name'] ?? '').toString().trim();
        final address = data['address'] is Map
            ? Map<String, dynamic>.from(data['address'])
            : <String, dynamic>{};

        final building = (address['amenity'] ??
                address['building'] ??
                address['university'] ??
                address['shop'] ??
                address['office'] ??
                address['tourism'] ??
                '')
            .toString()
            .trim();
        final road = (address['road'] ??
                address['pedestrian'] ??
                address['residential'] ??
                '')
            .toString()
            .trim();
        final houseNumber = (address['house_number'] ?? '').toString().trim();
        final suburb = (address['suburb'] ??
                address['village'] ??
                address['neighbourhood'] ??
                'Lowokwaru')
            .toString()
            .trim();
        final city = (address['city'] ??
                address['town'] ??
                address['county'] ??
                'Kota Malang')
            .toString()
            .trim();

        // pilih judul tempat yang paling rapi: nama tempat -> gedung -> nama jalan -> potongan display_name
        String title = nameField;
        if (title.isEmpty && building.isNotEmpty) {
          title = building;
        }
        if (title.isEmpty && road.isNotEmpty) {
          title = houseNumber.isNotEmpty
              ? '$road No. $houseNumber, $suburb'
              : '$road, $suburb';
        }
        if (title.isEmpty && displayName.isNotEmpty) {
          final parts = displayName.split(',');
          title = parts.length > 1
              ? '${parts[0].trim()}, ${parts[1].trim()}'
              : parts.first.trim();
        }
        if (title.isEmpty) {
          title = 'Pin Lokasi ($suburb, $city)';
        }

        // kalo display_name kosong, rakit sendiri alamat lengkapnya dari data yang ada
        String cleanFullAddress = displayName;
        if (cleanFullAddress.isEmpty) {
          cleanFullAddress =
              '$title, $suburb, $city (${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)})';
        }

        return GeocodedPlace(
          title: title,
          fullAddress: cleanFullAddress,
          position: point,
          distanceText: distText,
          etaText: etaText,
          isFreeDeliveryZone: freeZone,
        );
      }
    } catch (e) {
      // kalo internet mati atau Nominatim timeout, catat di log lalu pakai fallback koordinat di bawah
      debugPrint('Nominatim reverse geocode fallback: $e');
    }

    // fallback lokal kalo gagal reverse geocode: tampilin koordinatnya aja biar user tetap bisa pilih pin
    return GeocodedPlace(
      title:
          'Titik Pin (${point.latitude.toStringAsFixed(4)}, ${point.longitude.toStringAsFixed(4)})',
      fullAddress:
          'Lowokwaru, Kota Malang, Jawa Timur (${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)})',
      position: point,
      distanceText: distText,
      etaText: etaText,
      isFreeDeliveryZone: freeZone,
    );
  }

  // cari nama jalan/gedung di sekitar Malang lewat API search OpenStreetMap Nominatim
  static Future<List<GeocodedPlace>> searchMalangPlaces(String query) async {
    final cleanQuery = query.trim();
    // jangan nembak API kalo huruf yang diketik masih kurang dari 2 karakter
    if (cleanQuery.length < 2) return [];

    try {
      // otomatis selipin kata "Malang" kalo user belum ngetik biar hasilnya fokus ke area Malang
      final searchQ = cleanQuery.toLowerCase().contains('malang')
          ? cleanQuery
          : '$cleanQuery Malang';

      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/search'
        '?q=${Uri.encodeQueryComponent(searchQ)}'
        '&format=jsonv2'
        '&addressdetails=1'
        '&limit=6'
        '&countrycodes=id'
        '&accept-language=id',
      );

      final response = await http.get(
        uri,
        headers: {
          'User-Agent': 'KateringKitaApp/1.0 (UniversitasBrawijaya; Malang)',
          'Accept': 'application/json',
        },
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is List) {
          // ubah tiap hasil JSON Nominatim jadi object GeocodedPlace lengkap sama jarak & ETA
          return decoded.map((item) {
            final map = Map<String, dynamic>.from(item as Map);
            final lat =
                double.tryParse(map['lat']?.toString() ?? '') ?? -7.9518;
            final lon =
                double.tryParse(map['lon']?.toString() ?? '') ?? 112.6138;
            final pos = LatLng(lat, lon);
            final displayName = (map['display_name'] ?? '').toString();
            final name = (map['name'] ?? '').toString().trim();
            final title = name.isNotEmpty
                ? name
                : displayName.split(',').first.trim();

            return GeocodedPlace(
              title: title,
              fullAddress: displayName,
              position: pos,
              distanceText: formatDistance(pos),
              etaText: estimateEta(pos),
              isFreeDeliveryZone: isWithinFreeDeliveryZone(pos),
            );
          }).toList();
        }
      }
    } catch (e) {
      debugPrint('Nominatim search fallback: $e');
    }
    return [];
  }

  // ambil posisi GPS asli HP user (kalo gagal atau lokasi emulator nyasar ke luar negeri, fallback ke Malang)
  static Future<(LatLng, bool)> detectUserGpsLocation() async {
    try {
      // cek dulu GPS perangkat lagi nyala apa gak
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (serviceEnabled) {
        // cek izin lokasi, kalo belum diizinin langsung minta ke user
        LocationPermission permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }

        if (permission == LocationPermission.whileInUse ||
            permission == LocationPermission.always) {
          // ambil koordinat GPS akurasi tinggi (dibatasi 5 detik biar gak nunggu kelamaan)
          final pos = await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              timeLimit: Duration(seconds: 5),
            ),
          );

          // pastiin koordinatnya di Indonesia (emulator Android defaultnya suka di California US)
          final isInsideIndonesia = pos.latitude >= -11.5 &&
              pos.latitude <= 6.5 &&
              pos.longitude >= 94.0 &&
              pos.longitude <= 141.5;

          if (isInsideIndonesia) {
            return (LatLng(pos.latitude, pos.longitude), true);
          }
        }
      }
    } catch (e) {
      debugPrint('GPS location fallback to Malang: $e');
    }

    // fallback ke titik default Malang & kasih flag false (bukan GPS asli)
    return (defaultMalangPoint, false);
  }
}
