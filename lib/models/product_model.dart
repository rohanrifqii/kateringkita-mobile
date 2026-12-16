import '../core/app_currency.dart';

class MenuOptionModel {
  final int id;
  final String name;
  final double extraPrice;

  const MenuOptionModel({
    required this.id,
    required this.name,
    this.extraPrice = 0,
  });

  factory MenuOptionModel.fromJson(Map<String, dynamic> json) {
    return MenuOptionModel(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (json['name'] ?? '').toString().trim(),
      extraPrice: (json['extra_price'] as num?)?.toDouble() ?? 0,
    );
  }

  String get priceLabel =>
      extraPrice > 0 ? '+${AppCurrency.format(extraPrice)}' : 'Gratis';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MenuOptionModel &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name &&
          extraPrice == other.extraPrice;

  @override
  int get hashCode => Object.hash(id, name, extraPrice);
}

class ProductModel {
  final String id;
  final String name;
  final double price;
  final double rating;
  final int reviewCount;
  final String image;
  final List<String> gallery;
  final String? badgeText;
  final String badgeType; // 'quota', 'available'
  final String vendor;
  final String description;
  final List<String> options;
  final List<MenuOptionModel> menuOptions;
  final bool isLiked;
  final String category; // 'danusan', 'manis', 'katering', 'snack'
  final String categorySlug;
  final String categoryName;
  final int? backendMenuId;
  final int? merchantId;
  final String? merchantSlug;
  final bool isMerchantOpen;
  final int? availableQuota;
  final String? unitLabel;

  const ProductModel({
    required this.id,
    required this.name,
    required this.price,
    required this.rating,
    required this.reviewCount,
    required this.image,
    this.gallery = const [],
    this.badgeText,
    this.badgeType = 'available',
    required this.vendor,
    required this.description,
    this.options = const [],
    this.menuOptions = const [],
    this.isLiked = false,
    this.category = 'danusan',
    this.categorySlug = '',
    this.categoryName = '',
    this.backendMenuId,
    this.merchantId,
    this.merchantSlug,
    this.isMerchantOpen = true,
    this.availableQuota,
    this.unitLabel,
  });

  /// Nilai placeholder kosong sebelum argumen/data server selesai dimuat (bukan produk dummy).
  static const ProductModel empty = ProductModel(
    id: '',
    name: '',
    price: 0,
    rating: 0,
    reviewCount: 0,
    image: '',
    vendor: '',
    description: '',
  );

  /// Pemetaan gambar aset ketika baris menu di MySQL belum memiliki `image_url`.
  static String defaultAssetForName(String name, String categorySlug) {
    final lower = name.toLowerCase();
    if (lower.contains('lumpia')) return 'assets/images/lumpia_diego.png';
    if (lower.contains('martabak')) return 'assets/images/martabak.png';
    if (lower.contains('donat')) return 'assets/images/donat_surgawi.png';
    if (lower.contains('risol')) return 'assets/images/risoles.png';
    if (lower.contains('nasi') ||
        lower.contains('ayam') ||
        lower.contains('bento')) {
      return 'assets/images/nasi_kuning.png';
    }
    if (categorySlug == 'martabak') return 'assets/images/martabak.png';
    if (categorySlug == 'snack') return 'assets/images/risoles.png';
    if (categorySlug == 'danusan') return 'assets/images/lumpia_diego.png';
    return 'assets/images/nasi_kuning.png';
  }

