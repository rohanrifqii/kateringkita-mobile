// Halaman khusus daftar pesanan yang statusnya masih aktif
// Data diambil 100% langsung dari server MySQL (/me/orders) tanpa database lokal
import 'package:flutter/material.dart';

import '../../core/app_colors.dart';
import '../../core/app_currency.dart';
import '../../core/app_routes.dart';
import '../../core/app_text_styles.dart';
import '../../models/order_model.dart';
import '../../models/product_model.dart';
import '../../services/api_client.dart';
import '../../services/catalog_service.dart';
import '../../services/order_service.dart';

class ActiveOrdersScreen extends StatefulWidget {
  const ActiveOrdersScreen({super.key});

  @override
  State<ActiveOrdersScreen> createState() => _ActiveOrdersScreenState();
}

class _ActiveOrdersScreenState extends State<ActiveOrdersScreen> {
  List<OrderModel> _activeOrders = const [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    OrderService.ordersRefreshNotifier.addListener(_onOrdersRefreshSignal);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadOrders());
  }

  void _onOrdersRefreshSignal() {
    _loadOrders();
  }

  @override
  void dispose() {
    OrderService.ordersRefreshNotifier.removeListener(_onOrdersRefreshSignal);
    super.dispose();
  }

  Future<void> _loadOrders() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final all = await OrderService.fetchMyOrders();
      if (!mounted) return;
      setState(() {
        _activeOrders = all.where((o) => o.status == 'active').toList();
        _isLoading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = e.message;
      });
    }
  }

  Widget _buildImage(String path) {
    final fallback = Container(
      width: 68,
      height: 68,
      color: AppColors.secondaryBg,
      child: Icon(Icons.fastfood, color: AppColors.textMuted),
    );
    if (path.startsWith('http')) {
      return Image.network(
        path,
        width: 68,
        height: 68,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      );
    }
    return Image.asset(
      path,
      width: 68,
      height: 68,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => fallback,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Active Orders',
          style: AppTextStyles.h3.copyWith(fontSize: 18),
        ),
      ),
      body: SafeArea(
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage != null
                ? Center(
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
                  )
                : RefreshIndicator(
                    color: AppColors.primary,
                    onRefresh: _loadOrders,
                    child: _activeOrders.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              SizedBox(
                                height: 420,
                                child: Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(32),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 70,
                                          height: 70,
                                          decoration: BoxDecoration(
                                            color: AppColors.primarySoft,
                                            shape: BoxShape.circle,
                                          ),
                                          child: const Icon(
                                            Icons.inbox_rounded,
                                            size: 32,
                                            color: AppColors.primary,
                                          ),
                                        ),
                                        const SizedBox(height: 16),
                                        Text(
                                          'Tidak ada pesanan aktif',
                                          style: AppTextStyles.h3
                                              .copyWith(fontSize: 16),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          'Pesanan yang baru kamu buat akan muncul di sini.',
                                          textAlign: TextAlign.center,
                                          style: AppTextStyles.bodySmall
                                              .copyWith(
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          )
                        : ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 20, vertical: 16),
                            itemCount: _activeOrders.length,
                            separatorBuilder: (context, index) =>
                                const SizedBox(height: 14),
                            itemBuilder: (context, index) {
                              final order = _activeOrders[index];
                              return InkWell(
                                borderRadius: BorderRadius.circular(18),
                                onTap: () async {
                                  await Navigator.pushNamed(
                                    context,
                                    AppRoutes.orderDetail,
                                    arguments: order,
                                  );
                                  if (mounted) _loadOrders();
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: AppColors.surface,
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                        color: AppColors.cardBorder
                                            .withValues(alpha: 0.8)),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black
                                            .withValues(alpha: 0.04),
                                        blurRadius: 12,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: Column(
                                    children: [
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Expanded(
                                            child: Row(
                                              children: [
                                                const Icon(
                                                  Icons.storefront_rounded,
                                                  size: 16,
                                                  color: AppColors.primary,
                                                ),
                                                const SizedBox(width: 6),
                                                Flexible(
                                                  child: Text(
                                                    order.merchantName,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: AppTextStyles
                                                        .bodyMedium
                                                        .copyWith(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 10, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: AppColors.primarySoft,
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                            child: Row(
                                              children: [
                                                const Icon(Icons.timer_outlined,
                                                    size: 14,
                                                    color:
                                                        AppColors.primaryDark),
                                                const SizedBox(width: 4),
                                                Text(
                                                  order.statusBadgeLabel,
                                                  style: AppTextStyles.bodySmall
                                                      .copyWith(
                                                    color:
                                                        AppColors.primaryDark,
                                                    fontWeight: FontWeight.w700,
                                                    fontSize: 12,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    Divider(
                                        height: 24,
                                        color: AppColors.cardBorder),
                                    Row(
                                      children: [
                                        ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          child: _buildImage(order.image),
                                        ),
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                order.productName,
                                                style: AppTextStyles.h4
                                                    .copyWith(fontSize: 16),
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                '${order.quantity} Porsi • Total ${AppCurrency.format(order.totalPrice)}',
                                                style: AppTextStyles.bodyMedium
                                                    .copyWith(
                                                  color:
                                                      AppColors.textSecondary,
                                                  fontSize: 13,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        ElevatedButton.icon(
                                          icon: const Icon(
                                              Icons.chat_bubble_rounded,
                                              size: 14),
                                          label: const Text(
                                            'WhatsApp',
                                            style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold),
                                          ),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: AppColors.success,
                                            foregroundColor: Colors.white,
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 10, vertical: 8),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                            elevation: 0,
                                          ),
                                          onPressed: () {
                                            final product =
                                                CatalogService.findCachedByMenuId(
                                                        order.firstMenuId) ??
                                                    CatalogService
                                                        .findCachedByName(
                                                            order.productName) ??
                                                    ProductModel(
                                                      id: order.orderCode,
                                                      name: order.productName,
                                                      price: order.quantity > 0
                                                          ? order.totalPrice /
                                                              order.quantity
                                                          : order.totalPrice,
                                                      rating: 0,
                                                      reviewCount: 0,
                                                      image: order.image,
                                                      vendor:
                                                          order.merchantName,
                                                      description: '',
                                                    );
                                            Navigator.pushNamed(
                                              context,
                                              AppRoutes.whatsappGenerator,
                                              arguments: {
                                                'product': product,
                                                'quantity': order.quantity,
                                                'total': order.totalPrice,
                                                'orderCode': order.orderCode,
                                                'location':
                                                    order.pickupPointName,
                                              },
                                            );
                                          },
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                          ),
                  ),
      ),
    );
  }
}
