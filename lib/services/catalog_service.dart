// service buat narik data katalog (menu, detail menu, profil dapur, banner, titik temu) 100% dari backend MySQL
// tidak memakai fallback data mock lokal; jika server/MySQL mati, exception diteruskan ke UI/ApiClient
import '../data/liked_store.dart';
import '../models/product_model.dart';
import '../models/vendor_model.dart';
import 'api_client.dart';

// model kategori menu resmi dari GET /api/v1/meta/categories (sama persis dengan web)
class CategoryDto {
  final int id;
  final String name;
  final String slug;
  final String icon;

  const CategoryDto({
    required this.id,
    required this.name,
    required this.slug,
    required this.icon,
  });

  factory CategoryDto.fromJson(Map<String, dynamic> json) => CategoryDto(
        id: (json['id'] as num?)?.toInt() ?? 0,
        name: (json['name'] ?? '').toString().trim(),
        slug: (json['slug'] ?? '').toString().trim().toLowerCase(),
        icon: (json['icon'] ?? '').toString().trim().toLowerCase(),
      );
}

// model pengaturan umum aplikasi dari GET /api/v1/meta/settings
class AppSettingsDto {
  final double serviceFee;
  final String csWhatsapp;
  final bool maintenanceActive;
  final String? maintenanceMessage;

  const AppSettingsDto({
    required this.serviceFee,
    required this.csWhatsapp,
    this.maintenanceActive = false,
    this.maintenanceMessage,
  });

  factory AppSettingsDto.fromJson(Map<String, dynamic> json) {
    final maint = json['maintenance'] is Map<String, dynamic>
        ? json['maintenance'] as Map<String, dynamic>
        : const <String, dynamic>{};
    return AppSettingsDto(
      serviceFee: (json['service_fee'] as num?)?.toDouble() ?? 0,
      csWhatsapp: (json['cs_whatsapp'] ?? '').toString(),
      maintenanceActive: maint['aktif'] == true,
      maintenanceMessage: maint['pesan']?.toString(),
    );
  }
}

// model ringan buat nyimpen data titik temu (drop point) yang ditarik dari backend
class PickupPointDto {
  final int id;
  final String name;
  final String? description;

  const PickupPointDto({
    required this.id,
    required this.name,
    this.description,
  });

  factory PickupPointDto.fromJson(Map<String, dynamic> json) => PickupPointDto(
        id: (json['id'] as num?)?.toInt() ?? 0,
        name: (json['name'] ?? '').toString(),
        description: json['description']?.toString(),
      );
}

// model banner beranda yang ditarik dari GET /api/v1/banners (MySQL)
class BannerDto {
  final int id;
  final String title;
  final String imageUrl;
  final String target;
  final String? merchantName;
  final String? merchantSlug;
  final String? promoCode;
  final VendorPromo? promo;

  const BannerDto({
    required this.id,
    required this.title,
    required this.imageUrl,
    required this.target,
    this.merchantName,
    this.merchantSlug,
    this.promoCode,
    this.promo,
  });

  BannerDto copyWith({VendorPromo? promo}) {
    final nextPromo = promo ?? this.promo;
    return BannerDto(
      id: id,
      title: title,
      imageUrl: imageUrl,
      target: target,
      merchantName: merchantName,
      merchantSlug: merchantSlug,
      promoCode: nextPromo?.code ?? promoCode,
      promo: nextPromo,
    );
  }

  factory BannerDto.fromJson(Map<String, dynamic> json) {
    final merchantMap = json['merchant'] is Map<String, dynamic>
        ? json['merchant'] as Map<String, dynamic>
        : null;
    final promoMap = json['promo'] is Map<String, dynamic>
        ? json['promo'] as Map<String, dynamic>
        : null;
    final parsedPromo =
        promoMap != null ? VendorPromo.fromBackendJson(promoMap) : null;
    return BannerDto(
      id: (json['id'] as num?)?.toInt() ?? 0,
      title: (json['title'] ?? '').toString(),
      imageUrl: (json['image_url'] ?? '').toString(),
      target: (json['target'] ?? 'none').toString(),
      merchantName: merchantMap?['business_name']?.toString(),
      merchantSlug: merchantMap?['slug']?.toString(),
      promoCode: parsedPromo?.code ?? promoMap?['code']?.toString(),
      promo: parsedPromo,
    );
  }
}

// model pop-up promo harian yang ditarik dari GET /api/v1/popup (MySQL)
class PopupDto {
  final int id;
  final String title;
  final String imageUrl;
  final VendorPromo? promo;

