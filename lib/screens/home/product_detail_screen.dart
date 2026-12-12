import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../core/app_colors.dart';
import '../../core/app_currency.dart';
import '../../core/app_routes.dart';
import '../../core/app_text_styles.dart';
import '../../data/liked_store.dart';
import '../../models/cart_item.dart';
import '../../models/product_model.dart';
import '../../providers/cart_provider.dart';
import '../../services/api_client.dart';
import '../../services/catalog_service.dart';
import '../../widgets/cart_actions.dart';

class ProductDetailScreen extends StatefulWidget {
  final ProductModel? product;
  final int? initialQuantity;

  const ProductDetailScreen({
    super.key,
    this.product,
    this.initialQuantity,
  });

  @override
  State<ProductDetailScreen> createState() => _ProductDetailScreenState();
}

class _ProductDetailScreenState extends State<ProductDetailScreen> {
  late ProductModel _product;
  int _selectedOptionIndex = 0;
  int _currentImageIndex = 0;
  int _selectedQty = 1;
  bool _argsInitialized = false;
  final PageController _imagePageController = PageController();

  List<String> get _galleryImages {
    final images = <String>[
      if (_product.image.isNotEmpty) _product.image,
      ..._product.gallery
          .where((img) => img.isNotEmpty && img != _product.image),
    ];
    return images;
  }

  int _clampQuantity(int qty, ProductModel product) {
    final quota = product.availableQuota;
    final maxAllowed = (quota != null && quota > 0)
        ? math.min(quota, CartProvider.maxQuantityPerItem)
        : CartProvider.maxQuantityPerItem;
    return qty.clamp(1, maxAllowed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_argsInitialized) return;
    _argsInitialized = true;
    final args = ModalRoute.of(context)?.settings.arguments;
    int requestedQty = widget.initialQuantity ?? 1;
    if (args is Map) {
      final argProduct = args['product'];
      if (argProduct is ProductModel) {
        _product = argProduct;
      } else {
        _product = widget.product ?? ProductModel.empty;
      }
      final argQty = args['initialQuantity'];
      if (argQty is num && argQty >= 1) {
        requestedQty = argQty.toInt();
      }
    } else if (args is ProductModel) {
      _product = args;
    } else {
      _product = widget.product ?? ProductModel.empty;
    }
    _selectedQty = _clampQuantity(requestedQty, _product);
    if (_product.backendMenuId != null) {
      _refreshLiveMenuDetail(_product.backendMenuId!);
    }
  }

