// halaman buat milih titik lokasi pengiriman di peta OpenStreetMap
// bisa tap peta langsung, cari alamat online, deteksi GPS HP, atau pilih alamat tersimpan & riwayat
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../core/app_colors.dart';
import '../../core/app_text_styles.dart';
import '../../data/auth_repository.dart';
import '../../data/settings_store.dart';
import '../../services/map_service.dart';

// model data lokasi pengantaran (nama tempat, alamat lengkap, jarak, sama koordinat lat-lng)
class DeliveryLocation {
  final String id;
  final String name;
  final String fullAddress;
  final String distance;
  final double latitude;
  final double longitude;
  final String? recipient;
  final String? phone;
  final bool isSaved;

  const DeliveryLocation({
    required this.id,
    required this.name,
    required this.fullAddress,
    required this.distance,
    this.latitude = SettingsStore.defaultLat,
    this.longitude = SettingsStore.defaultLng,
    this.recipient,
    this.phone,
    this.isSaved = false,
  });

  // getter praktis biar koordinat langsung siap dipakai flutter_map
  LatLng get latLng => LatLng(latitude, longitude);

  // duplikat objek lokasi sambil ubah beberapa field tertentu doang
  DeliveryLocation copyWith({
    String? id,
    String? name,
    String? fullAddress,
    String? distance,
    double? latitude,
    double? longitude,
    String? recipient,
    String? phone,
    bool? isSaved,
  }) {
    return DeliveryLocation(
      id: id ?? this.id,
      name: name ?? this.name,
      fullAddress: fullAddress ?? this.fullAddress,
      distance: distance ?? this.distance,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      recipient: recipient ?? this.recipient,
      phone: phone ?? this.phone,
      isSaved: isSaved ?? this.isSaved,
    );
  }

  // ubah model ini jadi format penyimpanan lokal buat dimasukin ke SettingsStore
  StoredLocationEntry toStoredEntry({String updatedAt = 'Baru saja'}) {
    return StoredLocationEntry(
      id: id,
      name: name,
      fullAddress: fullAddress,
      distance: distance,
      latitude: latitude,
      longitude: longitude,
      recipient: recipient,
      phone: phone,
      updatedAt: updatedAt,
    );
  }

  // kebalikannya: ubah data mentah dari penyimpanan lokal balik jadi DeliveryLocation
  factory DeliveryLocation.fromStoredEntry(
    StoredLocationEntry entry, {
    bool isSaved = false,
  }) {
    return DeliveryLocation(
      id: entry.id,
      name: entry.name,
      fullAddress: entry.fullAddress,
      distance: entry.distance,
      latitude: entry.latitude,
      longitude: entry.longitude,
      recipient: entry.recipient,
      phone: entry.phone,
      isSaved: isSaved,
    );
  }
}

// halaman utama picker lokasi pakai OpenStreetMap (gratis, gak butuh API key Google Maps)
class LocationPickerScreen extends StatefulWidget {
  final String? currentLocationName;
  final double? initialLat;
  final double? initialLng;

  const LocationPickerScreen({
    super.key,
    this.currentLocationName,
    this.initialLat,
    this.initialLng,
  });

  // sambungin widget ini ke state-nya
  @override
  State<LocationPickerScreen> createState() => _LocationPickerScreenState();
}

