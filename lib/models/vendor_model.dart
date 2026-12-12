import 'dart:math';

import '../core/app_currency.dart';
import 'product_model.dart';

class VendorPromo {
  final String id;
  final int? voucherId;
  final String title;
  final String subtitle;
  final String? description;
  final String code;
  final String type; // 'percent', 'fixed', 'free_service_fee'
  final int value;
  final int? maxDiscount;
  final int minSubtotal;
  final String slot; // 'toko', 'platform'
  final bool isFreeShipping;
  final bool claimed;
  final bool soldOut;
  final bool usable;
  final String? reason;
  final int? merchantId;
  final String? merchantName;

  const VendorPromo({
    required this.id,
    this.voucherId,
    required this.title,
    required this.subtitle,
    this.description,
    required this.code,
    this.type = 'fixed',
    this.value = 0,
    this.maxDiscount,
    this.minSubtotal = 0,
    this.slot = 'toko',
    this.isFreeShipping = false,
    this.claimed = false,
    this.soldOut = false,
    this.usable = true,
    this.reason,
    this.merchantId,
    this.merchantName,
  });

  factory VendorPromo.fromBackendJson(Map<String, dynamic> json) {
    final voucherId = (json['id'] as num?)?.toInt();
    final code = (json['code'] ?? 'PROMO').toString().trim();
    final rawDesc = json['description']?.toString().trim();
    final description =
        (rawDesc != null && rawDesc.isNotEmpty) ? rawDesc : null;
    final type = (json['type'] ?? 'fixed').toString().trim().toLowerCase();
    final value = (json['value'] as num?)?.toInt() ?? 0;
    final maxDiscount = (json['max_discount'] as num?)?.toInt();
    final minSubtotal = (json['min_subtotal'] as num?)?.toInt() ?? 0;
    final slot = (json['slot'] ?? 'toko').toString().trim().toLowerCase();
    final merchantMap = json['merchant'] is Map<String, dynamic>
        ? json['merchant'] as Map<String, dynamic>
        : null;
    final merchantId = (merchantMap?['id'] as num?)?.toInt() ??
        (json['merchant_id'] as num?)?.toInt();
    final merchantName = merchantMap?['business_name']?.toString();

    final promo = VendorPromo(
      id: voucherId != null ? 'v-$voucherId' : 'v-$code',
      voucherId: voucherId,
      title: code,
      subtitle: description ?? '',
      description: description,
      code: code,
      type: type,
      value: value,
      maxDiscount: maxDiscount,
      minSubtotal: minSubtotal,
      slot: slot == 'platform' ? 'platform' : 'toko',
      isFreeShipping: type == 'free_service_fee',
      claimed: json['claimed'] == true,
      soldOut: json['sold_out'] == true,
      usable: json['usable'] != false,
      reason: json['reason']?.toString(),
      merchantId: merchantId,
      merchantName: merchantName,
    );

    return VendorPromo(
      id: promo.id,
      voucherId: promo.voucherId,
      title: promo.title,
      subtitle: promo.displaySubtitle,
      description: promo.description,
      code: promo.code,
      type: promo.type,
      value: promo.value,
      maxDiscount: promo.maxDiscount,
      minSubtotal: promo.minSubtotal,
      slot: promo.slot,
      isFreeShipping: promo.isFreeShipping,
      claimed: promo.claimed,
      soldOut: promo.soldOut,
      usable: promo.usable,
      reason: promo.reason,
      merchantId: promo.merchantId,
      merchantName: promo.merchantName,
    );
  }

  /// Ringkasan keuntungan voucher (persen + maks potongan, nominal, atau gratis biaya layanan).
  String get benefitLabel {
    if (type == 'percent') {
      final cap = maxDiscount != null && maxDiscount! > 0
          ? ' (maks. ${AppCurrency.format(maxDiscount!)})'
          : '';
      return 'Diskon $value%$cap';
    }
    if (type == 'free_service_fee' || isFreeShipping) {
      return 'Gratis Biaya Layanan';
    }
    if (value > 0) {
      return 'Potongan ${AppCurrency.format(value)}';
    }
    return description ?? 'Voucher Promo';
  }