  const PopupDto({
    required this.id,
    required this.title,
    required this.imageUrl,
    this.promo,
  });

  factory PopupDto.fromJson(Map<String, dynamic> json) {
    final promoMap = json['promo'] is Map<String, dynamic>
        ? json['promo'] as Map<String, dynamic>
        : null;
    return PopupDto(
      id: (json['id'] as num?)?.toInt() ?? 0,
      title: (json['title'] ?? '').toString().trim(),
      imageUrl: (json['image_url'] ?? '').toString().trim(),
      promo: promoMap != null ? VendorPromo.fromBackendJson(promoMap) : null,
    );
  }
}

// layanan katalog publik yang nyambungin app mobile ke endpoint /menus, /merchants, /banners, dan /meta/pickup-points
class CatalogService {
  CatalogService._();

  static List<ProductModel>? _cachedMenus;
  static List<PickupPointDto>? _cachedPickupPoints;
  static List<CategoryDto>? _cachedCategories;
  static AppSettingsDto? _cachedSettings;

  static String normalizeWaNumber(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return '';
    String wa = digits;
    if (wa.startsWith('0')) {
      wa = '62${wa.substring(1)}';
    } else if (wa.startsWith('8')) {
      wa = '62$wa';
    }
    return wa.length >= 10 ? wa : '';
  }

  static List<ProductModel> get cachedMenus => _cachedMenus ?? const [];

  static void clearCache() {
    _cachedMenus = null;
    _cachedPickupPoints = null;
    _cachedCategories = null;
    _cachedSettings = null;
  }

  // ambil daftar kategori resmi dari GET /meta/categories (sinkron dengan web)
  static Future<List<CategoryDto>> fetchCategories({
    bool forceRefresh = false,
  }) async {
    if (!forceRefresh &&
        _cachedCategories != null &&
        _cachedCategories!.isNotEmpty) {
      return _cachedCategories!;
    }
    final res = await ApiClient.get('/meta/categories', auth: false);
    final list = res['data'];
    if (list is List) {
      _cachedCategories = list
          .whereType<Map<String, dynamic>>()
          .map(CategoryDto.fromJson)
          .where((c) => c.slug.isNotEmpty && c.name.isNotEmpty)
          .toList();
      return _cachedCategories!;
    }
    return const [];
  }

  // ambil pengaturan biaya layanan & CS dari GET /meta/settings
  static Future<AppSettingsDto> fetchSettings({bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedSettings != null) {
      return _cachedSettings!;
    }
    final res = await ApiClient.get('/meta/settings', auth: false);
    final data = res['data'];
    if (data is Map<String, dynamic>) {
      _cachedSettings = AppSettingsDto.fromJson(data);
      return _cachedSettings!;
    }
    return const AppSettingsDto(serviceFee: 0, csWhatsapp: '');
  }

  static ProductModel? findCachedByMenuId(int? menuId) {
    if (menuId == null || _cachedMenus == null) return null;
    for (final p in _cachedMenus!) {
      if (p.backendMenuId == menuId) return p;
    }
    return null;
  }

  static ProductModel? findCachedByName(String name) {
    final target = name.split(' + ').first.trim().toLowerCase();
    final list = _cachedMenus;
    if (list != null) {
      for (final p in list) {
        if (p.name.trim().toLowerCase() == target) return p;
      }
      for (final p in list) {
        if (target.contains(p.name.trim().toLowerCase()) ||
            p.name.trim().toLowerCase().contains(target)) {
          return p;
        }
      }
    }
    return null;
  }

  static String? slugForVendorName(String vendorName) {
    final clean = vendorName.trim().toLowerCase();
    if (clean.isEmpty || _cachedMenus == null) return null;
    for (final m in _cachedMenus!) {
      if (m.vendor.trim().toLowerCase() == clean &&
          m.merchantSlug != null &&
          m.merchantSlug!.isNotEmpty) {
        return m.merchantSlug;
      }
    }
    return null;
  }