  /// Konversi respons JSON `/api/v1/menus` (atau `/api/v1/menus/:id`) menjadi [ProductModel].
  factory ProductModel.fromBackendJson(Map<String, dynamic> json) {
    final menuId = (json['id'] as num?)?.toInt() ?? 0;
    final name = (json['name'] ?? 'Menu Katering').toString();
    final price = (json['price'] as num?)?.toDouble() ?? 0;
    final available = (json['available'] as num?)?.toInt() ?? 0;
    final badge = (json['badge'] ?? 'available').toString();
    final unitLabel = (json['unit_label'] ?? 'porsi').toString();
    final ratingAvg = (json['rating_avg'] as num?)?.toDouble() ?? 0.0;
    final ratingCount = (json['rating_count'] as num?)?.toInt() ?? 0;

    final catMap = json['category'] is Map<String, dynamic>
        ? json['category'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final catSlug =
        (catMap['slug'] ?? 'danusan').toString().trim().toLowerCase();
    final catName = (catMap['name'] ?? '').toString().trim();

    final merMap = json['merchant'] is Map<String, dynamic>
        ? json['merchant'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final merId = (merMap['id'] as num?)?.toInt();
    final merSlug = merMap['slug']?.toString();
    final merName = (merMap['business_name'] ?? 'Mitra KateringKita').toString();

    final rawImage = json['image_url']?.toString().trim();
    final image = (rawImage != null && rawImage.isNotEmpty)
        ? rawImage
        : defaultAssetForName(name, catSlug);

    final parsedGallery = <String>[];
    final rawGallery = json['gallery'];
    if (rawGallery is List) {
      for (final g in rawGallery) {
        final s = g?.toString().trim();
        if (s != null && s.isNotEmpty) parsedGallery.add(s);
      }
    }

    String mappedCategory = 'danusan';
    if (catSlug == 'martabak') {
      mappedCategory = 'manis';
    } else if (catSlug == 'nasi-box' ||
        catSlug == 'ayam' ||
        catSlug == 'paket-acara') {
      mappedCategory = 'katering';
    } else if (catSlug == 'snack') {
      mappedCategory = 'snack';
    }

    String badgeText;
    String badgeType;
    if (badge == 'sold_out' || available <= 0) {
      badgeText = 'Habis';
      badgeType = 'quota';
    } else if (badge == 'low_stock' || available <= 10) {
      badgeText = '🔥 Sisa $available Porsi';
      badgeType = 'quota';
    } else if (badge == 'preorder') {
      badgeText = 'Pre-Order';
      badgeType = 'available';
    } else {
      badgeText = 'Tersedia ($available)';
      badgeType = 'available';
    }

    final rawOptions = json['options'];
    final parsedOptions = <String>[];
    final parsedMenuOptions = <MenuOptionModel>[];
    if (rawOptions is List) {
      for (final o in rawOptions) {
        if (o is Map && o['name'] != null) {
          final opt = MenuOptionModel.fromJson(Map<String, dynamic>.from(o));
          if (opt.name.isNotEmpty) {
            parsedMenuOptions.add(opt);
            parsedOptions.add(opt.name);
          }
        } else if (o is String && o.trim().isNotEmpty) {
          parsedOptions.add(o.trim());
        }
      }
    }

    return ProductModel(
      id: 'menu-$menuId',
      name: name,
      price: price,
      rating: ratingAvg > 0 ? ratingAvg : 0.0,
      reviewCount: ratingCount,
      image: image,
      gallery: parsedGallery,
      badgeText: badgeText,
      badgeType: badgeType,
      vendor: merName,
      description: (json['description']?.toString().trim().isNotEmpty == true)
          ? json['description'].toString().trim()
          : '$name dari $merName ($unitLabel).',
      options: parsedOptions,
      menuOptions: parsedMenuOptions,
      isLiked: json['is_favorite'] == true,
      category: mappedCategory,
      categorySlug: catSlug,
      categoryName: catName,
      backendMenuId: menuId,
      merchantId: merId,
      merchantSlug: merSlug,
      isMerchantOpen: merMap['is_open'] != false,
      availableQuota: available,
      unitLabel: unitLabel,
    );
  }

  ProductModel copyWith({
    String? id,
    String? name,
    double? price,
    double? rating,
    int? reviewCount,
    String? image,
    List<String>? gallery,
    String? badgeText,
    String? badgeType,
    String? vendor,
    String? description,
    List<String>? options,
    List<MenuOptionModel>? menuOptions,
    bool? isLiked,
    String? category,
    String? categorySlug,
    String? categoryName,
    int? backendMenuId,
    int? merchantId,
    String? merchantSlug,
    bool? isMerchantOpen,
    int? availableQuota,
    String? unitLabel,
  }) {
    return ProductModel(
      id: id ?? this.id,
      name: name ?? this.name,
      price: price ?? this.price,
      rating: rating ?? this.rating,
      reviewCount: reviewCount ?? this.reviewCount,
      image: image ?? this.image,
      gallery: gallery ?? this.gallery,
      badgeText: badgeText ?? this.badgeText,
      badgeType: badgeType ?? this.badgeType,
      vendor: vendor ?? this.vendor,
      description: description ?? this.description,
      options: options ?? this.options,
      menuOptions: menuOptions ?? this.menuOptions,
      isLiked: isLiked ?? this.isLiked,
      category: category ?? this.category,
      categorySlug: categorySlug ?? this.categorySlug,
      categoryName: categoryName ?? this.categoryName,
      backendMenuId: backendMenuId ?? this.backendMenuId,
      merchantId: merchantId ?? this.merchantId,
      merchantSlug: merchantSlug ?? this.merchantSlug,
      isMerchantOpen: isMerchantOpen ?? this.isMerchantOpen,
      availableQuota: availableQuota ?? this.availableQuota,
      unitLabel: unitLabel ?? this.unitLabel,
    );
  }
}
