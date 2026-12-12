import 'package:flutter/material.dart';

import '../../core/app_colors.dart';
import '../../core/app_currency.dart';
import '../../core/app_routes.dart';
import '../../core/app_text_styles.dart';
import '../../data/liked_store.dart';
import '../../models/product_model.dart';
import '../../models/vendor_model.dart';
import '../../services/api_client.dart';

class LikedScreen extends StatefulWidget {
  const LikedScreen({super.key});

  @override
  State<LikedScreen> createState() => _LikedScreenState();
}

class _LikedScreenState extends State<LikedScreen> {
  List<ProductModel> _backendFavorites = LikedStore.favoriteMenus;
  List<FavoriteMerchantDto> _favoriteMerchants = LikedStore.favoriteMerchants;
  int _selectedTab = 0; // 0: Menu Favorit, 1: Dapur Favorit
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _syncFavorites();
  }

  Future<void> _syncFavorites() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final results = await Future.wait([
        LikedStore.fetchFavoritesFromBackend(),
        LikedStore.fetchFavoriteMerchantsFromBackend(),
      ]);
      if (!mounted) return;
      setState(() {
        _backendFavorites = results[0] as List<ProductModel>;
        _favoriteMerchants = results[1] as List<FavoriteMerchantDto>;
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

  Widget _buildSquareImage(String path, IconData fallbackIcon) {
    final fallback = Container(
      width: 60,
      height: 60,
      color: AppColors.secondaryBg,
      child: Icon(
        fallbackIcon,
        color: AppColors.textMuted,
      ),
    );
    if (path.trim().isEmpty) return fallback;
    if (path.startsWith('http')) {
      return Image.network(
        path,
        width: 60,
        height: 60,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      );
    }
    return Image.asset(
      path,
      width: 60,
      height: 60,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => fallback,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: Listenable.merge([
            LikedStore.likedNotifier,
            LikedStore.likedMerchantNotifier,
          ]),
          builder: (context, _) {
            final likedMenuIds = LikedStore.likedNotifier.value;
            final likedMerchantIds = LikedStore.likedMerchantNotifier.value;

            final likedProducts = _backendFavorites
                .where((p) => likedMenuIds.contains(p.id))
                .toList();

            final merchantPool = _favoriteMerchants.isNotEmpty
                ? _favoriteMerchants
                : LikedStore.favoriteMerchants;
            final likedMerchants = merchantPool
                .where((m) => likedMerchantIds.contains(m.id))
                .toList();

            return RefreshIndicator(
              color: AppColors.primary,
              onRefresh: _syncFavorites,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Favorit',
                      style: AppTextStyles.h2.copyWith(fontSize: 24),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${likedProducts.length} Menu • ${likedMerchants.length} Dapur Favorit',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _buildSegmentBar(
                      menuCount: likedProducts.length,
                      merchantCount: likedMerchants.length,
                    ),
                    const SizedBox(height: 18),
                    if (_isLoading &&
                        likedProducts.isEmpty &&
                        likedMerchants.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 60),
                        child: Center(child: CircularProgressIndicator()),
                      )
                    else if (_errorMessage != null &&
                        likedProducts.isEmpty &&
                        likedMerchants.isEmpty)
                      _buildErrorState()
                    else if (_selectedTab == 0)
                      _buildMenusTab(likedProducts)
                    else
                      _buildMerchantsTab(likedMerchants),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildSegmentBar({
    required int menuCount,
    required int merchantCount,
  }) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.secondaryBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Row(
        children: [
          _buildSegmentPill(
            index: 0,
            icon: Icons.fastfood_rounded,
            label: 'Menu ($menuCount)',
          ),
          const SizedBox(width: 4),
          _buildSegmentPill(
            index: 1,
            icon: Icons.storefront_rounded,
            label: 'Dapur ($merchantCount)',
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentPill({
    required int index,
    required IconData icon,
    required String label,
  }) {
    final active = _selectedTab == index;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _selectedTab = index),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: active ? AppColors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: active ? Colors.white : AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: AppTextStyles.bodyMedium.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: active ? Colors.white : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 60),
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
              onPressed: _syncFavorites,
              child: const Text('Coba Lagi'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 60),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 70,
              height: 70,
              decoration: BoxDecoration(
                color: AppColors.dangerLight,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 32,
                color: AppColors.danger,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              style: AppTextStyles.h3.copyWith(fontSize: 16),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMenusTab(List<ProductModel> likedProducts) {
    if (likedProducts.isEmpty) {
      return _buildEmptyState(
        icon: Icons.favorite_border_rounded,
        title: 'Belum ada menu favorit',
        subtitle:
            'Tekan ikon hati pada menu makanan untuk menyimpannya ke database server.',
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: likedProducts.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final product = likedProducts[index];
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: AppColors.cardBorder.withValues(alpha: 0.8),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.02),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: _buildSquareImage(product.image, Icons.fastfood),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      style: AppTextStyles.h4.copyWith(fontSize: 14),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      product.vendor,
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      AppCurrency.format(product.price),
                      style: AppTextStyles.price.copyWith(fontSize: 14),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(
                  Icons.favorite_rounded,
                  color: AppColors.danger,
                  size: 22,
                ),
                onPressed: () async {
                  try {
                    await LikedStore.toggleLike(product.id);
                    if (!context.mounted) return;
                    setState(() {
                      _backendFavorites = _backendFavorites
                          .where((m) => m.id != product.id)
                          .toList();
                    });
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Dihapus dari favorit: ${product.name}'),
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
              ),
              const SizedBox(width: 4),
              GestureDetector(
                onTap: () {
                  Navigator.pushNamed(
                    context,
                    AppRoutes.productDetail,
                    arguments: product,
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    gradient: AppColors.primaryGradient,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.3),
                        blurRadius: 6,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: const Text(
                    'Pesan',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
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

  Widget _buildMerchantsTab(List<FavoriteMerchantDto> likedMerchants) {
    if (likedMerchants.isEmpty) {
      return _buildEmptyState(
        icon: Icons.storefront_outlined,
        title: 'Belum ada dapur favorit',
        subtitle:
            'Tekan ikon hati di halaman profil dapur untuk menyimpannya di sini.',
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: likedMerchants.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final merchant = likedMerchants[index];
        final ratingLabel = merchant.ratingCount > 0
            ? '${merchant.ratingAvg.toStringAsFixed(1)} (${merchant.ratingCount} ulasan)'
            : 'Baru';
        return InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () async {
            await Navigator.pushNamed(
              context,
              AppRoutes.storeProfile,
              arguments: {
                'name': merchant.businessName,
                'slug': merchant.slug,
              },
            );
            if (mounted) _syncFavorites();
          },
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: AppColors.cardBorder.withValues(alpha: 0.8),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.02),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: _buildSquareImage(
                    merchant.logoUrl.isNotEmpty
                        ? merchant.logoUrl
                        : merchant.coverUrl,
                    Icons.storefront_rounded,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              merchant.businessName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.h4.copyWith(fontSize: 14),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: merchant.isOpen
                                  ? AppColors.successLight
                                  : AppColors.secondaryBg,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              merchant.isOpen ? 'Buka' : 'Tutup',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: merchant.isOpen
                                    ? AppColors.successDark
                                    : AppColors.textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          const Icon(
                            Icons.star_rounded,
                            size: 13,
                            color: Color(0xFFF59E0B),
                          ),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              '$ratingLabel • ${merchant.area}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.bodySmall.copyWith(
                                color: AppColors.textSecondary,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${merchant.openHours} • ${merchant.merchantTypeName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.textMuted,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.favorite_rounded,
                    color: AppColors.danger,
                    size: 22,
                  ),
                  onPressed: () async {
                    try {
                      await LikedStore.toggleMerchantLike(merchant.id);
                      if (!context.mounted) return;
                      setState(() {
                        _favoriteMerchants = _favoriteMerchants
                            .where((m) => m.id != merchant.id)
                            .toList();
                      });
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Dihapus dari Dapur Favorit: ${merchant.businessName}',
                          ),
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
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
