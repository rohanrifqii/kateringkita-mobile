// service untuk kirim pesanan checkout & ambil/ubah/bayar pesanan 100% langsung ke backend MySQL
// tidak memakai SQLite lokal atau fallback pesanan offline
import 'package:flutter/foundation.dart';

import '../models/cart_item.dart';
import '../models/order_model.dart';
import '../models/product_model.dart';
import '../widgets/payment_method_tile.dart';
import 'api_client.dart';
import 'catalog_service.dart';

class OrderQuoteResult {
  final double subtotal;
  final double discount;
  final double merchantDiscount;
  final double platformDiscount;
  final double serviceFee;
  final double total;
  final List<({String code, String slot, double amount})> vouchersApplied;

  const OrderQuoteResult({
    required this.subtotal,
    required this.discount,
    this.merchantDiscount = 0,
    this.platformDiscount = 0,
    required this.serviceFee,
    required this.total,
    this.vouchersApplied = const [],
  });
}

class OrderService {
  OrderService._();

  /// Notifier global untuk memberitahu OrdersScreen/ActiveOrders/CompletedOrders agar me-refresh data.
  static final ValueNotifier<int> ordersRefreshNotifier = ValueNotifier<int>(0);

  static void notifyOrdersChanged() {
    ordersRefreshNotifier.value++;
  }

  static OrderModel _parseOrder(Map<String, dynamic> raw) {
    final items = raw['items'] is List ? raw['items'] as List : const [];
    String? resolvedImage;
    if (items.isNotEmpty && items.first is Map) {
      final firstMap = items.first as Map;
      final menuId = (firstMap['menu_id'] as num?)?.toInt();
      final menuName = (firstMap['menu_name'] ?? '').toString();
      final cached = CatalogService.findCachedByMenuId(menuId) ??
          CatalogService.findCachedByName(menuName);
      resolvedImage =
          cached?.image ?? ProductModel.defaultAssetForName(menuName, 'danusan');
    }
    return OrderModel.fromBackendJson(raw, resolvedImage: resolvedImage);
  }

  // rapihin nomor HP user jadi format 08xxxxxxxxxx biar lolos validasi backend
  static String? normalizePhoneForBackend(String raw) {
    final digits = raw.replaceAll(RegExp(r'\D'), '');
    if (digits.isEmpty) return null;
    String normalized = digits;
    if (normalized.startsWith('62')) {
      normalized = '0${normalized.substring(2)}';
    }
    if (RegExp(r'^08\d{8,11}$').hasMatch(normalized)) {
      return normalized;
    }
    return null;
  }

  // pastikan semua item keranjang punya backendMenuId asli dari MySQL
  static Future<
      List<({int menuId, int? merchantId, int qty, List<int> optionIds})>>
      _resolveBackendItems(List<CartItem> items) async {
    if (CatalogService.cachedMenus.isEmpty) {
      await CatalogService.fetchMenus();
    }

    final resolved =
        <({int menuId, int? merchantId, int qty, List<int> optionIds})>[];
    for (final item in items) {
      int? menuId = item.product.backendMenuId;
      int? merchantId = item.product.merchantId;
      if (menuId == null) {
        final match = CatalogService.findCachedByName(item.product.name);
        menuId = match?.backendMenuId;
        merchantId = match?.merchantId;
      }
      if (menuId != null) {
        resolved.add((
          menuId: menuId,
          merchantId: merchantId,
          qty: item.quantity.clamp(1, 1000),
          optionIds: item.optionIds,
        ));
      }
    }

    if (resolved.isEmpty) return const [];

    final primaryMerchant = resolved.first.merchantId;
    if (primaryMerchant == null) return resolved;
    return resolved
        .where((r) => r.merchantId == null || r.merchantId == primaryMerchant)
        .toList();
  }

  static Future<int> _resolvePickupPointId(String locationName) async {
    final pickupPoints = await CatalogService.fetchPickupPoints();
    if (pickupPoints.isEmpty) {
      throw const ApiException(
        statusCode: 400,
        message: 'Titik temu kampus belum tersedia di database server.',
      );
    }

    int pickupPointId = pickupPoints.first.id;
    final locLower = locationName.trim().toLowerCase();
    for (final p in pickupPoints) {
      if (locLower.contains(p.name.toLowerCase()) ||
          p.name.toLowerCase().contains(locLower)) {
        pickupPointId = p.id;
        break;
      }
    }
    return pickupPointId;
  }

