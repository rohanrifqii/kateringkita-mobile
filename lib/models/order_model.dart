// model pesanan murni hasil respons endpoint /api/v1/me/orders, /orders, & /orders/:code (MySQL)
import '../core/app_currency.dart';

DateTime? _parseIsoDate(dynamic value) {
  if (value == null) return null;
  final raw = value.toString().trim();
  if (raw.isEmpty) return null;
  return DateTime.tryParse(raw);
}

class OrderItemModel {
  final int? menuId;
  final String menuName;
  final int qty;
  final double unitPrice;
  final double lineTotal;
  final List<String> options;

  const OrderItemModel({
    this.menuId,
    required this.menuName,
    required this.qty,
    required this.unitPrice,
    required this.lineTotal,
    this.options = const [],
  });

  factory OrderItemModel.fromJson(Map<String, dynamic> json) {
    final parsedOptions = <String>[];
    final rawOpts = json['options'];
    if (rawOpts is List) {
      for (final opt in rawOpts) {
        if (opt is Map && opt['name'] != null) {
          final name = opt['name'].toString().trim();
          final extra = (opt['extra_price'] as num?)?.toDouble() ?? 0;
          if (name.isNotEmpty) {
            parsedOptions.add(
              extra > 0 ? '$name (+${AppCurrency.format(extra)})' : name,
            );
          }
        } else if (opt != null && opt.toString().trim().isNotEmpty) {
          parsedOptions.add(opt.toString());
        }
      }
    }
    return OrderItemModel(
      menuId: (json['menu_id'] as num?)?.toInt(),
      menuName: (json['menu_name'] ?? 'Menu Katering').toString(),
      qty: (json['qty'] as num?)?.toInt() ?? 1,
      unitPrice: (json['unit_price'] as num?)?.toDouble() ?? 0,
      lineTotal: (json['line_total'] as num?)?.toDouble() ?? 0,
      options: parsedOptions,
    );
  }
}

class OrderQrisModel {
  final String qrString;
  final String qrUrl;
  final DateTime? expiresAt;

  const OrderQrisModel({
    required this.qrString,
    required this.qrUrl,
    this.expiresAt,
  });

  factory OrderQrisModel.fromJson(Map<String, dynamic> json) {
    return OrderQrisModel(
      qrString: (json['qr_string'] ?? '').toString(),
      qrUrl: (json['qr_url'] ?? '').toString(),
      expiresAt: _parseIsoDate(json['expires_at']),
    );
  }
}

class OrderVaModel {
  final String bank;
  final String vaNumber;
  final DateTime? expiresAt;

  const OrderVaModel({
    required this.bank,
    required this.vaNumber,
    this.expiresAt,
  });

  factory OrderVaModel.fromJson(Map<String, dynamic> json) {
    return OrderVaModel(
      bank: (json['bank'] ?? '').toString(),
      vaNumber: (json['va_number'] ?? '').toString(),
      expiresAt: _parseIsoDate(json['expires_at']),
    );
  }
}

class OrderTimelineModel {
  final DateTime? confirmedAt;
  final DateTime? cookingAt;
  final DateTime? readyAt;
  final DateTime? completedAt;
  final DateTime? cancelledAt;

  const OrderTimelineModel({
    this.confirmedAt,
    this.cookingAt,
    this.readyAt,
    this.completedAt,
    this.cancelledAt,
  });

  factory OrderTimelineModel.fromJson(Map<String, dynamic> json) {
    return OrderTimelineModel(
      confirmedAt: _parseIsoDate(json['confirmed_at']),
      cookingAt: _parseIsoDate(json['cooking_at']),
      readyAt: _parseIsoDate(json['ready_at']),
      completedAt: _parseIsoDate(json['completed_at']),
      cancelledAt: _parseIsoDate(json['cancelled_at']),
    );
  }
}

class OrderModel {
  final String orderCode;
  final String backendStatus; // holding, confirmed, cooking, ready, completed, cancelled, expired
  final String status; // 'active', 'completed', 'cancelled'
  final String productName;
  final int? firstMenuId;
  final int quantity;
  final double totalPrice;
  final String image;
  final String merchantName;
  final String merchantWa;
  final String pickupPointName;
  final int? secondsLeft;
  final bool canCancel;
  final bool canComplete;
  final bool canReview;
  final String paymentMethod; // cod, va, online, qris
  final String paymentStatus; // unpaid, pending, paid, refunded
  final double subtotal;
  final double discount;
  final double serviceFee;
  final String? note;
  final String? cancelReason;
  final String? cancelledBy;
  final DateTime? createdAt;
  final DateTime? holdUntil;
  final int? merchantId;
  final String? merchantSlug;
  final List<OrderItemModel> items;
  final OrderTimelineModel timeline;
  final String? paymentUrl;
  final OrderQrisModel? qris;
  final OrderVaModel? va;

