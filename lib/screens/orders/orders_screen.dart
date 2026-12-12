// Halaman daftar semua pesanan (tab Aktif, Selesai, dan Batal)
// Terhubung 100% ke API /me/orders & /orders/:code (MySQL), mendukung klik ke Detail Pesanan & update status instan
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_colors.dart';
import '../../core/app_currency.dart';
import '../../core/app_routes.dart';
import '../../core/app_text_styles.dart';
import '../../models/order_model.dart';
import '../../models/product_model.dart';
import '../../services/api_client.dart';
import '../../services/catalog_service.dart';
import '../../services/order_service.dart';
import '../../widgets/app_modal_dialog.dart';
import '../../widgets/payment_method_tile.dart';
import '../../widgets/review_order_sheet.dart';

class OrdersScreen extends StatefulWidget {
  final GlobalKey? tabsTourKey;

  const OrdersScreen({super.key, this.tabsTourKey});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  static const List<FontFeature> _tabular = [FontFeature.tabularFigures()];

  int _selectedTabIndex = 0;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  List<OrderModel> _allOrders = const [];
  final Set<String> _busyOrderCodes = {};
  bool _isLoading = true;
  String? _errorMessage;
  Timer? _countdownTimer;

  @override
  void initState() {
    super.initState();
    OrderService.ordersRefreshNotifier.addListener(_onOrdersRefreshSignal);
    _startLiveCountdown();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadOrders());
  }

  void _onOrdersRefreshSignal() {
    _loadOrders(showLoading: false);
  }

  void _startLiveCountdown() {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _allOrders.isEmpty) return;
      bool changed = false;
      bool reachedZero = false;
      final updated = _allOrders.map((o) {
        if (o.backendStatus == 'holding' &&
            o.secondsLeft != null &&
            o.secondsLeft! > 0) {
          changed = true;
          final next = o.secondsLeft! - 1;
          if (next == 0) reachedZero = true;
          return o.copyWith(secondsLeft: next);
        }
        return o;
      }).toList();

      if (changed) {
        setState(() => _allOrders = updated);
      }
      if (reachedZero) {
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted) _loadOrders(showLoading: false);
        });
      }
    });
  }

  Future<void> _loadOrders({bool showLoading = true}) async {
    if (!mounted) return;
    if (showLoading) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final fetched = await OrderService.fetchMyOrders();
      if (!mounted) return;
      setState(() {
        _allOrders = fetched;
        _isLoading = false;
        _errorMessage = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        if (_allOrders.isEmpty || showLoading) {
          _errorMessage = e.message;
        }
      });
    }
  }

  @override
  void dispose() {
    OrderService.ordersRefreshNotifier.removeListener(_onOrdersRefreshSignal);
    _countdownTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<ProductModel> _resolveProductForOrder(OrderModel order) async {
    final cached = CatalogService.findCachedByMenuId(order.firstMenuId) ??
        CatalogService.findCachedByName(order.productName);
    if (cached != null) return cached;

    if (order.firstMenuId != null) {
      try {
        final live = await CatalogService.fetchMenuDetail(order.firstMenuId!);
        if (live != null) return live;
      } catch (_) {}
    }

    return ProductModel(
      id: order.firstMenuId != null
          ? 'menu-${order.firstMenuId}'
          : order.orderCode,
      name: order.productName,
      price: order.quantity > 0 ? order.totalPrice / order.quantity : order.totalPrice,
      rating: 0,
      reviewCount: 0,
      image: order.image,
      vendor: order.merchantName,
      description: '',
      backendMenuId: order.firstMenuId,
    );
  }

  Future<void> _openOrderDetail(OrderModel order) async {
    await Navigator.pushNamed(
      context,
      AppRoutes.orderDetail,
      arguments: order,
    );
    if (mounted) {
      _loadOrders(showLoading: false);
    }
  }

  Future<void> _openPayment(OrderModel order) async {
    await Navigator.pushNamed(
      context,
      AppRoutes.payment,
      arguments: {
        'order': order,
        'paymentMethod': order.paymentMethod == 'va'
            ? PaymentMethod.virtualAccount
            : PaymentMethod.qris,
      },
    );
    if (mounted) {
      _loadOrders(showLoading: false);
    }
  }

  Future<void> _openWhatsApp(OrderModel order) async {
    try {
      final wa = await OrderService.getOrderWhatsapp(order.orderCode);
      if (wa.url.isNotEmpty) {
        final uri = Uri.tryParse(wa.url);
        if (uri != null &&
            await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          return;
        }
      }
    } catch (_) {}

    if (!mounted) return;
    final product = await _resolveProductForOrder(order);
    if (!mounted) return;
    Navigator.pushNamed(
      context,
      AppRoutes.whatsappGenerator,
      arguments: {
        'product': product,
        'quantity': order.quantity,
        'total': order.totalPrice,
        'orderCode': order.orderCode,
        'location': order.pickupPointName,
        'note': order.note ?? '-',
      },
    );
  }

  Future<void> _handleCancelOrder(OrderModel order) async {
    if (_busyOrderCodes.contains(order.orderCode)) return;

    final confirmed = await AppModalDialog.show<bool>(
      context: context,
      type: AppModalType.question,
      title: 'Batalkan Pesanan?',
      message:
          'Pesanan "${order.productName}" dari ${order.merchantName} akan dibatalkan dan kuota akan dikembalikan.',
      primaryButtonText: 'Ya, Batalkan',
      secondaryButtonText: 'Tidak',
      onPrimaryPressed: () => Navigator.pop(context, true),
      onSecondaryPressed: () => Navigator.pop(context, false),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busyOrderCodes.add(order.orderCode));

    try {
      final updated = await OrderService.cancelOrder(order.orderCode);
      if (!mounted) return;
      // Update state secara instan supaya card langsung pindah dari Aktif ke Batal tanpa reload
      setState(() {
        _allOrders = _allOrders
            .map((o) => o.orderCode == updated.orderCode ? updated : o)
            .toList();
        _busyOrderCodes.remove(order.orderCode);
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text('Pesanan berhasil dibatalkan.'),
            behavior: SnackBarBehavior.floating,
            action: SnackBarAction(
              label: 'Lihat',
              onPressed: () {
                if (mounted) setState(() => _selectedTabIndex = 2);
              },
            ),
          ),
        );
      _loadOrders(showLoading: false);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busyOrderCodes.remove(order.orderCode));
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(e.message),
            backgroundColor: AppColors.danger,
            behavior: SnackBarBehavior.floating,
          ),
        );
      if (e.statusCode == 409) {
        _loadOrders(showLoading: false);
      }
    }
  }

  Future<void> _handleCompleteOrder(OrderModel order) async {
    if (_busyOrderCodes.contains(order.orderCode)) return;
    setState(() => _busyOrderCodes.add(order.orderCode));

    try {
      final updated = await OrderService.completeOrder(order.orderCode);
      if (!mounted) return;
      setState(() {
        _allOrders = _allOrders
            .map((o) => o.orderCode == updated.orderCode ? updated : o)
            .toList();
        _busyOrderCodes.remove(order.orderCode);
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text('Pesanan selesai! Terima kasih.'),
            behavior: SnackBarBehavior.floating,
            action: SnackBarAction(
              label: 'Lihat',
              onPressed: () {
                if (mounted) setState(() => _selectedTabIndex = 1);
              },
            ),
          ),
        );
      _loadOrders(showLoading: false);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busyOrderCodes.remove(order.orderCode));
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(e.message),
            backgroundColor: AppColors.danger,
            behavior: SnackBarBehavior.floating,
          ),
        );
    }
  }

  Widget _buildOrderImage(String path) {
    final fallback = Container(
      width: 64,
      height: 64,
      color: AppColors.secondaryBg,
      child: Icon(Icons.fastfood, color: AppColors.textMuted, size: 28),
    );
    if (path.startsWith('http')) {
      return Image.network(
        path,
        width: 64,
        height: 64,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      );
    }
    return Image.asset(
      path,
      width: 64,
      height: 64,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => fallback,
    );
  }

  ({Color bg, Color fg, IconData? icon}) _statusBadgeStyle(OrderModel order) {
    switch (order.backendStatus) {
      case 'holding':
        return (
          bg: AppColors.primarySoft,
          fg: AppColors.primaryDark,
          icon: Icons.timer_outlined,
        );
      case 'confirmed':
        return (
          bg: AppColors.blueLight,
          fg: AppColors.blue,
          icon: Icons.check_circle_outline_rounded,
        );
      case 'cooking':
        return (
          bg: AppColors.primarySoft,
          fg: AppColors.primaryDark,
          icon: Icons.soup_kitchen_rounded,
        );
      case 'ready':
      case 'completed':
        return (
          bg: AppColors.successLight,
          fg: AppColors.successDark,
          icon: Icons.check_rounded,
        );
      case 'expired':
      case 'cancelled':
      default:
        return (
          bg: AppColors.dangerLight,
          fg: AppColors.danger,
          icon: Icons.close_rounded,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeOrders =
        _allOrders.where((o) => o.status == 'active').toList();
    final completedOrders =
        _allOrders.where((o) => o.status == 'completed').toList();
    final cancelledOrders =
        _allOrders.where((o) => o.status == 'cancelled').toList();

    List<OrderModel> currentList;
    if (_selectedTabIndex == 0) {
      currentList = activeOrders;
    } else if (_selectedTabIndex == 1) {
      currentList = completedOrders;
    } else {
      currentList = cancelledOrders;
    }

    if (_searchQuery.isNotEmpty) {
      final q = _searchQuery.toLowerCase();
      currentList = currentList
          .where((o) =>
              o.productName.toLowerCase().contains(q) ||
              o.merchantName.toLowerCase().contains(q))
          .toList();
    }

    final tabs = [
      'Aktif (${activeOrders.length})',
      'Selesai (${completedOrders.length})',
      'Batal (${cancelledOrders.length})',
    ];

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.primary,
          onRefresh: () => _loadOrders(showLoading: false),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (Navigator.canPop(context)) ...[
                            IconButton(
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              icon: Icon(Icons.arrow_back_ios_new_rounded,
                                  size: 20, color: AppColors.textPrimary),
                              onPressed: () => Navigator.pop(context),
                            ),
                            const SizedBox(width: 12),
                          ],
                          Text(
                            'Pesanan Saya',
                            style: AppTextStyles.h2.copyWith(fontSize: 24),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Container(
                        height: 46,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.search_rounded,
                                color: AppColors.textMuted, size: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: _searchController,
                                onChanged: (val) {
                                  setState(() {
                                    _searchQuery = val.trim();
                                  });
                                },
                                decoration: InputDecoration(
                                  hintText: 'Cari nama menu atau dapur...',
                                  hintStyle: AppTextStyles.bodyMedium.copyWith(
                                    color: AppColors.textMuted,
                                    fontSize: 13,
                                  ),
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  errorBorder: InputBorder.none,
                                  disabledBorder: InputBorder.none,
                                  filled: false,
                                  contentPadding: EdgeInsets.zero,
                                  isDense: true,
                                ),
                              ),
                            ),
                            if (_searchQuery.isNotEmpty)
                              GestureDetector(
                                onTap: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                },
                                child: Icon(Icons.close_rounded,
                                    color: AppColors.textMuted, size: 18),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      // Segmented Tab Full-Width (tidak terpotong di kiri/kanan)
                      Container(
                        key: widget.tabsTourKey,
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: AppColors.secondaryBg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppColors.cardBorder.withValues(alpha: 0.7),
                          ),
                        ),
                        child: Row(
                          children: List.generate(tabs.length, (index) {
                            final isSelected = _selectedTabIndex == index;
                            return Expanded(
                              child: GestureDetector(
                                onTap: () {
                                  setState(() => _selectedTabIndex = index);
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 9),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? AppColors.primary
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    tabs[index],
                                    textAlign: TextAlign.center,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyles.bodySmall.copyWith(
                                      color: isSelected
                                          ? Colors.white
                                          : AppColors.textSecondary,
                                      fontWeight: isSelected
                                          ? FontWeight.w700
                                          : FontWeight.w600,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              ),
              if (_isLoading)
                const SliverFillRemaining(
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_errorMessage != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _errorMessage!,
                            textAlign: TextAlign.center,
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: AppColors.danger,
                            ),
                          ),
                          const SizedBox(height: 12),
                          ElevatedButton(
                            onPressed: _loadOrders,
                            child: const Text('Coba Lagi'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else if (currentList.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _buildEmptyState(),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 110),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final order = currentList[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: _buildOrderCard(order),
                        );
                      },
                      childCount: currentList.length,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    String message;
    if (_selectedTabIndex == 0) {
      message = 'Belum ada pesanan aktif.';
    } else if (_selectedTabIndex == 1) {
      message = 'Belum ada pesanan yang selesai.';
    } else {
      message = 'Belum ada pesanan yang dibatalkan.';
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.receipt_long_rounded,
                size: 38,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              message,
              style: AppTextStyles.h3.copyWith(fontSize: 16),
            ),
            const SizedBox(height: 6),
            Text(
              'Pesanan baru yang kamu checkout akan muncul dan terpantau otomatis di sini.',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textSecondary,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 18),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              ),
              onPressed: () {
                Navigator.pushNamedAndRemoveUntil(
                  context,
                  AppRoutes.mainNav,
                  (r) => false,
                  arguments: 0,
                );
              },
              child: const Text('Jelajahi Menu Katering'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOrderCard(OrderModel order) {
    final isOrderActive = order.status == 'active';
    final isBusy = _busyOrderCodes.contains(order.orderCode);
    final badge = _statusBadgeStyle(order);

    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _openOrderDetail(order),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border:
                Border.all(color: AppColors.cardBorder.withValues(alpha: 0.85)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.03),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header Kartu: Nama Dapur di kiri + Status Pill di kanan (tanpa kode mentah KK-2026...)
              Row(
                children: [
                  const Icon(
                    Icons.storefront_rounded,
                    size: 16,
                    color: AppColors.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      order.merchantName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTextStyles.h4.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: badge.bg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (badge.icon != null) ...[
                          Icon(badge.icon, size: 12, color: badge.fg),
                          const SizedBox(width: 4),
                        ],
                        Text(
                          order.statusBadgeLabel,
                          style: AppTextStyles.bodySmall.copyWith(
                            color: badge.fg,
                            fontWeight: FontWeight.w700,
                            fontSize: 11,
                            fontFeatures: _tabular,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // Isi Kartu: Foto Menu + Nama Menu, Jumlah/Metode, Titik Temu + Panah ke Detail
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: _buildOrderImage(order.image),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          order.productName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.h4.copyWith(fontSize: 14.5),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${order.quantity} Porsi • ${order.paymentMethodLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        if (order.pickupPointName.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Icon(Icons.location_on_outlined,
                                  size: 13, color: AppColors.textMuted),
                              const SizedBox(width: 3),
                              Expanded(
                                child: Text(
                                  order.pickupPointName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color: AppColors.textMuted,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.textMuted,
                    size: 22,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Divider(height: 1, color: AppColors.cardBorder),
              const SizedBox(height: 10),
              // Footer Kartu: Total Pembayaran di kiri + Aksi Cepat di kanan
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Total Pembayaran',
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.textMuted,
                            fontSize: 10.5,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          AppCurrency.format(order.totalPrice),
                          style: AppTextStyles.price.copyWith(
                            fontSize: 14.5,
                            fontFeatures: _tabular,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (isBusy)
                    const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    )
                  else ...[
                    if (isOrderActive && order.canCancel)
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => _handleCancelOrder(order),
                        child: Text(
                          'Batalkan',
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.danger,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    if (order.needsOnlinePayment) ...[
                      const SizedBox(width: 6),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () => _openPayment(order),
                        child: const Text(
                          'Bayar Sekarang',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ] else if (isOrderActive && order.canComplete) ...[
                      const SizedBox(width: 6),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () => _handleCompleteOrder(order),
                        child: const Text(
                          'Selesai',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ] else if (isOrderActive) ...[
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.successDark,
                          side: BorderSide(
                              color: AppColors.success.withValues(alpha: 0.5)),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 11, vertical: 7),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () => _openWhatsApp(order),
                        icon: const Icon(Icons.chat_rounded, size: 14),
                        label: const Text(
                          'WhatsApp',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ] else ...[
                      if (order.status == 'completed' && order.canReview) ...[
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 11, vertical: 7),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () async {
                            final ok = await ReviewOrderSheet.show(
                              context,
                              order: order,
                            );
                            if (ok && mounted) {
                              setState(() {
                                _allOrders = _allOrders
                                    .map((o) => o.orderCode == order.orderCode
                                        ? o.copyWith(canReview: false)
                                        : o)
                                    .toList();
                              });
                              _loadOrders(showLoading: false);
                            }
                          },
                          icon: const Icon(Icons.star_outline_rounded, size: 14),
                          label: const Text(
                            'Beri Nilai',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: AppColors.primary),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 7),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () async {
                          final product = await _resolveProductForOrder(order);
                          if (!mounted) return;
                          Navigator.pushNamed(
                            context,
                            AppRoutes.productDetail,
                            arguments: product,
                          );
                        },
                        child: Text(
                          'Pesan Lagi',
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
