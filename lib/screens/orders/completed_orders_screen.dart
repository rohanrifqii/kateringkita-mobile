// Halaman khusus riwayat pesanan yang statusnya udah selesai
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
import '../../widgets/review_order_sheet.dart';

class CompletedOrdersScreen extends StatefulWidget {
  const CompletedOrdersScreen({super.key});

  @override
  State<CompletedOrdersScreen> createState() => _CompletedOrdersScreenState();
}

class _CompletedOrdersScreenState extends State<CompletedOrdersScreen> {
  List<OrderModel> _completedOrders = const [];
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
        _completedOrders =
            all.where((o) => o.status == 'completed').toList();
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
      width: 58,
      height: 58,
      color: AppColors.secondaryBg,
      child: Icon(Icons.fastfood, color: AppColors.textMuted),
    );
    if (path.startsWith('http')) {
      return Image.network(
        path,
        width: 58,
        height: 58,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      );
    }
    return Image.asset(
      path,
      width: 58,
      height: 58,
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
          'Completed Orders',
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
                    child: _completedOrders.isEmpty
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
                                            color: AppColors.blueLight,
                                            shape: BoxShape.circle,
                                          ),
                                          child: const Icon(
                                            Icons.done_all_rounded,
                                            size: 32,
                                            color: AppColors.blue,
                                          ),
                                        ),
                                        const SizedBox(height: 16),
                                        Text(
                                          'Belum ada pesanan selesai',
                                          style: AppTextStyles.h3
                                              .copyWith(fontSize: 16),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          'Pesanan yang sudah selesai akan tercatat di sini.',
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
                            itemCount: _completedOrders.length,
                            separatorBuilder: (context, index) =>
                                const SizedBox(height: 12),
                            itemBuilder: (context, index) {
                              final order = _completedOrders[index];
                              return InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () async {
                                  await Navigator.pushNamed(
                                    context,
                                    AppRoutes.orderDetail,
                                    arguments: order,
                                  );
                                  if (mounted) _loadOrders();
                                },
                                child: Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: AppColors.surface,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(
                                        color: AppColors.cardBorder
                                            .withValues(alpha: 0.8)),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black
                                            .withValues(alpha: 0.02),
                                        blurRadius: 8,
                                        offset: const Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                  child: Row(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(12),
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
                                                .copyWith(fontSize: 15),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            '${order.quantity} Porsi • ${AppCurrency.format(order.totalPrice)} • Selesai',
                                            style: AppTextStyles.bodySmall
                                                .copyWith(
                                              color: AppColors.textSecondary,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (order.canReview) ...[
                                      GestureDetector(
                                        onTap: () async {
                                          final ok =
                                              await ReviewOrderSheet.show(
                                            context,
                                            order: order,
                                          );
                                          if (ok && mounted) _loadOrders();
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 12, vertical: 8),
                                          decoration: BoxDecoration(
                                            color: AppColors.primary,
                                            borderRadius:
                                                BorderRadius.circular(20),
                                          ),
                                          child: const Text(
                                            'Beri Nilai',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w700,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                    ],
                                    GestureDetector(
                                      onTap: () async {
                                        ProductModel? product =
                                            CatalogService.findCachedByMenuId(
                                                    order.firstMenuId) ??
                                                CatalogService.findCachedByName(
                                                    order.productName);
                                        if (product == null &&
                                            order.firstMenuId != null) {
                                          try {
                                            product =
                                                await CatalogService.fetchMenuDetail(
                                                    order.firstMenuId!);
                                          } catch (_) {}
                                        }
                                        if (!context.mounted) return;
                                        Navigator.pushNamed(
                                          context,
                                          AppRoutes.productDetail,
                                          arguments: product ??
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
                                                vendor: order.merchantName,
                                                description: '',
                                                backendMenuId:
                                                    order.firstMenuId,
                                              ),
                                        );
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 14, vertical: 8),
                                        decoration: BoxDecoration(
                                          color: AppColors.primaryBackground,
                                          borderRadius:
                                              BorderRadius.circular(20),
                                        ),
                                        child: Text(
                                          'Pesan Lagi',
                                          style: AppTextStyles.bodySmall
                                              .copyWith(
                                            color: AppColors.primary,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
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