  /// Hitung quote pesanan & diskon voucher langsung dari server (`POST /orders/quote`).
  static Future<OrderQuoteResult> quoteOrder({
    required List<CartItem> items,
    required String locationName,
    List<String> promoCodes = const [],
  }) async {
    if (!await ApiClient.hasBackendToken()) {
      throw const ApiException(
        statusCode: 401,
        message: 'Silakan login terlebih dahulu untuk memakai voucher.',
      );
    }

    final resolved = await _resolveBackendItems(items);
    if (resolved.isEmpty) {
      throw const ApiException(
        statusCode: 400,
        message: 'Menu yang dipilih belum terdaftar di server.',
      );
    }

    final pickupPointId = await _resolvePickupPointId(locationName);
    final res = await ApiClient.post(
      '/orders/quote',
      body: {
        'items': resolved
            .map(
              (i) => {
                'menu_id': i.menuId,
                'qty': i.qty,
                'option_ids': i.optionIds,
              },
            )
            .toList(),
        'pickup_point_id': pickupPointId,
        if (promoCodes.isNotEmpty) 'promo_codes': promoCodes,
      },
    );

    final data = res['data'] is Map<String, dynamic>
        ? res['data'] as Map<String, dynamic>
        : const <String, dynamic>{};

    final applied = <({String code, String slot, double amount})>[];
    final rawApplied = data['vouchers_applied'];
    if (rawApplied is List) {
      for (final row in rawApplied.whereType<Map>()) {
        applied.add((
          code: (row['code'] ?? '').toString(),
          slot: (row['slot'] ?? 'toko').toString(),
          amount: (row['amount'] as num?)?.toDouble() ?? 0,
        ));
      }
    }

    return OrderQuoteResult(
      subtotal: (data['subtotal'] as num?)?.toDouble() ?? 0,
      discount: (data['discount'] as num?)?.toDouble() ?? 0,
      merchantDiscount: (data['merchant_discount'] as num?)?.toDouble() ?? 0,
      platformDiscount: (data['platform_discount'] as num?)?.toDouble() ?? 0,
      serviceFee: (data['service_fee'] as num?)?.toDouble() ?? 0,
      total: (data['total'] as num?)?.toDouble() ?? 0,
      vouchersApplied: applied,
    );
  }

  /// Cari nomor WhatsApp pemilik dapur dari riwayat pesanan user (jika sudah pernah memesan dari dapur ini).
  static Future<String> findMerchantWhatsapp({
    int? merchantId,
    String? merchantName,
  }) async {
    if (!await ApiClient.hasBackendToken()) return '';
    try {
      final orders = await fetchMyOrders();
      final targetName = merchantName?.trim().toLowerCase() ?? '';
      for (final o in orders) {
        final isMatch = merchantId != null
            ? o.merchantId == merchantId
            : (targetName.isNotEmpty &&
                o.merchantName.trim().toLowerCase() == targetName);
        if (isMatch) {
          final wa = CatalogService.normalizeWaNumber(o.merchantWa);
          if (wa.isNotEmpty) return wa;
        }
      }
    } catch (_) {}
    return '';
  }