// state pengatur peta, pencarian, GPS, animasi pin, dan daftar alamat
class _LocationPickerScreenState extends State<LocationPickerScreen>
    with SingleTickerProviderStateMixin {
  // controller buat gerakin kamera peta sama baca teks di search bar
  final MapController _mapController = MapController();
  final TextEditingController _searchController = TextEditingController();

  // flag status UI (loading GPS, reverse geocode, search online, expand peta, layer peta, zoom)
  String _searchQuery = '';
  bool _isLocatingGps = false;
  bool _isReverseGeocoding = false;
  bool _isSearchingOnline = false;
  bool _isMapExpanded = false;
  bool _useWarmOsmLayer = false; // false = OSM Standard, true = OSM HOT Warm
  bool _isInitialized = false;
  double _currentZoom = 16.0;

  // data penerima default dari profil user yang lagi login
  String _userName = 'Pengguna';
  String _userPhone = '';

  // timer debounce search + penampung hasil cari online, alamat favorit, dan riwayat
  Timer? _searchDebounce;
  List<DeliveryLocation> _onlineSearchResults = [];
  List<DeliveryLocation> _savedAddresses = [];
  List<DeliveryLocation> _locationHistory = [];

  // lokasi yang lagi kepilih sekarang + controller animasi denyut pin merah
  late DeliveryLocation _selectedLocation;
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  // jalan sekali pas halaman pertama dibuka: siapin animasi pin, koordinat awal, lalu load data user
  @override
  void initState() {
    super.initState();
    // bikin pin peta berdenyut pelan bolak-balik biar kelihatan aktif
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 0.92, end: 1.12).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    // pakai koordinat kiriman halaman sebelumnya, kalau kosong pakai default Malang
    final initLat = widget.initialLat ?? SettingsStore.defaultLat;
    final initLng = widget.initialLng ?? SettingsStore.defaultLng;
    final initPos = LatLng(initLat, initLng);

    // isi lokasi sementara dulu sebelum data asli dari storage/geocoding selesai dimuat
    _selectedLocation = DeliveryLocation(
      id: 'initial_pin',
      name: (widget.currentLocationName != null &&
              widget.currentLocationName!.trim().isNotEmpty &&
              widget.currentLocationName != SettingsStore.defaultMeetingPoint)
          ? widget.currentLocationName!
          : 'Memuat titik lokasi...',
      fullAddress: 'Ketuk peta atau tombol GPS Saya untuk memilih titik lokasi',
      distance: MapService.formatDistance(initPos),
      latitude: initLat,
      longitude: initLng,
    );

    _initializeUserLocationData();
  }

  // ambil profil user, alamat tersimpan, riwayat, dan lokasi terakhir dari DB & storage lokal
  Future<void> _initializeUserLocationData() async {
    // 1. ambil nama & nomor HP user yang lagi login (kalau gagal biarin pakai default)
    try {
      final user = await const AuthRepository().currentUser();
      if (user != null) {
        _userName = user.fullName;
        _userPhone = user.phone;
      }
    } catch (_) {}

    // 2. cek apakah user udah pernah set lokasi, sekalian load alamat favorit & riwayatnya
    final hasSetLoc = await SettingsStore.hasUserSetLocation();
    final savedEntries = await SettingsStore.loadSavedAddresses();
    final historyEntries = await SettingsStore.loadLocationHistory();

    // jaga-jaga kalau halaman udah keburu ditutup pas await kelar
    if (!mounted) return;

    // simpan hasil load ke state biar UI langsung update
    setState(() {
      _savedAddresses = savedEntries
          .map((e) => DeliveryLocation.fromStoredEntry(e, isSaved: true))
          .toList();
      _locationHistory = historyEntries
          .map((e) => DeliveryLocation.fromStoredEntry(e))
          .toList();
      _isInitialized = true;
    });

    // kalau user udah pernah nyimpan titik lokasi, langsung pakai titik itu dan geser petanya
    if (hasSetLoc) {
      final savedName = await SettingsStore.loadMeetingPoint();
      final savedAddr = await SettingsStore.loadMeetingAddress();
      final (lat, lng) = await SettingsStore.loadMeetingCoordinates();
      if (!mounted) return;
      final pos = LatLng(lat, lng);
      setState(() {
        _selectedLocation = DeliveryLocation(
          id: 'active_user_loc',
          name: savedName,
          fullAddress: savedAddr,
          distance: MapService.formatDistance(pos),
          latitude: lat,
          longitude: lng,
        );
      });
      // pindahin kamera peta ke koordinat tersimpan (try-catch biar aman kalau map belum siap render)
      try {
        _mapController.move(pos, _currentZoom);
      } catch (_) {}
    } else {
      // kalau akun baru / belum pernah pilih lokasi, ubah koordinat awal jadi nama jalan (reverse geocode)
      _reverseGeocodePin(_selectedLocation.latLng, moveCamera: false);
    }
  }

  // beresin timer dan semua controller pas halaman ditutup biar gak bocor memori
  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _pulseController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  // dipanggil tiap kali user ngetik di search bar
  void _onSearchChanged(String val) {
    final trimmed = val.trim();
    // update teks pencarian; kalau kosong langsung bersihin hasil & matiin loading
    setState(() {
      _searchQuery = trimmed;
      if (trimmed.isEmpty) {
        _onlineSearchResults = [];
        _isSearchingOnline = false;
      }
    });

    // batalkan timer sebelumnya biar request lama gak ikut jalan
    _searchDebounce?.cancel();
    // minimal 2 huruf baru cari ke API biar hasilnya gak ngawur
    if (trimmed.length >= 2) {
      setState(() => _isSearchingOnline = true);
      // debounce 400ms: nunggu user berhenti ngetik bentar baru nembak API biar gak spam
      _searchDebounce = Timer(const Duration(milliseconds: 400), () async {
        final places = await MapService.searchMalangPlaces(trimmed);
        if (!mounted) return;
        // ubah hasil pencarian dari MapService jadi list DeliveryLocation
        setState(() {
          _isSearchingOnline = false;
          _onlineSearchResults = places
              .map(
                (p) => DeliveryLocation(
                  id: 'osm_${p.position.latitude}_${p.position.longitude}',
                  name: p.title,
                  fullAddress: p.fullAddress,
                  distance: p.distanceText,
                  latitude: p.position.latitude,
                  longitude: p.position.longitude,
                ),
              )
              .toList();
        });
      });
    }
  }

  // arahin kamera peta ke lokasi yang dipilih user & jadikan pilihan aktif
  void _focusLocationOnMap(DeliveryLocation location, {double zoom = 16.5}) {
    // turunin keyboard biar peta kelihatan lega
    FocusScope.of(context).unfocus();
    setState(() {
      _selectedLocation = location.copyWith(
        distance: MapService.formatDistance(location.latLng),
      );
      _currentZoom = zoom;
    });
    // geser peta ke titik lokasi terpilih
    try {
      _mapController.move(location.latLng, zoom);
    } catch (_) {}
  }

  // pas user ketuk titik mana aja di peta, langsung pindahin pin & cari nama jalannya
  Future<void> _onMapTapped(TapPosition tapPosition, LatLng point) async {
    FocusScope.of(context).unfocus();
    await _reverseGeocodePin(point, moveCamera: true);
  }

  // ubah koordinat lat-lng jadi nama tempat & alamat yang bisa dibaca manusia (reverse geocoding)
  Future<void> _reverseGeocodePin(LatLng point, {bool moveCamera = true}) async {
    // tampilkan status loading & koordinat mentah dulu sambil nunggu respon API
    setState(() {
      _isReverseGeocoding = true;
      _selectedLocation = DeliveryLocation(
        id: 'pin_${point.latitude}_${point.longitude}',
        name: 'Memuat nama jalan...',
        fullAddress:
            'Koordinat ${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}',
        distance: MapService.formatDistance(point),
        latitude: point.latitude,
        longitude: point.longitude,
      );
    });

    // kalau diminta geser kamera, arahin peta ke titik pin yang baru
    if (moveCamera) {
      try {
        _mapController.move(point, _currentZoom);
      } catch (_) {}
    }

    // panggil API reverse geocoding buat dapetin nama jalan aslinya
    final place = await MapService.reverseGeocode(point);
    if (!mounted) return;

    // matiin loading dan tempel nama tempat & alamat hasil geocoding
    setState(() {
      _isReverseGeocoding = false;
      _selectedLocation = DeliveryLocation(
        id: 'pin_${point.latitude}_${point.longitude}',
        name: place.title,
        fullAddress: place.fullAddress,
        distance: place.distanceText,
        latitude: point.latitude,
        longitude: point.longitude,
      );
    });
  }

  // simpan lokasi terpilih ke storage lokal lalu balikin datanya ke halaman checkout/sebelumnya
  Future<void> _confirmAndReturnLocation(DeliveryLocation location) async {
    // kalau nama tempatnya masih "Memuat...", ganti nama fallback biar gak aneh di checkout
    final finalName =
        location.name.startsWith('Memuat') ? 'Titik Pin Malang' : location.name;
    final cleanLocation = location.copyWith(name: finalName);

    // simpan titik lokasi aktif ke SettingsStore (otomatis sekalian nyatet ke riwayat)
    await SettingsStore.saveMeetingPoint(
      cleanLocation.name,
      fullAddress: cleanLocation.fullAddress,
      latitude: cleanLocation.latitude,
      longitude: cleanLocation.longitude,
      distance: cleanLocation.distance,
    );
    if (!mounted) return;
    // tutup halaman ini sambil ngirim balik lokasi yang dipilih
    Navigator.pop(context, cleanLocation);
  }

  // minta izin & deteksi lokasi GPS HP user sekarang, lalu ubah ke alamat
  Future<void> _detectCurrentLocation() async {
    setState(() => _isLocatingGps = true);

    // ambil koordinat GPS (atau fallback Malang kalau GPS mati/ditolak) terus reverse geocode
    final (gpsPoint, isRealDeviceGps) =
        await MapService.detectUserGpsLocation();
    final geocoded = await MapService.reverseGeocode(gpsPoint);

    if (!mounted) return;

    // bungkus hasil GPS jadi objek DeliveryLocation
    final resolvedLocation = DeliveryLocation(
      id: 'gps_${DateTime.now().millisecondsSinceEpoch}',
      name: geocoded.title,
      fullAddress: geocoded.fullAddress,
      distance: '${geocoded.distanceText} (GPS)',
      latitude: gpsPoint.latitude,
      longitude: gpsPoint.longitude,
      recipient: _userName,
      phone: _userPhone,
    );

    // matiin loading GPS, set lokasi terpilih, dan zoom dekat ke titiknya
    setState(() {
      _isLocatingGps = false;
      _selectedLocation = resolvedLocation;
      _currentZoom = 17.0;
    });

    try {
      _mapController.move(gpsPoint, 17.0);
    } catch (_) {}

    // kasih notif SnackBar biar user tahu GPS-nya kedeteksi beneran atau cuma fallback
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.my_location_rounded, color: Colors.white, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isRealDeviceGps
                    ? 'GPS terdeteksi: ${resolvedLocation.name}'
                    : 'Peta diarahkan ke kawasan Malang (${resolvedLocation.name})',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        backgroundColor: AppColors.primary,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  // hapus satu item dari daftar riwayat lokasi lalu refresh list-nya
  Future<void> _deleteHistoryItem(String id) async {
    await SettingsStore.deleteHistoryEntry(id);
    final updated = await SettingsStore.loadLocationHistory();
    if (!mounted) return;
    setState(() {
      _locationHistory = updated
          .map((e) => DeliveryLocation.fromStoredEntry(e))
          .toList();
    });
  }

  // hapus seluruh riwayat lokasi sekaligus
  Future<void> _clearAllHistory() async {
    await SettingsStore.clearLocationHistory();
    if (!mounted) return;
    setState(() {
      _locationHistory = [];
    });
  }

  // hapus satu alamat favorit dari list lokal lalu timpa ulang di storage
  Future<void> _deleteSavedAddress(String id) async {
    setState(() {
      _savedAddresses.removeWhere((e) => e.id == id);
    });
    await SettingsStore.saveAddressBook(
      _savedAddresses.map((e) => e.toStoredEntry()).toList(),
    );
  }

  // buka bottom sheet buat nyimpan titik pin aktif sekarang ke daftar alamat favorit
  void _showAddAddressSheet() {
    // isi otomatis input nama & alamat pakai data pin yang lagi aktif
    final nameCtrl = TextEditingController(
      text: _selectedLocation.name.startsWith('Memuat')
          ? ''
          : _selectedLocation.name,
    );
    final addressCtrl = TextEditingController(
      text: _selectedLocation.fullAddress,
    );
    final noteCtrl = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        // padding bawah ikut tinggi keyboard (viewInsets.bottom) biar form gak ketutup
        return Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // header modal + tombol tutup (X)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      'Simpan Titik Pin ke Alamat Saya',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.h3.copyWith(fontSize: 16),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    // tutup bottom sheet
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              // badge info koordinat pin yang bakal disimpan
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.pin_drop_rounded,
                      size: 14,
                      color: AppColors.primaryDark,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Koordinat Pin: ${_selectedLocation.latitude.toStringAsFixed(5)}, ${_selectedLocation.longitude.toStringAsFixed(5)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primaryDark,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // input label/nama tempat (misal: Kos Dinoyo)
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nama Tempat / Label Alamat',
                  hintText: 'Cth: Kos Dinoyo / Gedung F FILKOM UB',
                ),
              ),
              const SizedBox(height: 12),
              // input detail alamat lengkap
              TextField(
                controller: addressCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Alamat Lengkap',
                  hintText: 'Cth: Jl. MT Haryono No. 12, Lowokwaru, Malang',
                ),
              ),
              const SizedBox(height: 12),
              // input patokan opsional buat bantu kurir nemuin lokasi
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Patokan / Catatan (Opsional)',
                  hintText: 'Cth: Pagar hitam depan warung',
                ),
              ),
              const SizedBox(height: 20),
              // tombol simpan alamat favorit baru
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  // validasi nama & alamat gak boleh kosong, lalu simpan ke list & SettingsStore
                  onPressed: () async {
                    final name = nameCtrl.text.trim();
                    final addr = addressCtrl.text.trim();
                    final note = noteCtrl.text.trim();
                    if (name.isNotEmpty && addr.isNotEmpty) {
                      // kalau ada patokan, tempelin di belakang alamat lengkap
                      final fullAddrWithNote =
                          note.isNotEmpty ? '$addr (Patokan: $note)' : addr;
                      final newLoc = DeliveryLocation(
                        id: 'saved_${DateTime.now().millisecondsSinceEpoch}',
                        name: name,
                        fullAddress: fullAddrWithNote,
                        distance:
                            MapService.formatDistance(_selectedLocation.latLng),
                        latitude: _selectedLocation.latitude,
                        longitude: _selectedLocation.longitude,
                        recipient: _userName,
                        phone: _userPhone.isNotEmpty ? _userPhone : null,
                        isSaved: true,
                      );
                      // masukin ke urutan paling atas & langsung pilih alamat baru ini
                      setState(() {
                        _savedAddresses.insert(0, newLoc);
                        _selectedLocation = newLoc;
                      });
                      // simpan permanen ke storage lokal
                      await SettingsStore.saveAddressBook(
                        _savedAddresses.map((e) => e.toStoredEntry()).toList(),
                      );
                      if (!ctx.mounted) return;
                      Navigator.pop(ctx);
                    }
                  },
                  child: const Text(
                    'Simpan Alamat',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // susun tampilan utama halaman: appBar search, peta interaktif, list alamat, dan tombol konfirmasi bawah
  @override
  Widget build(BuildContext context) {
    // cek apakah titik pin masuk zona gratis ongkir & hitung estimasi waktu antar
    final isFreeOngkir =
        MapService.isWithinFreeDeliveryZone(_selectedLocation.latLng);
    final eta = MapService.estimateEta(_selectedLocation.latLng);

    return Scaffold(
      backgroundColor: AppColors.background,
      // header custom berisi tombol back sama kolom pencarian alamat
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(64),
        child: SafeArea(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.surface,
              border: Border(
                bottom: BorderSide(
                  color: AppColors.cardBorder.withValues(alpha: 0.6),
                ),
              ),
            ),
            child: Row(
              children: [
                // tombol balik tanpa milih lokasi baru
                IconButton(
                  icon: const Icon(
                    Icons.arrow_back_rounded,
                    color: AppColors.primary,
                  ),
                  onPressed: () => Navigator.pop(context),
                ),
                const SizedBox(width: 4),
                // kotak search bar cari alamat Malang
                Expanded(
                  child: Container(
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppColors.secondaryBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.cardBorder.withValues(alpha: 0.7),
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        Icon(
                          Icons.search_rounded,
                          color: AppColors.textMuted,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _searchController,
                            onChanged: _onSearchChanged,
                            style:
                                AppTextStyles.bodyMedium.copyWith(fontSize: 13),
                            decoration: InputDecoration(
                              hintText:
                                  'Cari jalan, gedung, atau tempat di Malang...',
                              hintStyle: AppTextStyles.bodyMedium.copyWith(
                                color: AppColors.textMuted,
                                fontSize: 12.5,
                              ),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              contentPadding: EdgeInsets.zero,
                              isDense: true,
                            ),
                          ),
                        ),
                        // spinner kecil kalau lagi nunggu hasil search API
                        if (_isSearchingOnline)
                          const Padding(
                            padding: EdgeInsets.only(right: 6),
                            child: SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.primary,
                              ),
                            ),
                          ),
                        // kalau ada teks, munculin tombol X buat bersihin search; kalau kosong tampil ikon peta
                        if (_searchQuery.isNotEmpty)
                          GestureDetector(
                            onTap: () {
                              _searchController.clear();
                              _onSearchChanged('');
                            },
                            child: Icon(
                              Icons.clear_rounded,
                              size: 18,
                              color: AppColors.textMuted,
                            ),
                          )
                        else
                          const Icon(
                            Icons.map_outlined,
                            color: AppColors.primary,
                            size: 20,
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      // konten utama bisa discroll: banner panduan, peta, dan daftar alamat/hasil cari
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // banner kuning petunjuk cara pilih titik di peta
            _buildWarningBanner(),

            // kartu peta OpenStreetMap + detail alamat pin + tombol GPS Saya
            _buildInteractiveMapCard(
              isFreeOngkir: isFreeOngkir,
              eta: eta,
            ),

            const SizedBox(height: 14),

            // kalau lagi ngetik di search bar tampilkan hasil pencarian; kalau gak, tampilkan favorit & riwayat
            if (_searchQuery.isNotEmpty) ...[
              _buildSearchResultsSection(),
              const SizedBox(height: 24),
            ] else ...[
              // daftar alamat favorit yang disimpan user
              _buildSavedAddressSection(),
              const SizedBox(height: 16),

              // riwayat lokasi yang pernah dipakai sebelumnya
              _buildLocationHistorySection(),
              const SizedBox(height: 24),
            ],
          ],
        ),
      ),
      // bar bawah berisi tombol final buat konfirmasi & pakai titik lokasi ini
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border(
            top: BorderSide(color: AppColors.cardBorder.withValues(alpha: 0.6)),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, -3),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                  elevation: 0,
                ),
                // tombol dimatiin sementara pas lagi reverse geocoding biar gak kirim alamat kosong
                onPressed: _isReverseGeocoding
                    ? null
                    : () => _confirmAndReturnLocation(_selectedLocation),
                icon: const Icon(
                  Icons.check_circle_outline_rounded,
                  color: Colors.white,
                  size: 20,
                ),
                label: Text(
                  'Pilih & Konfirmasi Lokasi Ini',
                  style: AppTextStyles.bodyLarge.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ---------- Komponen UI ----------

  // banner kuning singkat di atas peta biar user paham cara milih titik
  Widget _buildWarningBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      color: const Color(0xFFFFFBEB),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: const BoxDecoration(
              color: Color(0xFFFEF3C7),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.touch_app_rounded,
              size: 15,
              color: Color(0xFFD97706),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Ketuk titik mana saja di peta atau gunakan tombol GPS Saya untuk menentukan titik lokasi pengantaranmu.',
              style: AppTextStyles.bodySmall.copyWith(
                color: const Color(0xFF92400E),
                fontSize: 11.5,
                height: 1.3,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // kartu utama isi peta OpenStreetMap, pin marker, tombol kontrol peta, info alamat aktif & tombol GPS
  Widget _buildInteractiveMapCard({
    required bool isFreeOngkir,
    required String eta,
  }) {
    // tinggi peta bisa melar pas tombol fullscreen ditekan
    final mapHeight = _isMapExpanded ? 400.0 : 255.0;

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          // 1. area peta interaktif (pakai AnimatedContainer biar transisi expand/shrink mulus)
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(15)),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
              height: mapHeight,
              width: double.infinity,
              child: Stack(
                children: [
                  // widget peta utama dari package flutter_map
                  FlutterMap(
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter: _selectedLocation.latLng,
                      initialZoom: _currentZoom,
                      minZoom: 12.0,
                      maxZoom: 19.0,
                      onTap: _onMapTapped,
                      // simpan level zoom terbaru tiap user pinch/zoom manual
                      onPositionChanged: (camera, hasGesture) {
                        _currentZoom = camera.zoom;
                      },
                      // matiin fitur putar peta biar user gak pusing utara-selatannya kebalik
                      interactionOptions: const InteractionOptions(
                        flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                      ),
                    ),
                    children: [
                      // layer gambar ubin peta dari server OpenStreetMap (bisa ganti gaya standar/warm)
                      TileLayer(
                        urlTemplate: _useWarmOsmLayer
                            ? MapService.osmWarmTileUrl
                            : MapService.osmStandardTileUrl,
                        userAgentPackageName: MapService.userAgentPackageName,
                        maxNativeZoom: 19,
                      ),

                      // pin merah lokasi terpilih yang berdenyut pakai _pulseAnimation
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: _selectedLocation.latLng,
                            width: 80,
                            height: 68,
                            alignment: Alignment.topCenter,
                            child: AnimatedBuilder(
                              animation: _pulseAnimation,
                              builder: (context, child) {
                                return Transform.scale(
                                  scale: _pulseAnimation.value,
                                  child: child,
                                );
                              },
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2.5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF1E293B),
                                      borderRadius: BorderRadius.circular(6),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black
                                              .withValues(alpha: 0.2),
                                          blurRadius: 4,
                                        ),
                                      ],
                                    ),
                                    child: const Text(
                                      'Lokasi Kamu',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 8.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const Icon(
                                    Icons.location_on_rounded,
                                    size: 40,
                                    color: Color(0xFFE53935),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),

                  // badge pojok kiri atas: kasih info masuk area gratis ongkir & estimasi waktu sampai
                  Positioned(
                    top: 10,
                    left: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.94),
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.08),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            isFreeOngkir
                                ? Icons.verified_rounded
                                : Icons.local_shipping_outlined,
                            size: 13,
                            color: isFreeOngkir
                                ? AppColors.success
                                : AppColors.primary,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            isFreeOngkir
                                ? 'Area Gratis Ongkir • $eta'
                                : 'Estimasi Pengantaran $eta',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF1E293B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // deretan tombol kontrol peta di kanan atas (expand, ganti tema peta, zoom in, zoom out)
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Column(
                      children: [
                        // toggle gedein / kecilin tinggi kotak peta
                        _buildMapFloatingButton(
                          icon: _isMapExpanded
                              ? Icons.fullscreen_exit_rounded
                              : Icons.fullscreen_rounded,
                          tooltip: _isMapExpanded
                              ? 'Perkecil Peta'
                              : 'Perbesar Peta',
                          onTap: () =>
                              setState(() => _isMapExpanded = !_isMapExpanded),
                        ),
                        const SizedBox(height: 6),
                        // ganti layer ubin peta antara OSM biasa vs OSM warna hangat
                        _buildMapFloatingButton(
                          icon: Icons.layers_outlined,
                          tooltip: 'Ganti Gaya Peta OSM',
                          onTap: () => setState(
                              () => _useWarmOsmLayer = !_useWarmOsmLayer),
                        ),
                        const SizedBox(height: 6),
                        // tombol zoom in (dibatasi maksimal 19 biar tile gak pecah/kosong)
                        _buildMapFloatingButton(
                          icon: Icons.add_rounded,
                          tooltip: 'Perbesar (Zoom In)',
                          onTap: () {
                            final nextZoom =
                                (_currentZoom + 1.0).clamp(12.0, 19.0);
                            setState(() => _currentZoom = nextZoom);
                            _mapController.move(
                                _selectedLocation.latLng, nextZoom);
                          },
                        ),
                        const SizedBox(height: 6),
                        // tombol zoom out (dibatasi minimal 12 biar gak kejauhan keluar Malang)
                        _buildMapFloatingButton(
                          icon: Icons.remove_rounded,
                          tooltip: 'Perkecil (Zoom Out)',
                          onTap: () {
                            final nextZoom =
                                (_currentZoom - 1.0).clamp(12.0, 19.0);
                            setState(() => _currentZoom = nextZoom);
                            _mapController.move(
                                _selectedLocation.latLng, nextZoom);
                          },
                        ),
                      ],
                    ),
                  ),

                  // kredit wajib OpenStreetMap di pojok kiri bawah
                  Positioned(
                    left: 8,
                    bottom: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        '© OpenStreetMap Contributors',
                        style: TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 2. panel bawah peta: nampilin alamat titik pin sekarang + tombol "GPS Saya"
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ikon pin merah, berubah jadi spinner pas lagi reverse geocoding
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEE2E2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: _isReverseGeocoding
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFFE53935),
                              ),
                            )
                          : const Icon(
                              Icons.location_on_rounded,
                              color: Color(0xFFE53935),
                              size: 20,
                            ),
                    ),
                    const SizedBox(width: 10),
                    // teks nama tempat dan alamat lengkap pin yang sedang aktif
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Lokasi Terpilih:',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.textMuted,
                              fontWeight: FontWeight.w600,
                              fontSize: 10.5,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            _selectedLocation.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _selectedLocation.fullAddress,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.textSecondary,
                              fontSize: 11.5,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    // tombol deteksi GPS HP sekarang (di-disable sementara pas lagi nyari sinyal GPS)
                    InkWell(
                      onTap: _isLocatingGps ? null : _detectCurrentLocation,
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFBFDBFE)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // ganti ikon GPS jadi spinner kalau lagi ngambil koordinat
                            if (_isLocatingGps)
                              const SizedBox(
                                width: 13,
                                height: 13,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Color(0xFF005AF5),
                                  ),
                                ),
                              )
                            else
                              const Icon(
                                Icons.my_location_rounded,
                                size: 15,
                                color: Color(0xFF005AF5),
                              ),
                            const SizedBox(width: 5),
                            Text(
                              'GPS Saya',
                              style: AppTextStyles.bodySmall.copyWith(
                                color: const Color(0xFF005AF5),
                                fontWeight: FontWeight.w700,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // helper tombol bulat putih melayang buat kontrol peta (zoom, layer, fullscreen)
  Widget _buildMapFloatingButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.white.withValues(alpha: 0.94),
      shape: const CircleBorder(),
      elevation: 2,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Tooltip(
          message: tooltip,
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(
              icon,
              size: 18,
              color: const Color(0xFF1E293B),
            ),
          ),
        ),
      ),
    );
  }

  // bagian daftar alamat favorit + tombol buat nyimpan titik pin sekarang
  Widget _buildSavedAddressSection() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // judul section + tombol "Simpan Pin Saat Ini" buat buka form bottom sheet
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Alamat Tersimpan',
                style: AppTextStyles.bodyMedium.copyWith(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
              InkWell(
                onTap: _showAddAddressSheet,
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.add_circle_rounded,
                        size: 16,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Simpan Pin Saat Ini',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // kalau belum punya alamat favorit, kasih kotak kosong berisi panduan
          if (_savedAddresses.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.bookmark_border_rounded,
                    color: AppColors.textMuted,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Belum ada alamat favorit tersimpan. Ketuk "Simpan Pin Saat Ini" untuk menyimpan titik peta di atas.',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 11.5,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            // looping semua alamat favorit; border disorot kalau lagi jadi lokasi terpilih
            for (final addr in _savedAddresses)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _selectedLocation.id == addr.id
                        ? AppColors.primary
                        : AppColors.cardBorder,
                    width: _selectedLocation.id == addr.id ? 1.5 : 1,
                  ),
                ),
                // tap kartu langsung pindahin pin & kamera peta ke alamat ini
                child: InkWell(
                  onTap: () => _focusLocationOnMap(addr),
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Icon(
                            Icons.bookmark_rounded,
                            size: 20,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                addr.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.bodyMedium.copyWith(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                addr.fullAddress,
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: AppColors.textSecondary,
                                  fontSize: 11.5,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        // tombol tong sampah buat hapus alamat tersimpan ini
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          tooltip: 'Hapus alamat',
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                            color: AppColors.textMuted,
                          ),
                          onPressed: () => _deleteSavedAddress(addr.id),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
        ],
      ),
    );
  }

  // bagian riwayat lokasi yang pernah dipakai user (kosong kalau akun baru)
  Widget _buildLocationHistorySection() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // header riwayat + tombol "Hapus Semua" kalau ada isinya
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.history_rounded,
                    size: 18,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Riwayat Lokasi',
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.w700,
                      fontSize: 13.5,
                    ),
                  ),
                ],
              ),
              if (_locationHistory.isNotEmpty)
                GestureDetector(
                  onTap: _clearAllHistory,
                  child: Text(
                    'Hapus Semua',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: const Color(0xFFDC2626),
                      fontWeight: FontWeight.w700,
                      fontSize: 11.5,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          // tampilkan empty state kalau data belum selesai diload atau riwayat masih kosong
          if (!_isInitialized || _locationHistory.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 8),
              child: Center(
                child: Column(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: AppColors.secondaryBg,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Icon(
                        Icons.location_history_outlined,
                        size: 24,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Belum ada riwayat lokasi',
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Lokasi sebelumnya yang pernah kamu gunakan akan tersimpan otomatis di sini.',
                      textAlign: TextAlign.center,
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 11.5,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            // daftar riwayat lokasi dipisah garis tipis (scroll-nya ngikut induk)
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _locationHistory.length,
              separatorBuilder: (context, index) =>
                  Divider(height: 16, color: AppColors.cardBorder),
              itemBuilder: (context, index) {
                final item = _locationHistory[index];
                // tandain item kalau namanya cocok sama lokasi yang lagi kepilih
                final isSelected = _selectedLocation.name.toLowerCase() ==
                    item.name.toLowerCase();

                return InkWell(
                  // tap item riwayat buat geser peta ke titik itu
                  onTap: () => _focusLocationOnMap(item),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            Icons.history_rounded,
                            size: 19,
                            color: isSelected
                                ? AppColors.primary
                                : AppColors.textMuted,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.bodyMedium.copyWith(
                                  fontWeight: isSelected
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  fontSize: 13,
                                  color: isSelected
                                      ? AppColors.primary
                                      : AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                item.fullAddress,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: AppColors.textSecondary,
                                  fontSize: 11.5,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        // tombol X kecil buat hapus satu riwayat ini aja
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          tooltip: 'Hapus dari riwayat',
                          icon: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: AppColors.textMuted,
                          ),
                          onPressed: () => _deleteHistoryItem(item.id),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  // bagian hasil pencarian alamat online OSM (muncul otomatis pas user ngetik di search bar)
  Widget _buildSearchResultsSection() {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // header jumlah hasil pencarian yang ketemu
          Row(
            children: [
              const Icon(
                Icons.search_rounded,
                size: 18,
                color: AppColors.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Hasil Pencarian Lokasi (${_onlineSearchResults.length})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // 3 kondisi tampilan: masih loading / gak ketemu / ketemu daftar lokasi
          if (_isSearchingOnline)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppColors.primary,
                ),
              ),
            )
          else if (_onlineSearchResults.isEmpty)
            // kalau pencarian gak nemu hasil, kasih opsi pakai nama ketikan user di koordinat pin saat ini
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Column(
                  children: [
                    Icon(
                      Icons.location_off_outlined,
                      size: 34,
                      color: AppColors.textMuted,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Lokasi "$_searchQuery" tidak ditemukan',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    // tombol fallback: tetap pakai teks pencarian user ditempelin ke titik pin sekarang
                    OutlinedButton.icon(
                      icon: const Icon(
                        Icons.add_location_alt_outlined,
                        size: 16,
                      ),
                      label: Text('Gunakan "$_searchQuery" di Titik Pin Ini'),
                      onPressed: () {
                        final customLoc = DeliveryLocation(
                          id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
                          name: _searchQuery,
                          fullAddress:
                              '$_searchQuery, Kota Malang (${_selectedLocation.latitude.toStringAsFixed(4)}, ${_selectedLocation.longitude.toStringAsFixed(4)})',
                          distance: MapService.formatDistance(
                            _selectedLocation.latLng,
                          ),
                          latitude: _selectedLocation.latitude,
                          longitude: _selectedLocation.longitude,
                        );
                        _confirmAndReturnLocation(customLoc);
                      },
                    ),
                  ],
                ),
              ),
            )
          else
            // daftar hasil pencarian dari OSM, tap salah satu buat fokusin pin di peta
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _onlineSearchResults.length,
              separatorBuilder: (context, index) =>
                  Divider(height: 16, color: AppColors.cardBorder),
              itemBuilder: (context, index) {
                final item = _onlineSearchResults[index];
                final isSelected = _selectedLocation.id == item.id;

                return InkWell(
                  onTap: () => _focusLocationOnMap(item),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(
                            Icons.place_outlined,
                            size: 19,
                            color: isSelected
                                ? AppColors.primary
                                : AppColors.textMuted,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.bodyMedium.copyWith(
                                  fontWeight: isSelected
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  fontSize: 13,
                                  color: isSelected
                                      ? AppColors.primary
                                      : AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                item.fullAddress,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: AppColors.textSecondary,
                                  fontSize: 11.5,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