  const OrderModel({
    required this.orderCode,
    required this.backendStatus,
    required this.status,
    required this.productName,
    this.firstMenuId,
    required this.quantity,
    required this.totalPrice,
    required this.image,
    required this.merchantName,
    required this.merchantWa,
    required this.pickupPointName,
    this.secondsLeft,
    this.canCancel = false,
    this.canComplete = false,
    this.canReview = false,
    this.paymentMethod = 'cod',
    this.paymentStatus = 'unpaid',
    this.subtotal = 0,
    this.discount = 0,
    this.serviceFee = 0,
    this.note,
    this.cancelReason,
    this.cancelledBy,
    this.createdAt,
    this.holdUntil,
    this.merchantId,
    this.merchantSlug,
    this.items = const [],
    this.timeline = const OrderTimelineModel(),
    this.paymentUrl,
    this.qris,
    this.va,
  });

  bool get isPaid =>
      paymentStatus == 'paid' ||
      const ['confirmed', 'cooking', 'ready', 'completed']
          .contains(backendStatus);

  bool get needsOnlinePayment =>
      backendStatus == 'holding' &&
      (paymentMethod == 'online' || paymentMethod == 'va') &&
      paymentStatus != 'paid' &&
      (secondsLeft == null || secondsLeft! > 0);

  String get paymentMethodLabel {
    switch (paymentMethod) {
      case 'online':
        return 'QRIS / Online';
      case 'va':
        return 'Virtual Account';
      case 'qris':
        return 'QRIS';
      case 'cod':
      default:
        return 'Tunai (COD)';
    }
  }

  String get paymentStatusLabel {
    switch (paymentStatus) {
      case 'paid':
        return 'Lunas';
      case 'pending':
        return 'Menunggu Pembayaran';
      case 'refunded':
        return 'Dikembalikan';
      case 'unpaid':
      default:
        return paymentMethod == 'cod' ? 'Bayar Tunai' : 'Belum Dibayar';
    }
  }

  /// Label status yang ramah dibaca pada kartu pesanan & detail pesanan.
  String get statusBadgeLabel {
    switch (backendStatus) {
      case 'holding':
        if (secondsLeft != null && secondsLeft! > 0) {
          final mins = (secondsLeft! ~/ 60).toString().padLeft(2, '0');
          final secs = (secondsLeft! % 60).toString().padLeft(2, '0');
          return needsOnlinePayment ? 'Bayar: $mins:$secs' : 'Menunggu: $mins:$secs';
        }
        return needsOnlinePayment ? 'Menunggu Bayar' : 'Menunggu Konfirmasi';
      case 'confirmed':
        return 'Diterima Dapur';
      case 'cooking':
        return 'Sedang Dimasak';
      case 'ready':
        return 'Siap Diambil';
      case 'completed':
        return 'Selesai';
      case 'expired':
        return 'Kedaluwarsa';
      case 'cancelled':
      default:
        return 'Dibatalkan';
    }
  }

  OrderModel copyWith({
    int? secondsLeft,
    String? backendStatus,
    String? status,
    bool? canCancel,
    bool? canComplete,
    bool? canReview,
  }) {
    return OrderModel(
      orderCode: orderCode,
      backendStatus: backendStatus ?? this.backendStatus,
      status: status ?? this.status,
      productName: productName,
      firstMenuId: firstMenuId,
      quantity: quantity,
      totalPrice: totalPrice,
      image: image,
      merchantName: merchantName,
      merchantWa: merchantWa,
      pickupPointName: pickupPointName,
      secondsLeft: secondsLeft ?? this.secondsLeft,
      canCancel: canCancel ?? this.canCancel,
      canComplete: canComplete ?? this.canComplete,
      canReview: canReview ?? this.canReview,
      paymentMethod: paymentMethod,
      paymentStatus: paymentStatus,
      subtotal: subtotal,
      discount: discount,
      serviceFee: serviceFee,
      note: note,
      cancelReason: cancelReason,
      cancelledBy: cancelledBy,
      createdAt: createdAt,
      holdUntil: holdUntil,
      merchantId: merchantId,
      merchantSlug: merchantSlug,
      items: items,
      timeline: timeline,
      paymentUrl: paymentUrl,
      qris: qris,
      va: va,
    );
  }