  /// Syarat minimal belanja yang mudah dibaca user.
  String get conditionLabel {
    if (minSubtotal > 0) {
      return 'Min. belanja ${AppCurrency.format(minSubtotal)}';
    }
    return 'Tanpa min. belanja';
  }

  /// Deskripsi gabungan yang informatif (dipakai saat `description` di DB null).
  String get displaySubtitle {
    final parts = <String>[benefitLabel, conditionLabel];
    if (description != null &&
        description!.isNotEmpty &&
        description!.toLowerCase() != benefitLabel.toLowerCase()) {
      parts.add(description!);
    }
    return parts.join(' • ');
  }

  /// Hitung estimasi potongan sesuai logika `order-cart.service.ts` di backend.
  double estimateDiscount(double subtotal, double serviceFee) {
    if (subtotal <= 0) return 0;
    if (minSubtotal > 0 && subtotal < minSubtotal) return 0;
    if (type == 'percent') {
      final raw = (subtotal * value / 100).floorToDouble();
      if (maxDiscount != null && maxDiscount! > 0) {
        return min(raw, maxDiscount!.toDouble());
      }
      return raw;
    }
    if (type == 'free_service_fee' || isFreeShipping) {
      return max(0, serviceFee);
    }
    return min(value.toDouble(), subtotal);
  }
}

class FavoriteMerchantDto {
  final int id;
  final String slug;
  final String businessName;
  final String description;
  final String logoUrl;
  final String coverUrl;
  final String merchantTypeName;
  final bool isOpen;
  final String openHours;
  final double ratingAvg;
  final int ratingCount;
  final String area;

  const FavoriteMerchantDto({
    required this.id,
    required this.slug,
    required this.businessName,
    this.description = '',
    this.logoUrl = '',
    this.coverUrl = '',
    this.merchantTypeName = 'Katering Kampus',
    this.isOpen = true,
    this.openHours = '-',
    this.ratingAvg = 0,
    this.ratingCount = 0,
    this.area = 'Area Kampus UB',
  });

  factory FavoriteMerchantDto.fromBackendJson(Map<String, dynamic> json) {
    final mType = json['merchant_type'] is Map<String, dynamic>
        ? (json['merchant_type']['name'] ?? 'Katering Kampus').toString()
        : 'Katering Kampus';
    final openTime = (json['open_time'] ?? '07:00').toString();
    final closeTime = (json['close_time'] ?? '17:00').toString();
    String area = 'Area Kampus UB';
    final pickups = json['pickup_points'];
    if (pickups is List && pickups.isNotEmpty && pickups.first is Map) {
      final firstName = (pickups.first as Map)['name']?.toString().trim();
      if (firstName != null && firstName.isNotEmpty) {
        area = firstName;
      }
    }
    return FavoriteMerchantDto(
      id: (json['id'] as num?)?.toInt() ?? 0,
      slug: (json['slug'] ?? '').toString(),
      businessName: (json['business_name'] ?? 'Mitra KateringKita').toString(),
      description: (json['description'] ?? '').toString(),
      logoUrl: (json['logo_url'] ?? '').toString().trim(),
      coverUrl: (json['cover_url'] ?? '').toString().trim(),
      merchantTypeName: mType,
      isOpen: json['is_open'] != false,
      openHours: '$openTime - $closeTime WIB',
      ratingAvg: (json['rating_avg'] as num?)?.toDouble() ?? 0,
      ratingCount: (json['rating_count'] as num?)?.toInt() ?? 0,
      area: area,
    );
  }