  Future<void> _refreshLiveMenuDetail(int menuId) async {
    try {
      final live = await CatalogService.fetchMenuDetail(menuId);
      if (!mounted || live == null) return;
      setState(() {
        _product = live;
        _selectedQty = _clampQuantity(_selectedQty, live);
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _imagePageController.dispose();
    super.dispose();
  }

  void _goToCheckout() {
    Navigator.pushNamed(
      context,
      AppRoutes.checkout,
      arguments: CheckoutRequest(
        items: [CartItem(product: _product, quantity: _selectedQty)],
        fromCart: false,
      ),
    );
  }

  Future<void> _promptDetailQuantity() async {
    final newQty = await CartActions.showQuantityDialog(
      context,
      product: _product,
      initialQuantity: _selectedQty,
      allowZeroRemove: false,
    );
    if (newQty != null && newQty >= 1 && mounted) {
      setState(() => _selectedQty = newQty);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          // Scrollable content
          SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Hero Image Carousel
                Stack(
                  children: [
                    SizedBox(
                      height: 340,
                      width: double.infinity,
                      child: _galleryImages.isEmpty
                          ? Container(
                              height: 340,
                              color: AppColors.secondaryBg,
                              child: Icon(Icons.fastfood,
                                  size: 64, color: AppColors.textMuted),
                            )
                          : PageView.builder(
                              controller: _imagePageController,
                              itemCount: _galleryImages.length,
                              onPageChanged: (index) {
                                setState(() => _currentImageIndex = index);
                              },
                              itemBuilder: (context, index) {
                                final path = _galleryImages[index];
                                final fallback = Container(
                                  height: 340,
                                  color: AppColors.secondaryBg,
                                  child: Icon(Icons.fastfood,
                                      size: 64, color: AppColors.textMuted),
                                );
                                if (path.startsWith('http')) {
                                  return Image.network(
                                    path,
                                    width: double.infinity,
                                    height: 340,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => fallback,
                                  );
                                }
                                return Image.asset(
                                  path,
                                  width: double.infinity,
                                  height: 340,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => fallback,
                                );
                              },
                            ),
                    ),
                    // Carousel Indicators
                    Positioned(
                      bottom: 24,
                      left: 0,
                      right: 0,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(_galleryImages.length, (index) {
                          final isSelected = _currentImageIndex == index;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            width: isSelected ? 22 : 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? AppColors.primary
                                  : Colors.white.withValues(alpha: 0.75),
                              borderRadius: BorderRadius.circular(3),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.15),
                                  blurRadius: 4,
                                ),
                              ],
                            ),
                          );
                        }),
                      ),
                    ),
                  ],
                ),

                // Sheet Content
                Transform.translate(
                  offset: const Offset(0, -16),
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black12,
                          blurRadius: 16,
                          offset: Offset(0, -4),
                        ),
                      ],
                    ),
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 120),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Title
                        Text(
                          _product.name,
                          style: AppTextStyles.h1.copyWith(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        // Price
                        Text(
                          '${AppCurrency.format(_product.price)} / ${_product.unitLabel ?? 'porsi'}',
                          style: AppTextStyles.price.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        // Rating & Review Tag
                        Row(
                          children: [
                            Row(
                              children: List.generate(5, (i) {
                                final r = _product.rating;
                                IconData icon;
                                Color color;
                                if (r >= i + 1) {
                                  icon = Icons.star_rounded;
                                  color = AppColors.warning;
                                } else if (r >= i + 0.5) {
                                  icon = Icons.star_half_rounded;
                                  color = AppColors.warning;
                                } else {
                                  icon = Icons.star_outline_rounded;
                                  color = AppColors.textMuted
                                      .withValues(alpha: 0.45);
                                }
                                return Icon(icon, color: color, size: 18);
                              }),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${_product.rating > 0 ? _product.rating.toStringAsFixed(1) : 'Baru'} (${_product.reviewCount} ulasan)',
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: AppColors.textSecondary,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Quota Warning Card (dari database MySQL)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: AppColors.primarySoft,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: AppColors.primary.withValues(alpha: 0.28),
                            ),
                          ),
                          child: Text(
                            _product.availableQuota == null
                                ? 'Stok tersedia dari database server'
                                : (_product.availableQuota! <= 0
                                    ? 'Kuota menu hari ini sedang habis'
                                    : '🔥 Tersisa ${_product.availableQuota} ${_product.unitLabel ?? 'porsi'} untuk kuota hari ini!'),
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.primaryDark,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Store / Dapur Profile Card (Clickable -> StoreProfileScreen)
                        GestureDetector(
                          onTap: () {
                            Navigator.pushNamed(
                              context,
                              AppRoutes.storeProfile,
                              arguments: {
                                'name': _product.vendor,
                                'slug': _product.merchantSlug,
                              },
                            );
                          },
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppColors.background,
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: AppColors.cardBorder,
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    color: AppColors.primarySoft,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Icon(
                                    Icons.storefront_rounded,
                                    color: AppColors.primary,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Padding(
                                            padding: EdgeInsets.only(top: 2),
                                            child: Icon(
                                              Icons.verified_rounded,
                                              color: AppColors.primary,
                                              size: 15,
                                            ),
                                          ),
                                          const SizedBox(width: 5),
                                          Expanded(
                                            child: Text(
                                              _product.vendor,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: AppTextStyles.h4.copyWith(
                                                fontSize: 14,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Row(
                                        children: [
                                          const Icon(
                                            Icons.star_rounded,
                                            color: AppColors.warning,
                                            size: 14,
                                          ),
                                          const SizedBox(width: 3),
                                          Expanded(
                                            child: Text(
                                              '${_product.rating > 0 ? _product.rating.toStringAsFixed(1) : 'Baru'} • Mitra Dapur KateringKita',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: AppTextStyles.bodySmall
                                                  .copyWith(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.textSecondary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.primarySoft,
                                          borderRadius:
                                              BorderRadius.circular(20),
                                          border: Border.all(
                                            color: AppColors.primary
                                                .withValues(alpha: 0.35),
                                          ),
                                        ),
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              'Kunjungi Dapur',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w800,
                                                color: AppColors.primary,
                                              ),
                                            ),
                                            SizedBox(width: 2),
                                            Icon(
                                              Icons.chevron_right_rounded,
                                              size: 15,
                                              color: AppColors.primary,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),

                        // Description
                        Text(
                          'Description',
                          style: AppTextStyles.h3.copyWith(fontSize: 16),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _product.description,
                          style: AppTextStyles.bodyMedium.copyWith(
                            color: AppColors.textSecondary,
                            height: 1.5,
                            fontSize: 13,
                          ),
                        ),
                        const SizedBox(height: 20),

                        // Option Pills
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: List.generate(_product.options.length, (index) {
                            final isSelected = _selectedOptionIndex == index;
                            final opt = _product.options[index];
                            return GestureDetector(
                              onTap: () {
                                setState(() {
                                  _selectedOptionIndex = index;
                                });
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? AppColors.primaryBackground
                                      : AppColors.surface,
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: isSelected ? AppColors.primary : AppColors.cardBorder,
                                    width: isSelected ? 1.5 : 1,
                                  ),
                                ),
                                child: Text(
                                  isSelected ? '✓ $opt' : opt,
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color: isSelected ? AppColors.primary : AppColors.textSecondary,
                                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Top Floating Navigation Bar (Back & Favorite)
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Back Button
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.9),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.1),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                    child: IconButton(
                      icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
                      color: AppColors.textPrimary,
                      onPressed: () => Navigator.pop(context),
                    ),
                  ),
                  // Favorite Button
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.9),
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.1),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                    child: ValueListenableBuilder<Set<String>>(
                      valueListenable: LikedStore.likedNotifier,
                      builder: (context, likedIds, child) {
                        final isLiked = likedIds.contains(_product.id);
                        return IconButton(
                          icon: Icon(
                            isLiked
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            size: 20,
                            color: isLiked
                                ? AppColors.danger
                                : AppColors.textPrimary,
                          ),
                          onPressed: () async {
                            try {
                              final nowLiked =
                                  await LikedStore.toggleLike(_product.id);
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(nowLiked
                                      ? 'Ditambahkan ke favorit: ${_product.name}'
                                      : 'Dihapus dari favorit: ${_product.name}'),
                                  duration: const Duration(seconds: 1),
                                ),
                              );
                            } on ApiException catch (e) {
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(e.message),
                                  backgroundColor: AppColors.danger,
                                ),
                              );
                            }
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Bottom Bar: Stepper (bisa diketik) + Tombol Checkout langsung ke CheckoutScreen
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _buildBottomActionArea(),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomActionArea() {
    final isSoldOut =
        _product.availableQuota != null && _product.availableQuota! <= 0;

    Widget stepBtn(IconData icon, VoidCallback onTap, {bool filled = false}) {
      return GestureDetector(
        onTap: onTap,
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: filled ? AppColors.primary : AppColors.background,
            borderRadius: BorderRadius.circular(11),
            border: filled
                ? null
                : Border.all(color: AppColors.primary, width: 1.3),
          ),
          child: Icon(
            icon,
            size: 20,
            color: filled ? Colors.white : AppColors.primary,
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.cardBorder)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 12,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Row(
            children: [
              stepBtn(
                Icons.remove_rounded,
                () {
                  if (_selectedQty > 1) {
                    setState(() => _selectedQty--);
                  }
                },
              ),
              GestureDetector(
                onTap: _promptDetailQuantity,
                behavior: HitTestBehavior.opaque,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 50),
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Text(
                    '$_selectedQty',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
              stepBtn(
                Icons.add_rounded,
                () {
                  final maxQuota = _product.availableQuota;
                  if (_selectedQty < CartProvider.maxQuantityPerItem &&
                      (maxQuota == null || _selectedQty < maxQuota)) {
                    setState(() => _selectedQty++);
                  }
                },
                filled: true,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    disabledBackgroundColor: AppColors.cardBorder,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                  onPressed: isSoldOut ? null : _goToCheckout,
                  child: isSoldOut
                      ? const Padding(
                          padding: EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            'Kuota Hari Ini Habis',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13.5,
                            ),
                          ),
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text(
                              'Checkout',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                                height: 1.15,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              AppCurrency.format(_product.price * _selectedQty),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 11.5,
                                height: 1.15,
                                color: Colors.white.withValues(alpha: 0.92),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