  // kirim pesanan baru ke POST /orders; melempar ApiException jika belum login, gagal validasi, atau server/MySQL mati
  static Future<OrderModel> submitOrder({
    required List<CartItem> items,
    required PaymentMethod paymentMethod,
    required String customerName,
    required String customerPhone,
    required String locationName,
    required String note,
    List<String> promoCodes = const [],
    String? idempotencyKey,
  }) async {
    if (!await ApiClient.hasBackendToken()) {
      throw const ApiException(
        statusCode: 401,
        message: 'Silakan login akun terlebih dahulu agar pesanan tersimpan ke MySQL.',
      );
    }

    final resolved = await _resolveBackendItems(items);
    final backendItems = resolved
        .map(
          (i) => {
            'menu_id': i.menuId,
            'qty': i.qty,
            'option_ids': i.optionIds,
          },
        )
        .toList();

    if (backendItems.isEmpty) {
      throw const ApiException(
        statusCode: 400,
        message: 'Menu yang dipilih belum terdaftar di database MySQL server.',
      );
    }

    final pickupPointId = await _resolvePickupPointId(locationName);

    final preferredMethod = switch (paymentMethod) {
      PaymentMethod.cod => 'cod',
      PaymentMethod.virtualAccount => 'va',
      PaymentMethod.qris => 'online',
    };

    final cleanCodes = promoCodes
        .map((c) => c.trim().toUpperCase())
        .where((c) => c.isNotEmpty)
        .toSet()
        .toList();

    final res = await ApiClient.post(
      '/orders',
      extraHeaders: {
        'Idempotency-Key': idempotencyKey ?? ApiClient.generateUuidV4(),
      },
      body: {
        'items': backendItems,
        'pickup_point_id': pickupPointId,
        'payment_method': preferredMethod,
        if (cleanCodes.isNotEmpty) 'promo_codes': cleanCodes,
        'customer_name':
            customerName.trim().isNotEmpty ? customerName.trim() : null,
        'customer_phone': normalizePhoneForBackend(customerPhone),
        'note': note.trim().isNotEmpty ? note.trim() : null,
      },
    );

    final data = res['data'] is Map<String, dynamic>
        ? res['data'] as Map<String, dynamic>
        : <String, dynamic>{};
    notifyOrdersChanged();
    return _parseOrder(data);
  }

  // buat kode QRIS Midtrans resmi via POST /orders/:code/qris (idempoten)
  static Future<OrderModel> createQris(String orderCode) async {
    final res = await ApiClient.post(
      '/orders/$orderCode/qris',
      body: const <String, dynamic>{},
    );
    final data = res['data'] is Map<String, dynamic>
        ? res['data'] as Map<String, dynamic>
        : <String, dynamic>{};
    return _parseOrder(data);
  }

  // buat nomor Virtual Account Midtrans via POST /orders/:code/va (bca | bni | bri)
  static Future<OrderModel> createVa(String orderCode, String bank) async {
    final res = await ApiClient.post(
      '/orders/$orderCode/va',
      body: {'bank': bank.toLowerCase()},
    );
    final data = res['data'] is Map<String, dynamic>
        ? res['data'] as Map<String, dynamic>
        : <String, dynamic>{};
    return _parseOrder(data);
  }

  // buat halaman Midtrans Snap sebagai fallback via POST /orders/:code/online
  static Future<OrderModel> createOnlineSnap(String orderCode) async {
    final res = await ApiClient.post(
      '/orders/$orderCode/online',
      body: const <String, dynamic>{},
    );
    final data = res['data'] is Map<String, dynamic>
        ? res['data'] as Map<String, dynamic>
        : <String, dynamic>{};
    return _parseOrder(data);
  }

  // ambil detail lengkap 1 pesanan + status pembayaran Midtrans dari GET /orders/:code
  static Future<OrderModel> getOrderDetail(
    String orderCode, {
    bool silentPoll = false,
  }) async {
    if (CatalogService.cachedMenus.isEmpty) {
      try {
        await CatalogService.fetchMenus();
      } catch (_) {}
    }
    final res = await ApiClient.get(
      '/orders/$orderCode',
      redirectOnError: !silentPoll,
    );
    final data = res['data'] is Map<String, dynamic>
        ? res['data'] as Map<String, dynamic>
        : <String, dynamic>{};
    return _parseOrder(data);
  }

  // ambil link wa.me terformat resmi dari GET /orders/:code/whatsapp
  static Future<({String waNumber, String message, String url})>
      getOrderWhatsapp(String orderCode) async {
    final res = await ApiClient.get('/orders/$orderCode/whatsapp');
    final data = res['data'] is Map<String, dynamic>
        ? res['data'] as Map<String, dynamic>
        : <String, dynamic>{};
    return (
      waNumber: (data['wa_number'] ?? '').toString(),
      message: (data['message'] ?? '').toString(),
      url: (data['url'] ?? '').toString(),
    );
  }