  // cari slug merchant langsung dari cache atau endpoint publik GET /merchants
  static Future<String?> resolveSlugForVendorName(String vendorName) async {
    final cached = slugForVendorName(vendorName);
    if (cached != null && cached.isNotEmpty) return cached;

    final clean = vendorName.trim().toLowerCase();
    if (clean.isEmpty) return null;

    final res = await ApiClient.get('/merchants', auth: false);
    final rawList = res['data'];
    if (rawList is List) {
      for (final row in rawList.whereType<Map<String, dynamic>>()) {
        final name = (row['business_name'] ?? '').toString().trim().toLowerCase();
        final slug = row['slug']?.toString().trim();
        if (slug != null &&
            slug.isNotEmpty &&
            (name == clean || name.contains(clean) || clean.contains(name))) {
          return slug;
        }
      }
    }
    return null;
  }

  // nembak API backend /menus buat narik daftar menu dari MySQL
  static Future<List<ProductModel>> fetchMenus({
    String? query,
    String? categorySlug,
    String? merchantSlug,
  }) async {
    final params = <String, String>{'limit': '50'};
    if (query != null && query.trim().isNotEmpty) {
      params['q'] = query.trim();
    }
    if (categorySlug != null && categorySlug.trim().isNotEmpty) {
      params['category'] = categorySlug.trim();
    }
    if (merchantSlug != null && merchantSlug.trim().isNotEmpty) {
      params['merchant'] = merchantSlug.trim();
    }

    final res = await ApiClient.get('/menus', query: params);
    final rawList = res['data'];
    if (rawList is List) {
      final parsed = rawList
          .whereType<Map<String, dynamic>>()
          .map(ProductModel.fromBackendJson)
          .toList();
      if (query == null && categorySlug == null && merchantSlug == null) {
        _cachedMenus = parsed;
        LikedStore.syncFromCatalogMenus(parsed);
      }
      return parsed;
    }
    return const [];
  }

  // ambil banner tayang resmi dari /banners (opsional auth agar promo.claimed ikut terbaca)
  static Future<List<BannerDto>> fetchBanners() async {
    final res = await ApiClient.get('/banners', redirectOnError: false);
    final rawList = res['data'];
    if (rawList is List) {
      return rawList
          .whereType<Map<String, dynamic>>()
          .map(BannerDto.fromJson)
          .toList();
    }
    return const [];
  }

  // ambil pop-up promo aktif dari /popup (mengembalikan null bila tidak ada atau gagal)
  static Future<PopupDto?> fetchPopup() async {
    try {
      final res = await ApiClient.get('/popup', redirectOnError: false);
      final data = res['data'];
      if (data is Map<String, dynamic>) {
        final popup = PopupDto.fromJson(data);
        if (popup.id > 0 && popup.imageUrl.isNotEmpty) {
          return popup;
        }
      }
    } catch (_) {}
    return null;
  }

  // ambil detail lengkap 1 menu langsung dari MySQL
  static Future<ProductModel?> fetchMenuDetail(int backendMenuId) async {
    final res = await ApiClient.get('/menus/$backendMenuId');
    final data = res['data'];
    if (data is Map<String, dynamic>) {
      return ProductModel.fromBackendJson(data);
    }
    return null;
  }