  /// Konversi satu objek JSON dari `GET /me/orders`, `POST /orders`, atau `GET /orders/:code` menjadi [OrderModel].
  factory OrderModel.fromBackendJson(
    Map<String, dynamic> raw, {
    String? resolvedImage,
  }) {
    final code = (raw['code'] ?? '').toString();
    final backendStatus = (raw['status'] ?? 'holding').toString();
    final uiStatus = switch (backendStatus) {
      'completed' => 'completed',
      'cancelled' || 'expired' => 'cancelled',
      _ => 'active',
    };

    final rawItems = raw['items'] is List ? raw['items'] as List : const [];
    final parsedItems = rawItems
        .whereType<Map>()
        .map((e) => OrderItemModel.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    int totalQty = 0;
    int? firstMenuId;
    String summaryName = 'Pesanan KateringKita';

    if (parsedItems.isNotEmpty) {
      firstMenuId = parsedItems.first.menuId;
      for (final it in parsedItems) {
        totalQty += it.qty;
      }
      summaryName = parsedItems.length == 1
          ? parsedItems.first.menuName
          : '${parsedItems.first.menuName} + ${parsedItems.length - 1} menu lain';
    }
    if (totalQty <= 0) totalQty = 1;

    final merchantMap = raw['merchant'] is Map<String, dynamic>
        ? raw['merchant'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final pickupMap = raw['pickup_point'] is Map<String, dynamic>
        ? raw['pickup_point'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final timelineMap = raw['timeline'] is Map<String, dynamic>
        ? raw['timeline'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final paymentMap = raw['payment'] is Map<String, dynamic>
        ? raw['payment'] as Map<String, dynamic>
        : const <String, dynamic>{};

    final paymentMethod =
        (raw['payment_method'] ?? paymentMap['method'] ?? 'cod').toString();
    final paymentStatus =
        (raw['payment_status'] ?? paymentMap['status'] ?? 'unpaid').toString();

    final qrisMap = paymentMap['qris'] is Map<String, dynamic>
        ? paymentMap['qris'] as Map<String, dynamic>
        : null;
    final vaMap = paymentMap['va'] is Map<String, dynamic>
        ? paymentMap['va'] as Map<String, dynamic>
        : null;

    final noteRaw = raw['note']?.toString().trim();
    final cancelReasonRaw = raw['cancel_reason']?.toString().trim();
    final merchantId = (merchantMap['id'] as num?)?.toInt();
    final merchantSlugRaw = merchantMap['slug']?.toString().trim();

    return OrderModel(
      orderCode: code,
      backendStatus: backendStatus,
      status: uiStatus,
      productName: summaryName,
      firstMenuId: firstMenuId,
      quantity: totalQty,
      totalPrice: (raw['total'] as num?)?.toDouble() ?? 0,
      image: resolvedImage ?? 'assets/images/nasi_kuning.png',
      merchantName:
          (merchantMap['business_name'] ?? 'Mitra KateringKita').toString(),
      merchantWa: (merchantMap['wa_number'] ?? '').toString(),
      pickupPointName: (pickupMap['name'] ?? '').toString(),
      secondsLeft: (raw['seconds_left'] as num?)?.toInt(),
      canCancel: raw['can_cancel'] == true,
      canComplete: raw['can_complete'] == true,
      canReview: raw['can_review'] == true,
      paymentMethod: paymentMethod,
      paymentStatus: paymentStatus,
      subtotal: (raw['subtotal'] as num?)?.toDouble() ?? 0,
      discount: (raw['discount'] as num?)?.toDouble() ?? 0,
      serviceFee: (raw['service_fee'] as num?)?.toDouble() ?? 0,
      note: (noteRaw != null && noteRaw.isNotEmpty) ? noteRaw : null,
      cancelReason: (cancelReasonRaw != null && cancelReasonRaw.isNotEmpty)
          ? cancelReasonRaw
          : null,
      cancelledBy: raw['cancelled_by']?.toString(),
      createdAt: _parseIsoDate(raw['created_at']),
      holdUntil: _parseIsoDate(raw['hold_until']),
      merchantId: merchantId,
      merchantSlug: (merchantSlugRaw != null && merchantSlugRaw.isNotEmpty)
          ? merchantSlugRaw
          : null,
      items: parsedItems,
      timeline: OrderTimelineModel.fromJson(timelineMap),
      paymentUrl: paymentMap['payment_url']?.toString(),
      qris: qrisMap != null ? OrderQrisModel.fromJson(qrisMap) : null,
      va: vaMap != null ? OrderVaModel.fromJson(vaMap) : null,
    );
  }
}