  // ambil semua daftar pesanan user langsung dari GET /me/orders di MySQL
  static Future<List<OrderModel>> fetchMyOrders() async {
    if (!await ApiClient.hasBackendToken()) return const [];

    if (CatalogService.cachedMenus.isEmpty) {
      await CatalogService.fetchMenus();
    }

    final responses = await Future.wait([
      ApiClient.get('/me/orders', query: {'tab': 'active', 'limit': '50'}),
      ApiClient.get('/me/orders', query: {'tab': 'completed', 'limit': '50'}),
      ApiClient.get('/me/orders', query: {'tab': 'cancelled', 'limit': '50'}),
    ]);

    final orders = <OrderModel>[];
    for (final res in responses) {
      final list = res['data'];
      if (list is! List) continue;
      for (final raw in list.whereType<Map<String, dynamic>>()) {
        orders.add(_parseOrder(raw));
      }
    }
    return orders;
  }

  // batalkan pesanan aktif langsung di MySQL dan kembalikan OrderModel terbaru
  static Future<OrderModel> cancelOrder(
    String orderCode, {
    String? reason,
  }) async {
    final res = await ApiClient.post(
      '/orders/$orderCode/cancel',
      body: {
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
    );
    final data = res['data'] is Map<String, dynamic>
        ? res['data'] as Map<String, dynamic>
        : <String, dynamic>{};
    notifyOrdersChanged();
    return _parseOrder(data);
  }

  // selesaikan pesanan yang siap diambil langsung di MySQL dan kembalikan OrderModel terbaru
  static Future<OrderModel> completeOrder(String orderCode) async {
    final res = await ApiClient.post(
      '/orders/$orderCode/complete',
      body: const <String, dynamic>{},
    );
    final data = res['data'] is Map<String, dynamic>
        ? res['data'] as Map<String, dynamic>
        : <String, dynamic>{};
    notifyOrdersChanged();
    return _parseOrder(data);
  }

  // kirim ulasan menu untuk pesanan yang sudah selesai lewat POST /orders/:code/reviews
  static Future<List<int>> submitReview({
    required String orderCode,
    required List<({int menuId, int rating, String? comment})> items,
  }) async {
    final res = await ApiClient.post(
      '/orders/$orderCode/reviews',
      body: {
        'items': items
            .map(
              (i) => {
                'menu_id': i.menuId,
                'rating': i.rating.clamp(1, 5),
                'comment':
                    (i.comment != null && i.comment!.trim().isNotEmpty)
                        ? i.comment!.trim()
                        : null,
              },
            )
            .toList(),
      },
    );
    CatalogService.clearCache();
    notifyOrdersChanged();
    final data = res['data'] is Map<String, dynamic>
        ? res['data'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final reviewed = data['reviewed_menu_ids'];
    if (reviewed is List) {
      return reviewed.whereType<num>().map((e) => e.toInt()).toList();
    }
    return items.map((e) => e.menuId).toList();
  }

  // ambil daftar pesanan selesai milik pembeli yang masih bisa dinilai untuk suatu dapur
  static Future<List<OrderModel>> fetchReviewableOrdersForMerchant({
    int? merchantId,
    String? merchantName,
  }) async {
    if (!await ApiClient.hasBackendToken()) return const [];
    try {
      final res = await ApiClient.get(
        '/me/orders',
        query: const {'tab': 'completed', 'limit': '50'},
        redirectOnError: false,
      );
      final list = res['data'];
      if (list is! List) return const [];
      final targetName = merchantName?.trim().toLowerCase() ?? '';
      final parsed = list
          .whereType<Map<String, dynamic>>()
          .map(_parseOrder)
          .where((o) {
        if (!o.canReview) return false;
        if (merchantId != null && o.merchantId != null) {
          return o.merchantId == merchantId;
        }
        return targetName.isNotEmpty &&
            o.merchantName.trim().toLowerCase() == targetName;
      }).toList();
      return parsed;
    } catch (_) {
      return const [];
    }
  }
}