  factory FavoriteMerchantDto.fromVendorProfile(VendorProfile vendor) {
    return FavoriteMerchantDto(
      id: vendor.merchantId ?? 0,
      slug: vendor.slug,
      businessName: vendor.name,
      description: vendor.serviceModeDesc,
      logoUrl: vendor.logoImage,
      coverUrl: vendor.bannerImage,
      merchantTypeName: vendor.serviceMode,
      isOpen: true,
      openHours: vendor.openHours,
      ratingAvg: vendor.rating,
      ratingCount: vendor.totalReviews,
      area: vendor.area,
    );
  }
}

class VendorReview {
  final String userName;
  final String userRole;
  final double rating;
  final String date;
  final String comment;
  final String orderedMenu;
  final List<String> tags;

  const VendorReview({
    required this.userName,
    required this.userRole,
    required this.rating,
    required this.date,
    required this.comment,
    required this.orderedMenu,
    this.tags = const [],
  });
}

class VendorProfile {
  final String id;
  final int? merchantId;
  final String slug;
  final String name;
  final String area;
  final String fullAddress;
  final String whatsapp;
  final String openHours;
  final String serviceMode;
  final String serviceModeDesc;
  final double rating;
  final String reviewCountLabel;
  final int totalReviews;
  final String distanceKm;
  final String etaMinutes;
  final String bannerImage;
  final String logoImage;
  final bool isHalal;
  final bool isPrimePartner;
  final bool isFavorite;
  final List<VendorPromo> promos;
  final List<VendorReview> reviews;
  final List<ProductModel> menus;

  const VendorProfile({
    required this.id,
    this.merchantId,
    this.slug = '',
    required this.name,
    required this.area,
    required this.fullAddress,
    required this.whatsapp,
    required this.openHours,
    required this.serviceMode,
    required this.serviceModeDesc,
    required this.rating,
    required this.reviewCountLabel,
    required this.totalReviews,
    required this.distanceKm,
    required this.etaMinutes,
    required this.bannerImage,
    required this.logoImage,
    this.isHalal = true,
    this.isPrimePartner = true,
    this.isFavorite = false,
    required this.promos,
    required this.reviews,
    required this.menus,
  });

  VendorProfile copyWith({
    String? whatsapp,
    bool? isFavorite,
    List<VendorPromo>? promos,
  }) {
    return VendorProfile(
      id: id,
      merchantId: merchantId,
      slug: slug,
      name: name,
      area: area,
      fullAddress: fullAddress,
      whatsapp: whatsapp ?? this.whatsapp,
      openHours: openHours,
      serviceMode: serviceMode,
      serviceModeDesc: serviceModeDesc,
      rating: rating,
      reviewCountLabel: reviewCountLabel,
      totalReviews: totalReviews,
      distanceKm: distanceKm,
      etaMinutes: etaMinutes,
      bannerImage: bannerImage,
      logoImage: logoImage,
      isHalal: isHalal,
      isPrimePartner: isPrimePartner,
      isFavorite: isFavorite ?? this.isFavorite,
      promos: promos ?? this.promos,
      reviews: reviews,
      menus: menus,
    );
  }

  /// Placeholder kosong sebelum data toko dari backend MySQL selesai dimuat.
  factory VendorProfile.empty({String name = ''}) => VendorProfile(
        id: '',
        merchantId: null,
        slug: '',
        name: name.isNotEmpty ? name : 'Memuat Dapur...',
        area: 'Area Kampus UB',
        fullAddress: 'Memuat titik temu dari server...',
        whatsapp: '',
        openHours: '-',
        serviceMode: 'Katering Kampus',
        serviceModeDesc: '',
        rating: 0,
        reviewCountLabel: '0',
        totalReviews: 0,
        distanceKm: '-',
        etaMinutes: '-',
        bannerImage: '',
        logoImage: '',
        isHalal: true,
        isPrimePartner: false,
        isFavorite: false,
        promos: const [],
        reviews: const [],
        menus: const [],
      );
}
