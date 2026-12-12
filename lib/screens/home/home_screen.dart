import 'package:flutter/material.dart';

import '../../core/app_colors.dart';
import '../../core/app_routes.dart';
import '../../core/app_text_styles.dart';
import '../../data/auth_repository.dart';
import '../../data/onboarding_tour_store.dart';
import '../../data/settings_store.dart';
import '../../data/token_store.dart';
import '../../models/product_model.dart';
import '../../services/api_client.dart';
import '../../services/catalog_service.dart';
import '../../services/voucher_service.dart';
import '../../widgets/food_card.dart';
import '../../widgets/promo_popup_dialog.dart';
import '../orders/location_picker_screen.dart';

class HomeScreen extends StatefulWidget {
  final Function(int)? onTabChange;
  final GlobalKey? locationTourKey;
  final GlobalKey? searchTourKey;
  final GlobalKey? categoryTourKey;
  final bool suppressPromoPopup;

  const HomeScreen({
    super.key,
    this.onTabChange,
    this.locationTourKey,
    this.searchTourKey,
    this.categoryTourKey,
    this.suppressPromoPopup = false,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String? _selectedCategorySlug;
  String _meetingPoint = SettingsStore.defaultMeetingPoint;
  List<ProductModel> _products = const [];
  List<BannerDto> _banners = const [];
  List<CategoryDto> _categories = const [];
  bool _isLoading = true;
  String? _errorMessage;

  int _currentBannerIndex = 0;
  final PageController _bannerController = PageController();
  bool _popupChecked = false;
  int? _claimingBannerId;

  @override
  void initState() {
    super.initState();
    _loadMeetingPoint();
    _loadLiveCatalog();
  }

  Future<void> _loadLiveCatalog() async {
    if (mounted && _products.isEmpty) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final results = await Future.wait([
        CatalogService.fetchMenus(),
        CatalogService.fetchBanners(),
        CatalogService.fetchCategories(),
      ]);
      if (!mounted) return;
      final loadedCategories = results[2] as List<CategoryDto>;
      final stillValid = _selectedCategorySlug == null ||
          loadedCategories.any((c) => c.slug == _selectedCategorySlug);
      setState(() {
        _products = results[0] as List<ProductModel>;
        _banners = results[1] as List<BannerDto>;
        _categories = loadedCategories;
        if (!stillValid) _selectedCategorySlug = null;
        _isLoading = false;
        _errorMessage = null;
      });
      _maybeShowDailyPromoPopup();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = e.message;
      });
    }
  }

  Future<void> _maybeShowDailyPromoPopup() async {
    if (_popupChecked || widget.suppressPromoPopup || !mounted) return;
    _popupChecked = true;

    String? email = AuthRepository.cachedSessionUser?.email;
    if (email == null || email.isEmpty) {
      try {
        email = await TokenStore.readSessionEmail();
      } catch (_) {}
    }

    // Jangan tumpuk pop-up promo di atas tur panduan pengguna baru
    final tourPending = await OnboardingTourStore.shouldStartTour(email);
    if (!mounted || tourPending || widget.suppressPromoPopup) return;

    final popup = await CatalogService.fetchPopup();
    if (!mounted || popup == null || widget.suppressPromoPopup) return;

    final shouldShow = await PromoPopupStore.shouldShowToday(popup);
    if (!mounted || !shouldShow || widget.suppressPromoPopup) return;

    await PromoPopupStore.markShownToday(popup.id);
    if (!mounted || widget.suppressPromoPopup) return;
    await PromoPopupDialog.show(context, popup);
  }

  Future<void> _handleBannerPromoClaim(int index, BannerDto banner) async {
    final promo = banner.promo;
    if (promo == null || _claimingBannerId != null) return;
    if (promo.claimed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Voucher ${promo.code} sudah diklaim. Pasang saat Checkout!',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final voucherId = promo.voucherId;
    if (voucherId == null) return;

    setState(() => _claimingBannerId = banner.id);
    try {
      final claimed = await VoucherService.claimVoucher(voucherId);
      if (!mounted) return;
      setState(() {
        _claimingBannerId = null;
        if (index >= 0 && index < _banners.length) {
          final updated = List<BannerDto>.from(_banners);
          updated[index] = banner.copyWith(promo: claimed);
          _banners = updated;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Voucher ${claimed.code} (${claimed.benefitLabel}) berhasil diklaim! Gunakan di halaman Checkout.',
          ),
          backgroundColor: AppColors.success,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _claimingBannerId = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: AppColors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  void dispose() {
    _bannerController.dispose();
    super.dispose();
  }

  Future<void> _loadMeetingPoint() async {
    final point = await SettingsStore.loadMeetingPoint();
    if (!mounted) return;
    setState(() => _meetingPoint = point);
  }

  Future<void> _pickMeetingPoint() async {
    final (lat, lng) = await SettingsStore.loadMeetingCoordinates();
    if (!mounted) return;
    final result = await Navigator.push<DeliveryLocation>(
      context,
      MaterialPageRoute(
        builder: (context) => LocationPickerScreen(
          currentLocationName: _meetingPoint,
          initialLat: lat,
          initialLng: lng,
        ),
      ),
    );
    if (result != null) {
      await SettingsStore.saveMeetingPoint(
        result.name,
        fullAddress: result.fullAddress,
        latitude: result.latitude,
        longitude: result.longitude,
      );
      setState(() => _meetingPoint = result.name);
    }
  }

  String get _selectedCategoryLabel {
    if (_selectedCategorySlug == null) return 'Semua';
    for (final c in _categories) {
      if (c.slug == _selectedCategorySlug) return c.name;
    }
    return 'Semua';
  }

  IconData _iconForCategory(CategoryDto cat) {
    switch (cat.slug) {
      case 'nasi-box':
        return Icons.rice_bowl_rounded;
      case 'ayam':
        return Icons.lunch_dining_rounded;
      case 'martabak':
        return Icons.cake_rounded;
      case 'snack':
        return Icons.cookie_rounded;
      case 'minuman':
        return Icons.local_drink_rounded;
      case 'paket-acara':
        return Icons.inventory_2_rounded;
      case 'danusan':
        return Icons.volunteer_activism_rounded;
    }
    switch (cat.icon) {
      case 'bowl':
        return Icons.rice_bowl_rounded;
      case 'drumstick':
        return Icons.lunch_dining_rounded;
      case 'martabak':
        return Icons.cake_rounded;
      case 'cookie':
        return Icons.cookie_rounded;
      case 'cup':
        return Icons.local_drink_rounded;
      case 'package':
        return Icons.inventory_2_rounded;
      case 'heart':
        return Icons.volunteer_activism_rounded;
      default:
        return Icons.restaurant_menu_rounded;
    }
  }

  List<ProductModel> get _filteredProducts {
    final slug = _selectedCategorySlug;
    if (slug == null) return _products;
    return _products
        .where((p) => p.categorySlug.toLowerCase() == slug.toLowerCase())
        .toList();
  }

  void _showCategoryFilterSheet() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      backgroundColor: AppColors.surface,
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Pilih Kategori Menu',
                      style: AppTextStyles.h3.copyWith(fontSize: 18),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: 1 + _categories.length,
                    separatorBuilder: (context, index) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        final isSelected = _selectedCategorySlug == null;
                        return ListTile(
                          leading: Icon(
                            Icons.restaurant_menu_rounded,
                            color: isSelected
                                ? AppColors.primary
                                : AppColors.textSecondary,
                          ),
                          title: Text(
                            'Semua Menu',
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: isSelected
                                  ? AppColors.primary
                                  : AppColors.textPrimary,
                            ),
                          ),
                          trailing: isSelected
                              ? const Icon(Icons.check_circle_rounded,
                                  color: AppColors.primary)
                              : null,
                          onTap: () {
                            setState(() => _selectedCategorySlug = null);
                            Navigator.pop(context);
                          },
                        );
                      }

                      final cat = _categories[index - 1];
                      final isSelected = _selectedCategorySlug == cat.slug;
                      return ListTile(
                        leading: Icon(
                          _iconForCategory(cat),
                          color: isSelected
                              ? AppColors.primary
                              : AppColors.textSecondary,
                        ),
                        title: Text(
                          cat.name,
                          style: AppTextStyles.bodyMedium.copyWith(
                            fontWeight: isSelected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: isSelected
                                ? AppColors.primary
                                : AppColors.textPrimary,
                          ),
                        ),
                        trailing: isSelected
                            ? const Icon(Icons.check_circle_rounded,
                                color: AppColors.primary)
                            : null,
                        onTap: () {
                          setState(() => _selectedCategorySlug = cat.slug);
                          Navigator.pop(context);
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final products = _filteredProducts;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.primary,
          onRefresh: _loadLiveCatalog,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ---------------- TOP BAR (FIGMA) ----------------
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'KateringKita',
                          style: AppTextStyles.h2.copyWith(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        GestureDetector(
                          key: widget.locationTourKey,
                          onTap: _pickMeetingPoint,
                          child: Row(
                            children: [
                              const Icon(Icons.location_on, size: 14, color: AppColors.primary),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  '$_meetingPoint ▾',
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color: AppColors.textSecondary,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Notification icon with badge dot
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      Navigator.pushNamed(context, AppRoutes.notifications);
                    },
                    child: Stack(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            shape: BoxShape.circle,
                            border: Border.all(color: AppColors.cardBorder.withValues(alpha: 0.8)),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.04),
                                blurRadius: 8,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Icon(
                            Icons.notifications_outlined,
                            color: AppColors.textPrimary,
                            size: 22,
                          ),
                        ),
                        Positioned(
                          top: 10,
                          right: 12,
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              color: AppColors.danger,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // ---------------- SEARCH BAR (terpisah dari filter kategori) ----------------
              Container(
                key: widget.searchTourKey,
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.cardBorder),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.02),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Icon(Icons.search, color: AppColors.textMuted, size: 20),
                    const SizedBox(width: 12),
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          Navigator.pushNamed(context, AppRoutes.search);
                        },
                        child: Text(
                          'Cari menu, katering, atau dapur...',
                          style: AppTextStyles.bodyMedium.copyWith(
                            color: AppColors.textMuted,
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    // Tombol Kategori Tune Icon
                    GestureDetector(
                      onTap: _showCategoryFilterSheet,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: _selectedCategorySlug != null
                              ? AppColors.primarySoft
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          Icons.tune_rounded,
                          color: _selectedCategorySlug != null
                              ? AppColors.primary
                              : AppColors.textPrimary,
                          size: 18,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // ---------------- CATEGORY PILLS (LIVE SERVER) ----------------
              SingleChildScrollView(
                key: widget.categoryTourKey,
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _buildCategoryPill(
                      label: 'Semua',
                      isSelected: _selectedCategorySlug == null,
                      onTap: () => setState(() => _selectedCategorySlug = null),
                    ),
                    for (final cat in _categories)
                      _buildCategoryPill(
                        label: cat.name,
                        icon: _iconForCategory(cat),
                        isSelected: _selectedCategorySlug == cat.slug,
                        onTap: () {
                          setState(() {
                            if (_selectedCategorySlug == cat.slug) {
                              _selectedCategorySlug = null;
                            } else {
                              _selectedCategorySlug = cat.slug;
                            }
                          });
                        },
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // ---------------- PROMO BANNER CAROUSEL (LIVE MYSQL) ----------------
              if (_banners.isNotEmpty || _products.isNotEmpty) ...[
                Builder(
                  builder: (context) {
                    final bannerCount = _banners.isNotEmpty
                        ? _banners.length
                        : (_products.length > 3 ? 3 : _products.length);
                    return Column(
                      children: [
                        SizedBox(
                          width: double.infinity,
                          height: 172,
                          child: PageView.builder(
                            controller: _bannerController,
                            itemCount: bannerCount,
                            onPageChanged: (index) {
                              setState(() => _currentBannerIndex = index);
                            },
                            itemBuilder: (context, index) {
                              final liveBanner =
                                  _banners.isNotEmpty ? _banners[index] : null;
                              final menuBanner = _banners.isEmpty
                                  ? _products[index]
                                  : null;

                              final imagePath =
                                  liveBanner?.imageUrl ?? menuBanner!.image;
                              final tag = liveBanner != null
                                  ? (liveBanner.promoCode != null
                                      ? 'PROMO ${liveBanner.promoCode}'
                                      : 'BANNER RESMI')
                                  : (menuBanner!.badgeText ?? 'MENU TERSEDIA');
                              final title =
                                  liveBanner?.title ?? menuBanner!.name;
                              final subtitle = liveBanner != null
                                  ? (liveBanner.merchantName ??
                                      'KateringKita UB')
                                  : menuBanner!.vendor;
                              final isPromoBanner = liveBanner != null &&
                                  liveBanner.target == 'promo' &&
                                  liveBanner.promo != null;
                              final cta = isPromoBanner
                                  ? (liveBanner.promo!.claimed
                                      ? 'Sudah Diklaim ✓'
                                      : (_claimingBannerId == liveBanner.id
                                          ? 'Mengklaim...'
                                          : 'Klaim Promo →'))
                                  : (liveBanner?.merchantSlug != null
                                      ? 'Kunjungi Dapur →'
                                      : (menuBanner != null
                                          ? 'Pesan Sekarang →'
                                          : 'Lihat Menu →'));

                              return Container(
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 2),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(20),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black
                                          .withValues(alpha: 0.1),
                                      blurRadius: 16,
                                      offset: const Offset(0, 6),
                                    ),
                                  ],
                                ),
                                child: Stack(
                                  children: [
                                    Positioned.fill(
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(20),
                                        child: imagePath.startsWith('http')
                                            ? Image.network(
                                                imagePath,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, _, _) =>
                                                    Container(
                                                  color: AppColors.primary,
                                                ),
                                              )
                                            : Image.asset(
                                                imagePath,
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, _, _) =>
                                                    Container(
                                                  color: AppColors.primary,
                                                ),
                                              ),
                                      ),
                                    ),
                                    Positioned.fill(
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(20),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              begin: Alignment.centerLeft,
                                              end: Alignment.centerRight,
                                              colors: [
                                                const Color(0xFF1A130D)
                                                    .withValues(alpha: 0.92),
                                                const Color(0xFF1A130D)
                                                    .withValues(alpha: 0.65),
                                                Colors.transparent,
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                          18, 14, 18, 14),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 10, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: AppColors.primary,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              tag,
                                              style:
                                                  AppTextStyles.badge.copyWith(
                                                color: Colors.white,
                                                fontSize: 10,
                                                fontWeight: FontWeight.w800,
                                                letterSpacing: 0.5,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTextStyles.h2.copyWith(
                                              color: Colors.white,
                                              fontSize: 20,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            subtitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTextStyles.bodySmall
                                                .copyWith(
                                              color: const Color(0xFFFEF3C7),
                                              fontWeight: FontWeight.w500,
                                              fontSize: 12,
                                            ),
                                          ),
                                          const SizedBox(height: 12),
                                          GestureDetector(
                                            onTap: () {
                                              if (isPromoBanner) {
                                                _handleBannerPromoClaim(
                                                  index,
                                                  liveBanner,
                                                );
                                              } else if (liveBanner
                                                      ?.merchantSlug !=
                                                  null) {
                                                Navigator.pushNamed(
                                                  context,
                                                  AppRoutes.storeProfile,
                                                  arguments: {
                                                    'name': liveBanner
                                                            ?.merchantName ??
                                                        '',
                                                    'slug': liveBanner!
                                                        .merchantSlug,
                                                  },
                                                );
                                              } else if (menuBanner != null) {
                                                Navigator.pushNamed(
                                                  context,
                                                  AppRoutes.productDetail,
                                                  arguments: menuBanner,
                                                );
                                              } else if (liveBanner != null) {
                                                Navigator.pushNamed(
                                                  context,
                                                  AppRoutes.search,
                                                );
                                              }
                                            },
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 14,
                                                      vertical: 6),
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                borderRadius:
                                                    BorderRadius.circular(16),
                                              ),
                                              child: Text(
                                                cta,
                                                style: AppTextStyles.bodySmall
                                                    .copyWith(
                                                  color: AppColors.primary,
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 11,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: List.generate(bannerCount, (index) {
                            final isSelected = _currentBannerIndex == index;
                            return AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              margin: const EdgeInsets.symmetric(horizontal: 3),
                              width: isSelected ? 20 : 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? AppColors.primary
                                    : AppColors.cardBorder,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            );
                          }),
                        ),
                        const SizedBox(height: 18),
                      ],
                    );
                  },
                ),
              ],

              // ---------------- DAFTAR MENU HEADER ----------------
              Text(
                _selectedCategorySlug == null
                    ? 'Daftar Menu (${products.length})'
                    : '$_selectedCategoryLabel (${products.length})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.h3.copyWith(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 14),

              // ---------------- PRODUCT GRID (LIVE MYSQL) ----------------
              if (_isLoading && _products.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_errorMessage != null && _products.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Column(
                    children: [
                      Icon(Icons.cloud_off_rounded,
                          size: 48, color: AppColors.danger),
                      const SizedBox(height: 12),
                      Text(
                        _errorMessage!,
                        textAlign: TextAlign.center,
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: AppColors.danger,
                        ),
                      ),
                      const SizedBox(height: 10),
                      ElevatedButton(
                        onPressed: _loadLiveCatalog,
                        child: const Text('Muat Ulang'),
                      ),
                    ],
                  ),
                )
              else if (products.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Column(
                    children: [
                      Icon(Icons.search_off_rounded,
                          size: 48, color: AppColors.textMuted),
                      const SizedBox(height: 12),
                      Text(
                        _selectedCategorySlug == null
                            ? 'Belum ada menu tersedia saat ini'
                            : 'Tidak ada menu dalam kategori ini',
                        style: AppTextStyles.h4.copyWith(fontSize: 14),
                      ),
                      if (_selectedCategorySlug != null) ...[
                        const SizedBox(height: 6),
                        TextButton(
                          onPressed: () =>
                              setState(() => _selectedCategorySlug = null),
                          child: const Text('Tampilkan Semua Menu'),
                        ),
                      ],
                    ],
                  ),
                )
              else
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: products.length,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    childAspectRatio: 0.76,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 16,
                  ),
                  itemBuilder: (context, index) {
                    final product = products[index];
                    return FoodGridCard(
                      product: product,
                      onTap: () {
                        Navigator.pushNamed(
                          context,
                          AppRoutes.productDetail,
                          arguments: product,
                        );
                      },
                    );
                  },
                ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildCategoryPill({
    required String label,
    IconData? icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.primary : AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected ? AppColors.primary : AppColors.cardBorder,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 16,
                  color: isSelected ? Colors.white : AppColors.primary,
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: isSelected ? Colors.white : AppColors.textPrimary,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