  // narik profil lengkap toko/dapur, menu, promo, dan ulasan nyata dari backend MySQL (/merchants/:slug)
  static Future<VendorProfile?> fetchStoreProfileBySlug(String slug) async {
    final results = await Future.wait([
      ApiClient.get('/merchants/$slug'),
      ApiClient.get('/menus', query: {'merchant': slug, 'limit': '50'}),
    ]);

    final storeData = results[0]['data'];
    final menusData = results[1]['data'];
    if (storeData is! Map<String, dynamic>) return null;

    final menus = (menusData is List)
        ? menusData
            .whereType<Map<String, dynamic>>()
            .map(ProductModel.fromBackendJson)
            .toList()
        : <ProductModel>[];

    final businessName =
        (storeData['business_name'] ?? 'Mitra KateringKita').toString();
    final openTime = (storeData['open_time'] ?? '07:00').toString();
    final closeTime = (storeData['close_time'] ?? '16:00').toString();
    final ratingAvg = (storeData['rating_avg'] as num?)?.toDouble() ?? 0.0;
    final ratingCount = (storeData['rating_count'] as num?)?.toInt() ?? 0;

    final merchantType = storeData['merchant_type'] is Map<String, dynamic>
        ? (storeData['merchant_type']['name'] ?? 'Katering Kampus').toString()
        : 'Katering Kampus';

    final pickupNames = <String>[];
    if (storeData['pickup_points'] is List) {
      for (final p in storeData['pickup_points'] as List) {
        if (p is Map && p['name'] != null) {
          pickupNames.add(p['name'].toString());
        }
      }
    }

    final promos = <VendorPromo>[];
    if (storeData['vouchers'] is List) {
      for (final v in storeData['vouchers'] as List) {
        if (v is Map<String, dynamic>) {
          promos.add(VendorPromo.fromBackendJson(v));
        }
      }
    }

    // tarik semua ulasan nyata dari tabel reviews MySQL untuk seluruh menu milik toko ini
    final collectedReviews = <({String createdAt, VendorReview review})>[];
    final reviewFutures = menus
        .where((m) => m.backendMenuId != null)
        .map((m) async {
          try {
            final revRes = await ApiClient.get(
              '/menus/${m.backendMenuId}/reviews',
              query: const {'limit': '50'},
              auth: false,
            );
            final revList = revRes['data'];
            if (revList is! List) {
              return const <({String createdAt, VendorReview review})>[];
            }
            return revList.whereType<Map<String, dynamic>>().map((r) {
              final createdRaw = (r['created_at'] ?? '').toString();
              final dateLabel = createdRaw.length >= 10
                  ? createdRaw.substring(0, 10)
                  : createdRaw;
              return (
                createdAt: createdRaw,
                review: VendorReview(
                  userName: (r['customer_name'] ?? 'Pembeli').toString(),
                  userRole: 'Pembeli Terverifikasi',
                  rating: (r['rating'] as num?)?.toDouble() ?? 5.0,
                  date: dateLabel,
                  comment: (r['comment'] ?? '').toString(),
                  orderedMenu: m.name,
                ),
              );
            }).toList();
          } catch (_) {
            return const <({String createdAt, VendorReview review})>[];
          }
        })
        .toList();

    final perMenuReviews = await Future.wait(reviewFutures);
    for (final list in perMenuReviews) {
      collectedReviews.addAll(list);
    }
    collectedReviews.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final reviews = collectedReviews.map((e) => e.review).toList();

    final totalReviews = ratingCount > 0 ? ratingCount : reviews.length;
    final coverUrl = storeData['cover_url']?.toString().trim() ?? '';
    final logoUrl = storeData['logo_url']?.toString().trim() ?? '';
    final fallbackImg = menus.isNotEmpty ? menus.first.image : '';
    final merchantId = (storeData['id'] as num?)?.toInt();
    final storeSlug = (storeData['slug'] ?? slug).toString().trim();
    final isFavorite = storeData['is_favorite'] == true;
    final rawWa =
        (storeData['wa_number'] ?? storeData['whatsapp'] ?? '').toString();
    LikedStore.syncMerchantFavorite(merchantId, isFavorite);

    return VendorProfile(
      id: 'merchant-${merchantId ?? slug}',
      merchantId: merchantId,
      slug: storeSlug,
      name: businessName,
      area: pickupNames.isNotEmpty ? pickupNames.first : 'Area Kampus UB',
      fullAddress: pickupNames.isNotEmpty
          ? 'Titik temu: ${pickupNames.join(', ')}'
          : 'Area Universitas Brawijaya',
      whatsapp: normalizeWaNumber(rawWa),
      openHours: '$openTime - $closeTime WIB',
      serviceMode: merchantType,
      serviceModeDesc: (storeData['description']?.toString().trim().isNotEmpty == true)
          ? storeData['description'].toString().trim()
          : 'Dapur terverifikasi di platform KateringKita.',
      rating: ratingAvg,
      reviewCountLabel: '$totalReviews',
      totalReviews: totalReviews,
      distanceKm: '-',
      etaMinutes: '-',
      bannerImage: coverUrl.isNotEmpty ? coverUrl : fallbackImg,
      logoImage: logoUrl.isNotEmpty ? logoUrl : fallbackImg,
      isHalal: true,
      isPrimePartner: true,
      isFavorite: isFavorite,
      promos: promos,
      reviews: reviews,
      menus: menus,
    );
  }

  // ambil daftar titik temu kampus aktif dari /meta/pickup-points di MySQL
  static Future<List<PickupPointDto>> fetchPickupPoints() async {
    if (_cachedPickupPoints != null && _cachedPickupPoints!.isNotEmpty) {
      return _cachedPickupPoints!;
    }
    final res = await ApiClient.get('/meta/pickup-points', auth: false);
    final list = res['data'];
    if (list is List) {
      _cachedPickupPoints = list
          .whereType<Map<String, dynamic>>()
          .map(PickupPointDto.fromJson)
          .toList();
      return _cachedPickupPoints!;
    }
    return const [];
  }
}
