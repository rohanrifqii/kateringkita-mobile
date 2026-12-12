import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_colors.dart';
import '../../core/app_currency.dart';
import '../../core/app_routes.dart';
import '../../core/app_text_styles.dart';
import '../../data/liked_store.dart';
import '../../models/cart_item.dart';
import '../../models/order_model.dart';
import '../../models/product_model.dart';
import '../../models/vendor_model.dart';
import '../../providers/cart_provider.dart';
import '../../providers/theme_provider.dart';
import '../../services/api_client.dart';
import '../../services/catalog_service.dart';
import '../../services/order_service.dart';
import '../../services/share_service.dart';
import '../../services/voucher_service.dart';
import '../../widgets/app_modal_dialog.dart';
import '../../widgets/cart_actions.dart';
import '../../widgets/review_order_sheet.dart';

class StoreProfileScreen extends StatefulWidget {
  final String? vendorName;

  const StoreProfileScreen({super.key, this.vendorName});

  @override
  State<StoreProfileScreen> createState() => _StoreProfileScreenState();
}

class _StoreProfileScreenState extends State<StoreProfileScreen> {
  late VendorProfile _vendor;
  bool _isStoreLiked = false;
  bool _isSearching = false;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  int _selectedTabIndex = 0; // 0: Menu, 1: Untukmu, 2: Penilaian, 3: Informasi
  String _selectedMenuCategory = 'Semua';
  String _selectedReviewFilter = 'Semua';
  final Set<String> _claimedPromoIds = {};
  String? _claimingPromoId;
  List<OrderModel> _reviewableOrders = const [];
  bool _isCheckingReviewable = false;
  bool _initialized = false;
  bool _isLoading = true;
  String? _errorMessage;
  String _requestedName = '';
  String? _requestedSlug;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;

    final args = ModalRoute.of(context)?.settings.arguments;
    String? slug;
    String name = '';
    if (args is VendorProfile) {
      _vendor = args;
      _isStoreLiked =
          args.isFavorite || LikedStore.isMerchantLiked(args.merchantId);
      _claimedPromoIds
        ..clear()
        ..addAll(args.promos.where((p) => p.claimed).map((p) => p.id));
      _isLoading = false;
      return;
    } else if (args is Map) {
      name = (args['name'] ?? '').toString();
      slug = args['slug']?.toString();
    } else if (args is String && args.trim().isNotEmpty) {
      name = args.trim();
    } else if (widget.vendorName != null &&
        widget.vendorName!.trim().isNotEmpty) {
      name = widget.vendorName!.trim();
    }

    _requestedName = name;
    _requestedSlug = slug;
    _vendor = VendorProfile.empty(name: name);
    _loadLiveStore(name: name, slug: slug);
  }

  Future<void> _loadLiveStore({String? name, String? slug}) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      var resolvedSlug = slug?.trim();
      if ((resolvedSlug == null || resolvedSlug.isEmpty) &&
          name != null &&
          name.trim().isNotEmpty) {
        resolvedSlug = await CatalogService.resolveSlugForVendorName(name);
      }
      if (resolvedSlug == null || resolvedSlug.isEmpty) {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _errorMessage = 'Dapur tidak ditemukan.';
        });
        return;
      }
      final live = await CatalogService.fetchStoreProfileBySlug(resolvedSlug);
      if (!mounted) return;
      setState(() {
        if (live != null) {
          _vendor = live;
          _isStoreLiked =
              live.isFavorite || LikedStore.isMerchantLiked(live.merchantId);
          _claimedPromoIds
            ..clear()
            ..addAll(live.promos.where((p) => p.claimed).map((p) => p.id));
        } else {
          _errorMessage = 'Profil toko tidak ditemukan di server.';
        }
        _isLoading = false;
      });
      if (live != null) {
        _loadReviewableOrders();
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = e.message;
      });
    }
  }

  Future<void> _loadReviewableOrders() async {
    if (!mounted) return;
    setState(() => _isCheckingReviewable = true);
    final list = await OrderService.fetchReviewableOrdersForMerchant(
      merchantId: _vendor.merchantId,
      merchantName: _vendor.name,
    );
    if (!mounted) return;
    setState(() {
      _reviewableOrders = list;
      _isCheckingReviewable = false;
    });
  }

  Future<void> _handleWriteReview() async {
    if (_reviewableOrders.isNotEmpty) {
      final submitted = await ReviewOrderSheet.show(
        context,
        order: _reviewableOrders.first,
      );
      if (submitted && mounted) {
        await _loadLiveStore(name: _requestedName, slug: _requestedSlug);
      }
      return;
    }

    final loggedIn = await ApiClient.hasBackendToken();
    if (!mounted) return;

    if (!loggedIn) {
      AppModalDialog.show(
        context: context,
        type: AppModalType.question,
        title: 'Masuk untuk Memberi Nilai',
        message:
            'Silakan login dan selesaikan pesanan terlebih dahulu untuk memberi ulasan pada dapur ${_vendor.name}.',
        primaryButtonText: 'Masuk Sekarang',
        secondaryButtonText: 'Tutup',
        onPrimaryPressed: () {
          Navigator.pop(context);
          Navigator.pushNamed(context, AppRoutes.login);
        },
        onSecondaryPressed: () => Navigator.pop(context),
      );
      return;
    }

    AppModalDialog.show(
      context: context,
      type: AppModalType.question,
      title: 'Belum Ada Pesanan Selesai',
      message:
          'Penilaian hanya dapat diberikan setelah kamu memesan dan menyelesaikan pesanan dari ${_vendor.name}.',
      primaryButtonText: 'Lihat Pesanan Saya',
      secondaryButtonText: 'Tutup',
      onPrimaryPressed: () {
        Navigator.pop(context);
        Navigator.pushNamedAndRemoveUntil(
          context,
          AppRoutes.mainNav,
          (r) => false,
          arguments: 1,
        );
      },
      onSecondaryPressed: () => Navigator.pop(context),
    );
  }

  Widget _buildStoreImage(
    String path, {
    double? width,
    double? height,
    Widget? fallback,
  }) {
    final placeholder = fallback ??
        Container(
          width: width,
          height: height,
          color: AppColors.secondaryBg,
          child: Icon(Icons.storefront_rounded, color: AppColors.textMuted),
        );
    if (path.trim().isEmpty) return placeholder;
    if (path.startsWith('http')) {
      return Image.network(
        path,
        width: width,
        height: height,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => placeholder,
      );
    }
    return Image.asset(
      path,
      width: width,
      height: height,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => placeholder,
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _showToast(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(
                isError ? Icons.error_outline_rounded : Icons.check_circle_rounded,
                color: Colors.white,
                size: 18,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor: isError ? AppColors.danger : AppColors.primary,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      );
  }

  Future<void> _toggleStoreFavorite() async {
    final merchantId = _vendor.merchantId;
    if (merchantId == null || merchantId <= 0) {
      _showToast('Data dapur belum siap disimpan.', isError: true);
      return;
    }
    try {
      final nowLiked = await LikedStore.toggleMerchantLike(
        merchantId,
        preview: FavoriteMerchantDto.fromVendorProfile(_vendor),
      );
      if (!mounted) return;
      setState(() {
        _isStoreLiked = nowLiked;
        _vendor = _vendor.copyWith(isFavorite: nowLiked);
      });
      _showToast(
        nowLiked
            ? '${_vendor.name} disimpan ke Dapur Favorit'
            : '${_vendor.name} dihapus dari Dapur Favorit',
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 401) {
        AppModalDialog.show(
          context: context,
          type: AppModalType.question,
          title: 'Masuk untuk Menyimpan Dapur',
          message:
              'Login terlebih dahulu agar ${_vendor.name} tersimpan ke daftar Dapur Favorit akunmu.',
          primaryButtonText: 'Masuk Sekarang',
          secondaryButtonText: 'Tutup',
          onPrimaryPressed: () {
            Navigator.pop(context);
            Navigator.pushNamed(context, AppRoutes.login);
          },
          onSecondaryPressed: () => Navigator.pop(context),
        );
      } else {
        _showToast(e.message, isError: true);
      }
    }
  }

  Future<void> _claimVendorVoucher(VendorPromo promo) async {
    if (promo.soldOut) {
      _showToast('Kuota voucher ${promo.code} sudah habis.', isError: true);
      return;
    }
    if (_claimedPromoIds.contains(promo.id)) {
      _showToast(
        'Voucher ${promo.code} sudah diklaim. Pilih voucher ini saat Checkout!',
      );
      return;
    }
    if (promo.voucherId == null) {
      _showToast('Voucher tidak valid di server.', isError: true);
      return;
    }
    if (_claimingPromoId != null) return;

    setState(() => _claimingPromoId = promo.id);
    try {
      final claimed = await VoucherService.claimVoucher(promo.voucherId!);
      if (!mounted) return;
      setState(() {
        _claimedPromoIds.add(promo.id);
        _claimingPromoId = null;
        _vendor = _vendor.copyWith(
          promos: _vendor.promos
              .map((p) => p.id == promo.id ? claimed : p)
              .toList(),
        );
      });
      _showToast(
        'Voucher ${promo.code} diklaim (${promo.benefitLabel})! Pakai di halaman Checkout.',
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _claimingPromoId = null);
      if (e.statusCode == 401) {
        AppModalDialog.show(
          context: context,
          type: AppModalType.question,
          title: 'Masuk untuk Klaim Voucher',
          message:
              'Login terlebih dahulu untuk mengklaim voucher ${promo.code} (${promo.benefitLabel}).',
          primaryButtonText: 'Masuk Sekarang',
          secondaryButtonText: 'Tutup',
          onPrimaryPressed: () {
            Navigator.pop(context);
            Navigator.pushNamed(context, AppRoutes.login);
          },
          onSecondaryPressed: () => Navigator.pop(context),
        );
      } else {
        _showToast(e.message, isError: true);
      }
    }
  }

  Future<void> _contactVendorWhatsApp() async {
    var wa = CatalogService.normalizeWaNumber(_vendor.whatsapp);
    if (wa.isEmpty) {
      wa = await OrderService.findMerchantWhatsapp(
        merchantId: _vendor.merchantId,
        merchantName: _vendor.name,
      );
      if (wa.isNotEmpty && mounted) {
        setState(() => _vendor = _vendor.copyWith(whatsapp: wa));
      }
    }

    if (wa.isNotEmpty) {
      final text = Uri.encodeComponent(
        'Halo ${_vendor.name}, saya pengguna aplikasi KateringKita ingin bertanya mengenai pemesanan menu katering/danusan.',
      );
      final url = Uri.parse('https://wa.me/$wa?text=$text');
      final launched = await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        _showToast('Nomor WhatsApp Dapur: +$wa');
      }
      return;
    }

    String csWa = '';
    try {
      final settings = await CatalogService.fetchSettings();
      csWa = CatalogService.normalizeWaNumber(settings.csWhatsapp);
    } catch (_) {}

    if (!mounted) return;
    AppModalDialog.show(
      context: context,
      type: AppModalType.question,
      title: 'WhatsApp Dapur ${_vendor.name}',
      message:
          'Demi privasi mitra, nomor WhatsApp langsung pemilik dapur hanya terbuka setelah kamu membuat pesanan (tersedia di Detail Pesanan).${csWa.isNotEmpty ? "\n\nJika butuh bantuan sebelum memesan, hubungi CS KateringKita." : ""}',
      primaryButtonText:
          csWa.isNotEmpty ? 'Hubungi CS KateringKita' : 'Lihat Pesanan',
      secondaryButtonText: 'Tutup',
      onPrimaryPressed: () async {
        Navigator.pop(context);
        if (csWa.isNotEmpty) {
          final text = Uri.encodeComponent(
            'Halo Admin KateringKita, saya ingin bertanya tentang dapur ${_vendor.name}.',
          );
          await launchUrl(
            Uri.parse('https://wa.me/$csWa?text=$text'),
            mode: LaunchMode.externalApplication,
          );
        } else {
          Navigator.pushNamedAndRemoveUntil(
            context,
            AppRoutes.mainNav,
            (r) => false,
            arguments: 1,
          );
        }
      },
      onSecondaryPressed: () => Navigator.pop(context),
    );
  }

  // ==================== KERANJANG ====================

  /// Tambah 1 porsi ke keranjang (aturan 1 keranjang = 1 dapur ada di CartActions).
  Future<void> _addToCart(ProductModel menu) async {
    final cart = context.read<CartProvider>();
    final wasOtherVendor = cart.belongsToOtherVendor(menu.vendor);
    final ok = await CartActions.addProduct(context, menu);
    if (ok && wasOtherVendor) {
      _showToast('Keranjang diganti. ${menu.name} ditambahkan.');
    }
  }

  void _goToCheckout(CartProvider cart) {
    if (cart.isEmpty) return;
    Navigator.pushNamed(
      context,
      AppRoutes.checkout,
      arguments: CheckoutRequest(
        items: cart.items.map((i) => i.copy()).toList(),
        fromCart: true,
      ),
    );
  }

  /// Tombol "+" (jika belum ada di keranjang) atau stepper "- [angka] +".
  /// Ketuk kotak angka untuk mengetik jumlah besar secara langsung (mis. 500 porsi).
  Widget _buildQtyControl(ProductModel menu, {bool overPhoto = false}) {
    final cart = context.watch<CartProvider>();
    // Hanya hitung qty jika keranjang milik dapur ini.
    final qty = cart.belongsToOtherVendor(menu.vendor)
        ? 0
        : cart.quantityOf(menu.id);

    Widget roundBtn(
      IconData icon,
      VoidCallback onTap, {
      VoidCallback? onLongPress,
      bool filled = true,
    }) {
      return GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: filled ? AppColors.primary : AppColors.surface,
            borderRadius: BorderRadius.circular(overPhoto ? 16 : 9),
            border: filled
                ? null
                : Border.all(color: AppColors.primary, width: 1.3),
          ),
          child: Icon(
            icon,
            size: 19,
            color: filled ? Colors.white : AppColors.primary,
          ),
        ),
      );
    }

    if (qty == 0) {
      return roundBtn(
        Icons.add_rounded,
        () => _addToCart(menu),
        onLongPress: () => CartActions.promptAndSetCartQuantity(context, menu),
      );
    }

    return Container(
      padding: overPhoto
          ? const EdgeInsets.symmetric(horizontal: 3, vertical: 3)
          : EdgeInsets.zero,
      decoration: overPhoto
          ? BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.2),
                  blurRadius: 6,
                ),
              ],
            )
          : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          roundBtn(
            qty == 1 ? Icons.delete_outline_rounded : Icons.remove_rounded,
            () => cart.decrement(menu.id),
            filled: false,
          ),
          GestureDetector(
            onTap: () => CartActions.promptAndSetCartQuantity(context, menu),
            behavior: HitTestBehavior.opaque,
            child: Container(
              constraints: const BoxConstraints(minWidth: 38),
              margin: const EdgeInsets.symmetric(horizontal: 4),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
              decoration: BoxDecoration(
                color: AppColors.primarySoft,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                '$qty',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ),
          roundBtn(
            Icons.add_rounded,
            () => _addToCart(menu),
            onLongPress: () =>
                CartActions.promptAndSetCartQuantity(context, menu),
          ),
        ],
      ),
    );
  }

  List<ProductModel> get _filteredMenus {
    var list = _vendor.menus;
    if (_searchQuery.trim().isNotEmpty) {
      final q = _searchQuery.trim().toLowerCase();
      list = list
          .where((m) =>
              m.name.toLowerCase().contains(q) ||
              m.description.toLowerCase().contains(q))
          .toList();
    }
    if (_selectedMenuCategory == 'Terlaris') {
      return list
          .where((m) =>
              (m.badgeText ?? '').toLowerCase().contains('terlaris') ||
              m.rating >= 4.8)
          .toList();
    } else if (_selectedMenuCategory == 'Paket & Katering') {
      return list.where((m) => m.category == 'katering').toList();
    } else if (_selectedMenuCategory == 'Danusan & Snack') {
      return list
          .where((m) => m.category == 'danusan' || m.category == 'manis')
          .toList();
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.watch<ThemeProvider>().isDarkMode;
    AppColors.isDarkMode = isDark;
    if (_isLoading) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(title: Text(_vendor.name)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (_errorMessage != null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(title: Text(_vendor.name)),
        body: Center(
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
                  onPressed: () => _loadLiveStore(
                    name: _requestedName,
                    slug: _requestedSlug,
                  ),
                  child: const Text('Coba Lagi'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final cart = context.watch<CartProvider>();
    // Bar keranjang hanya muncul jika ada isi keranjang dari dapur ini.
    final showCartBar = !cart.isEmpty && cart.vendorName == _vendor.name;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: CustomScrollView(
        slivers: [
          // 1. Hero Cover + Overlapping Store Card (Gabungan GrabFood, GoFood, & ShopeeFood)
          SliverToBoxAdapter(
            child: _buildStoreHeroAndHeaderCard(isDark),
          ),

          // 2. Baris Promo & Voucher Dapur (Seperti ShopeeFood & GoFood)
          SliverToBoxAdapter(
            child: _buildPromoVouchersRow(isDark),
          ),

          // 3. Tab Bar Navigasi: Menu | Untukmu | Penilaian | Informasi (Seperti ShopeeFood)
          SliverToBoxAdapter(
            child: _buildNavigationTabs(isDark),
          ),

          // 4. Isi Konten Berdasarkan Tab Aktif
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.only(bottom: showCartBar ? 24 : 32),
              child: _buildActiveTabContent(isDark),
            ),
          ),
        ],
      ),
      bottomNavigationBar: showCartBar ? _buildCartBar(cart) : null,
    );
  }

  // ==================== 1. HERO & FLOATING STORE CARD ====================

  Widget _buildStoreHeroAndHeaderCard(bool isDark) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Background Banner Image
        Column(
          children: [
            SizedBox(
              height: 195,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _buildStoreImage(
                    _vendor.bannerImage,
                    fallback: Container(
                      color: AppColors.primary,
                    ),
                  ),
                  // Dark Gradient Overlay agar tombol atas terlihat jelas
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.65),
                          Colors.black.withValues(alpha: 0.25),
                          Colors.black.withValues(alpha: 0.55),
                        ],
                      ),
                    ),
                  ),
                  // Banner pengumuman kecil ala GrabFood
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 48,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.campaign_rounded,
                            color: Color(0xFFFBBF24),
                            size: 16,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Mitra Resmi Kampus UB • ${_vendor.serviceMode}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Ruang penampung bagian bawah kartu yang overlap
            const SizedBox(height: 122),
          ],
        ),

        // Top Floating Action Bar (Back, Search, Chat, Favorite, Share)
        SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                _buildCircleTopButton(
                  icon: Icons.arrow_back_rounded,
                  onTap: () => Navigator.pop(context),
                ),
                const Spacer(),
                _buildCircleTopButton(
                  icon: _isSearching
                      ? Icons.close_rounded
                      : Icons.search_rounded,
                  onTap: () {
                    setState(() {
                      _isSearching = !_isSearching;
                      if (!_isSearching) {
                        _searchController.clear();
                        _searchQuery = '';
                      } else {
                        _selectedTabIndex = 0;
                      }
                    });
                  },
                ),
                const SizedBox(width: 8),
                // Chat Dapur (WhatsApp) dipindah ke header, bukan di bawah.
                _buildCircleTopButton(
                  icon: Icons.chat_bubble_outline_rounded,
                  iconColor: const Color(0xFF16A34A),
                  onTap: _contactVendorWhatsApp,
                ),
                const SizedBox(width: 8),
                _buildCircleTopButton(
                  icon: _isStoreLiked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  iconColor:
                      _isStoreLiked ? AppColors.danger : AppColors.textPrimary,
                  onTap: _toggleStoreFavorite,
                ),
                const SizedBox(width: 8),
                _buildCircleTopButton(
                  icon: Icons.share_outlined,
                  onTap: () {
                    final slugPath = _vendor.slug.isNotEmpty
                        ? 'https://ketringkita.edufin.app/toko/${_vendor.slug}'
                        : 'https://ketringkita.edufin.app';
                    ShareService.shareText(
                      context,
                      subject: _vendor.name,
                      text:
                          'Cek menu katering ${_vendor.name} (${_vendor.area}) di KateringKita! Rating: ${_vendor.totalReviews > 0 ? _vendor.rating.toStringAsFixed(1) : 'Baru'}\n$slugPath',
                    );
                  },
                ),
              ],
            ),
          ),
        ),

        // Overlapping Store Info Card (Gabungan GrabFood Mie Gacoan & GoFood McDonald's)
        Positioned(
          left: 16,
          right: 16,
          top: 155,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: AppColors.cardBorder.withValues(alpha: 0.8),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Baris Atas: Thumbnail Toko + Nama + Rating + Estimasi
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Foto/Logo Toko
                    ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: _buildStoreImage(
                        _vendor.logoImage,
                        width: 72,
                        height: 72,
                        fallback: Container(
                          width: 72,
                          height: 72,
                          color: AppColors.primarySoft,
                          child: const Icon(
                            Icons.storefront_rounded,
                            color: AppColors.primary,
                            size: 34,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Nama Toko + Badge Verified
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: Icon(
                                  Icons.verified_rounded,
                                  color: AppColors.primary,
                                  size: 17,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  _vendor.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.h3.copyWith(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _vendor.area,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 6),
                          // Baris Rating + Halal + Terverifikasi (Klik -> Tab Penilaian)
                          GestureDetector(
                            onTap: () {
                              setState(() => _selectedTabIndex = 2);
                            },
                            child: Row(
                              children: [
                                Icon(
                                  _vendor.totalReviews > 0
                                      ? Icons.star_rounded
                                      : Icons.star_outline_rounded,
                                  color: _vendor.totalReviews > 0
                                      ? const Color(0xFFF59E0B)
                                      : AppColors.textMuted,
                                  size: 17,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  _vendor.totalReviews > 0
                                      ? _vendor.rating.toStringAsFixed(1)
                                      : '0.0',
                                  style: AppTextStyles.bodySmall.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.textPrimary,
                                    fontSize: 12.5,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    '(${_vendor.reviewCountLabel} ulasan) • Halal • Terverifikasi',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyles.bodySmall.copyWith(
                                      color: AppColors.textSecondary,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 16,
                                  color: AppColors.textMuted,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          // Jam Operasional Dapur dari server MySQL
                          Row(
                            children: [
                              const Icon(
                                Icons.access_time_rounded,
                                size: 14,
                                color: AppColors.primary,
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(
                                  '${_vendor.openHours} • ${_vendor.serviceMode}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color: AppColors.textSecondary,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCircleTopButton({
    required IconData icon,
    Color? iconColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: AppColors.surface.withValues(alpha: 0.92),
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 6,
            ),
          ],
        ),
        child: Icon(
          icon,
          size: 19,
          color: iconColor ?? AppColors.textPrimary,
        ),
      ),
    );
  }

  // ==================== 2. PROMO VOUCHERS ROW ====================

  Widget _buildPromoVouchersRow(bool isDark) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_isSearching)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Container(
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.primary),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.search_rounded,
                    color: AppColors.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      autofocus: true,
                      onChanged: (v) => setState(() => _searchQuery = v),
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.textPrimary,
                        fontSize: 13,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Cari menu di ${_vendor.name}...',
                        hintStyle: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.textMuted,
                        ),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        isDense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: _vendor.promos.map((promo) {
              final isClaimed = promo.claimed || _claimedPromoIds.contains(promo.id);
              final isClaiming = _claimingPromoId == promo.id;
              final accentColor = promo.isFreeShipping
                  ? const Color(0xFF0D9488)
                  : AppColors.primary;
              final bgSoft = promo.isFreeShipping
                  ? (isDark
                      ? const Color(0xFF112E2B)
                      : const Color(0xFFF0FDFA))
                  : AppColors.primarySoft;

              return Padding(
                padding: const EdgeInsets.only(right: 10),
                child: GestureDetector(
                  onTap: () => _claimVendorVoucher(promo),
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 270),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: bgSoft,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: accentColor.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: accentColor.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            promo.isFreeShipping
                                ? Icons.local_shipping_rounded
                                : Icons.confirmation_number_rounded,
                            color: accentColor,
                            size: 16,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                promo.code,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: accentColor,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                promo.benefitLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.bodySmall.copyWith(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              Text(
                                promo.conditionLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.bodySmall.copyWith(
                                  fontSize: 10,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: promo.soldOut
                                ? AppColors.textMuted
                                : (isClaimed ? AppColors.surface : accentColor),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            promo.soldOut
                                ? 'Habis'
                                : (isClaiming
                                    ? '...'
                                    : (isClaimed ? '✓ Diklaim' : 'Klaim')),
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: promo.soldOut
                                  ? Colors.white
                                  : (isClaimed ? accentColor : Colors.white),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  // ==================== 3. NAVIGATION TABS ====================

  Widget _buildNavigationTabs(bool isDark) {
    final tabs = [
      'Menu (${_vendor.menus.length})',
      'Untukmu',
      'Penilaian (${_vendor.reviewCountLabel})',
      'Informasi',
    ];

    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(
          bottom: BorderSide(color: AppColors.cardBorder),
        ),
      ),
      child: Row(
        children: List.generate(tabs.length, (index) {
          final isSelected = _selectedTabIndex == index;
          return Expanded(
            child: InkWell(
              onTap: () => setState(() => _selectedTabIndex = index),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 13),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: isSelected
                          ? AppColors.primary
                          : Colors.transparent,
                      width: 2.5,
                    ),
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  tabs[index],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight:
                        isSelected ? FontWeight.w800 : FontWeight.w600,
                    color: isSelected
                        ? AppColors.primary
                        : AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  // ==================== 4. TAB CONTENTS ====================

  Widget _buildActiveTabContent(bool isDark) {
    switch (_selectedTabIndex) {
      case 0:
        return _buildMenuTab(isDark);
      case 1:
        return _buildForYouGridTab(isDark);
      case 2:
        return _buildReviewsTab(isDark);
      case 3:
        return _buildStoreInfoTab(isDark);
      default:
        return _buildMenuTab(isDark);
    }
  }

  /// TAB 0: Daftar Menu Lengkap (Gaya ShopeeFood & GoFood dengan tombol + dan harga coret)
  Widget _buildMenuTab(bool isDark) {
    final categories = [
      'Semua',
      'Terlaris',
      'Danusan & Snack',
      'Paket & Katering',
    ];
    final items = _filteredMenus;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Filter Kategori Menu di Toko Ini
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: categories.map((cat) {
                final isSelected = _selectedMenuCategory == cat;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: () => setState(() => _selectedMenuCategory = cat),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? AppColors.primarySoft
                            : AppColors.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: isSelected
                              ? AppColors.primary
                              : AppColors.cardBorder,
                        ),
                      ),
                      child: Text(
                        cat,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: isSelected
                              ? FontWeight.w800
                              : FontWeight.w600,
                          color: isSelected
                              ? AppColors.primary
                              : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 16),

          Text(
            '$_selectedMenuCategory (${items.length})',
            style: AppTextStyles.h3.copyWith(
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),

          if (items.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 36),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.restaurant_menu_rounded,
                    size: 40,
                    color: AppColors.textMuted,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Belum ada menu di kategori ini',
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: items.length,
              separatorBuilder: (context, index) =>
                  const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final menu = items[index];

                return GestureDetector(
                  onTap: () {
                    Navigator.pushNamed(
                      context,
                      AppRoutes.productDetail,
                      arguments: menu,
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: AppColors.cardBorder.withValues(alpha: 0.8),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.025),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Foto Menu dengan Badge Kuota / Kategori
                        Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: _buildStoreImage(
                                menu.image,
                                width: 92,
                                height: 92,
                                fallback: Container(
                                  width: 92,
                                  height: 92,
                                  color: AppColors.secondaryBg,
                                  child: Icon(
                                    Icons.fastfood_rounded,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              bottom: 0,
                              left: 0,
                              right: 0,
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 3),
                                decoration: BoxDecoration(
                                  color: menu.badgeType == 'quota'
                                      ? AppColors.success
                                      : AppColors.primary,
                                  borderRadius: const BorderRadius.vertical(
                                    bottom: Radius.circular(14),
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  menu.badgeText ?? 'Tersedia',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                menu.name.toUpperCase(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.h4.copyWith(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Row(
                                children: [
                                  Icon(
                                    menu.rating > 0
                                        ? Icons.star_rounded
                                        : Icons.star_outline_rounded,
                                    size: 13.5,
                                    color: menu.rating > 0
                                        ? const Color(0xFFF59E0B)
                                        : AppColors.textMuted,
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      menu.rating > 0
                                          ? '${menu.rating.toStringAsFixed(1)} (${menu.reviewCount} ulasan)'
                                          : 'Belum ada ulasan',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.bodySmall.copyWith(
                                        color: AppColors.textSecondary,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                menu.description,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: AppColors.textMuted,
                                  fontSize: 11,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Text(
                                    AppCurrency.format(menu.price),
                                    style: AppTextStyles.price.copyWith(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  // Tombol + / stepper
                                  _buildQtyControl(menu),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  /// TAB 1: Grid 2 Kolom "Untukmu" (Persis Referensi GrabFood Screenshot 2)
  Widget _buildForYouGridTab(bool isDark) {
    final items = _vendor.menus;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Untukmu di ${_vendor.name}',
            style: AppTextStyles.h3.copyWith(
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Rekomendasi menu paling sering dipesan mahasiswa minggu ini',
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textSecondary,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 14),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: items.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              childAspectRatio: 0.76,
              crossAxisSpacing: 14,
              mainAxisSpacing: 16,
            ),
            itemBuilder: (context, index) {
              final menu = items[index];
              return GestureDetector(
                onTap: () {
                  Navigator.pushNamed(
                    context,
                    AppRoutes.productDetail,
                    arguments: menu,
                  );
                },
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: AppColors.cardBorder.withValues(alpha: 0.7),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: ClipRRect(
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(17),
                                ),
                                child: _buildStoreImage(menu.image),
                              ),
                            ),
                            // Tombol + Bulat di Pojok Kanan Atas Foto (Persis GrabFood)
                            Positioned(
                              top: 8,
                              right: 8,
                              child: _buildQtyControl(menu, overPhoto: true),
                            ),
                            // Pita "Terlaris" di Bawah Foto (Persis GrabFood)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                color: isDark
                                    ? const Color(0xFF143823)
                                    : const Color(0xFFDCFCE7),
                                alignment: Alignment.center,
                                child: Text(
                                  'Terlaris',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w800,
                                    color: isDark
                                        ? const Color(0xFF4ADE80)
                                        : const Color(0xFF15803D),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              menu.name.toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.bodyMedium.copyWith(
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  AppCurrency.format(menu.price),
                                  style: AppTextStyles.price.copyWith(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Row(
                                  children: [
                                    const Icon(
                                      Icons.star_rounded,
                                      size: 14,
                                      color: AppColors.warning,
                                    ),
                                    const SizedBox(width: 2),
                                    Text(
                                      '${menu.rating}',
                                      style: AppTextStyles.bodySmall.copyWith(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildRatingStars(double rating, {double size = 16}) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(5, (index) {
        IconData icon;
        Color color;
        if (rating >= index + 1) {
          icon = Icons.star_rounded;
          color = const Color(0xFFF59E0B);
        } else if (rating >= index + 0.5) {
          icon = Icons.star_half_rounded;
          color = const Color(0xFFF59E0B);
        } else {
          icon = Icons.star_outline_rounded;
          color = AppColors.textMuted.withValues(alpha: 0.45);
        }
        return Icon(icon, color: color, size: size);
      }),
    );
  }

  /// TAB 2: Penilaian & Ulasan Pembeli (100% real data MySQL + tombol Beri Penilaian)
  Widget _buildReviewsTab(bool isDark) {
    final filters = [
      'Semua',
      '5 Bintang',
      '4 Bintang',
      '3 Bintang',
      '1-2 Bintang',
    ];

    final allReviews = _vendor.reviews;
    final total = allReviews.length;

    final filteredReviews = allReviews.where((rev) {
      final rounded = rev.rating.round();
      switch (_selectedReviewFilter) {
        case '5 Bintang':
          return rounded == 5;
        case '4 Bintang':
          return rounded == 4;
        case '3 Bintang':
          return rounded == 3;
        case '1-2 Bintang':
          return rounded <= 2;
        default:
          return true;
      }
    }).toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Kartu Ringkasan Skor Rating Dapur (bar 0 saat ulasan masih kosong)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Row(
              children: [
                Column(
                  children: [
                    Text(
                      _vendor.totalReviews > 0
                          ? _vendor.rating.toStringAsFixed(1)
                          : '0.0',
                      style: AppTextStyles.h1.copyWith(
                        fontSize: 36,
                        fontWeight: FontWeight.w900,
                        color: _vendor.totalReviews > 0
                            ? AppColors.primary
                            : AppColors.textMuted,
                      ),
                    ),
                    _buildRatingStars(_vendor.rating, size: 16),
                    const SizedBox(height: 4),
                    Text(
                      '${_vendor.reviewCountLabel} Penilaian',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 20),
                Container(
                  width: 1,
                  height: 78,
                  color: AppColors.cardBorder,
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    children: [
                      for (var star = 5; star >= 1; star--) ...[
                        () {
                          final count = allReviews
                              .where((r) => r.rating.round() == star)
                              .length;
                          final ratio = total == 0 ? 0.0 : count / total;
                          return _buildStarBar(star, ratio, count);
                        }(),
                        if (star > 1) const SizedBox(height: 5),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Kartu Aksi "Beri Penilaian" untuk pembeli
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _reviewableOrders.isNotEmpty
                  ? AppColors.primarySoft
                  : AppColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _reviewableOrders.isNotEmpty
                    ? AppColors.primary.withValues(alpha: 0.35)
                    : AppColors.cardBorder,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: _reviewableOrders.isNotEmpty
                        ? AppColors.primary.withValues(alpha: 0.14)
                        : AppColors.secondaryBg,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.rate_review_outlined,
                    size: 20,
                    color: _reviewableOrders.isNotEmpty
                        ? AppColors.primary
                        : AppColors.textSecondary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _reviewableOrders.isNotEmpty
                            ? 'Pesanan Selesai Menunggu Ulasan'
                            : 'Bagikan Pengalamanmu',
                        style: AppTextStyles.h4.copyWith(fontSize: 13.5),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _reviewableOrders.isNotEmpty
                            ? 'Kamu punya ${_reviewableOrders.length} pesanan selesai di dapur ini.'
                            : 'Nilai menu setelah pesananmu berstatus Selesai.',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.textSecondary,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (_isCheckingReviewable)
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _reviewableOrders.isNotEmpty
                          ? AppColors.primary
                          : AppColors.surface,
                      foregroundColor: _reviewableOrders.isNotEmpty
                          ? Colors.white
                          : AppColors.primary,
                      elevation: 0,
                      side: _reviewableOrders.isNotEmpty
                          ? null
                          : const BorderSide(color: AppColors.primary),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onPressed: _handleWriteReview,
                    child: const Text(
                      'Beri Penilaian',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Filter Chips Ulasan
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: filters.map((f) {
                final selected = _selectedReviewFilter == f;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: GestureDetector(
                    onTap: () => setState(() => _selectedReviewFilter = f),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? AppColors.primarySoft
                            : AppColors.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: selected
                              ? AppColors.primary
                              : AppColors.cardBorder,
                        ),
                      ),
                      child: Text(
                        f,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight:
                              selected ? FontWeight.w800 : FontWeight.w600,
                          color: selected
                              ? AppColors.primary
                              : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 14),

          if (filteredReviews.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.star_border_rounded,
                    size: 42,
                    color: AppColors.textMuted,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    allReviews.isEmpty
                        ? 'Belum Ada Penilaian'
                        : 'Tidak Ada Ulasan untuk Filter Ini',
                    style: AppTextStyles.h4.copyWith(fontSize: 14.5),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    allReviews.isEmpty
                        ? 'Jadilah yang pertama memberi ulasan setelah menyelesaikan pesanan di dapur ini.'
                        : 'Coba pilih filter bintang lainnya.',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            )
          else
            ...filteredReviews.map((rev) {
              final initial = rev.userName.trim().isNotEmpty
                  ? rev.userName.trim()[0].toUpperCase()
                  : 'P';
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: AppColors.primarySoft,
                          child: Text(
                            initial,
                            style: const TextStyle(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                rev.userName,
                                style: AppTextStyles.bodyMedium.copyWith(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                rev.userRole,
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: AppColors.textMuted,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.star_rounded,
                                  color: Color(0xFFF59E0B),
                                  size: 15,
                                ),
                                const SizedBox(width: 2),
                                Text(
                                  rev.rating.toStringAsFixed(1),
                                  style: AppTextStyles.bodySmall.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              rev.date,
                              style: AppTextStyles.bodySmall.copyWith(
                                color: AppColors.textMuted,
                                fontSize: 10.5,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    if (rev.comment.trim().isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        rev.comment,
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontSize: 12.5,
                          height: 1.45,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.secondaryBg,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.restaurant_rounded,
                            size: 13,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Memesan: ${rev.orderedMenu}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyles.bodySmall.copyWith(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (rev.tags.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: rev.tags.map((tag) {
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.primarySoft,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.thumb_up_alt_outlined,
                                  size: 11,
                                  color: AppColors.primary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  tag,
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildStarBar(int star, double ratio, int count) {
    return Row(
      children: [
        Text(
          '$star',
          style: AppTextStyles.bodySmall.copyWith(
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(width: 2),
        const Icon(Icons.star_rounded, size: 12, color: Color(0xFFF59E0B)),
        const SizedBox(width: 8),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: ratio.clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: AppColors.secondaryBg,
              valueColor:
                  const AlwaysStoppedAnimation<Color>(Color(0xFFF59E0B)),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 22,
          child: Text(
            '$count',
            textAlign: TextAlign.end,
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textMuted,
              fontSize: 10.5,
            ),
          ),
        ),
      ],
    );
  }

  /// TAB 3: Informasi Operasional Dapur (Sinkron 100% dengan Web `Pengaturan Toko & Operasional Dapur`)
  Widget _buildStoreInfoTab(bool isDark) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Kartu Karakteristik Layanan Dapur (Sesuai Web Dashboard)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.layers_rounded,
                        color: AppColors.primary,
                        size: 18,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'KARAKTERISTIK LAYANAN DAPUR',
                            style: AppTextStyles.bodySmall.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                              color: AppColors.textMuted,
                              fontSize: 10.5,
                            ),
                          ),
                          Text(
                            _vendor.serviceMode,
                            style: AppTextStyles.h4.copyWith(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF143823)
                            : const Color(0xFFDCFCE7),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.circle,
                            size: 7,
                            color: isDark
                                ? const Color(0xFF4ADE80)
                                : const Color(0xFF15803D),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'Aktif',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: isDark
                                  ? const Color(0xFF4ADE80)
                                  : const Color(0xFF15803D),
                            ),
                          ),
                          const SizedBox(width: 3),
                          Icon(
                            Icons.check_rounded,
                            size: 12,
                            color: isDark
                                ? const Color(0xFF4ADE80)
                                : const Color(0xFF15803D),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  _vendor.serviceModeDesc,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textSecondary,
                    height: 1.45,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Kartu Detail Lokasi, Jam Buka & Kebijakan Holding 5 Menit
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Column(
              children: [
                _buildInfoRow(
                  icon: Icons.location_on_outlined,
                  title: 'Alamat / Lokasi Dapur di Kampus',
                  value: _vendor.fullAddress,
                ),
                Divider(height: 22, color: AppColors.cardBorder),
                _buildInfoRow(
                  icon: Icons.access_time_rounded,
                  title: 'Jam Operasional Dapur',
                  value: '${_vendor.openHours} (Buka Setiap Hari Kuliah)',
                ),
                Divider(height: 22, color: AppColors.cardBorder),
                _buildInfoRow(
                  icon: Icons.timer_outlined,
                  title: 'Kebijakan Penguncian Kuota (Lock)',
                  value:
                      'Holding Timer 5 Menit otomatis saat Checkout untuk mencegah pesanan dobel.',
                ),
                Divider(height: 22, color: AppColors.cardBorder),
                _buildInfoRow(
                  icon: Icons.verified_user_outlined,
                  title: 'Sertifikasi & Jaminan Higienis',
                  value:
                      '100% Halal • Bahan Segar Harian • Terverifikasi BEM/Kantin Kampus UB',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow({
    required IconData icon,
    required String title,
    required String value,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: AppColors.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textMuted,
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                value,
                style: AppTextStyles.bodyMedium.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ==================== BAR KERANJANG (muncul hanya jika ada isi) ====================

  Widget _buildCartBar(CartProvider cart) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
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
        child: Row(
          children: [
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _showCartSheet,
                child: Row(
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        const Icon(
                          Icons.shopping_basket_rounded,
                          color: AppColors.primary,
                          size: 32,
                        ),
                        Positioned(
                          right: -8,
                          top: -6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.danger,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: AppColors.surface,
                                width: 1.5,
                              ),
                            ),
                            child: Text(
                              '${cart.itemCount}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  AppCurrency.format(cart.totalPrice),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTextStyles.price.copyWith(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const Icon(
                                Icons.keyboard_arrow_up_rounded,
                                size: 18,
                                color: AppColors.primary,
                              ),
                            ],
                          ),
                          Text(
                            '${cart.items.length} menu • ${cart.itemCount} porsi',
                            style: AppTextStyles.bodySmall.copyWith(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 26,
                  vertical: 14,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: () => _goToCheckout(cart),
              child: const Text(
                'Checkout',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Bottom sheet rincian keranjang: ubah jumlah, hapus menu, kosongkan, checkout.
  void _showCartSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return Consumer<CartProvider>(
          builder: (ctx, cart, _) {
            // Keranjang habis (mis. semua dihapus) -> tutup sheet otomatis.
            if (cart.isEmpty) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (sheetContext.mounted) Navigator.pop(sheetContext);
              });
              return const SizedBox(height: 120);
            }
            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.75,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.cardBorder,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 12, 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Keranjang Pesanan',
                                  style: AppTextStyles.h3.copyWith(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  _vendor.name,
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => cart.clear(),
                            icon: const Icon(
                              Icons.delete_sweep_outlined,
                              size: 18,
                              color: AppColors.danger,
                            ),
                            label: const Text(
                              'Kosongkan',
                              style: TextStyle(
                                color: AppColors.danger,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: AppColors.cardBorder),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                        itemCount: cart.items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 14),
                        itemBuilder: (_, index) {
                          final item = cart.items[index];
                          return Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: _buildStoreImage(
                                  item.product.image,
                                  width: 54,
                                  height: 54,
                                  fallback: Container(
                                    width: 54,
                                    height: 54,
                                    color: AppColors.secondaryBg,
                                    child: Icon(
                                      Icons.fastfood,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.product.name,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTextStyles.bodyMedium.copyWith(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      AppCurrency.format(item.subtotal),
                                      style: AppTextStyles.price.copyWith(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              _buildSheetStepper(cart, item),
                            ],
                          );
                        },
                      ),
                    ),
                    Divider(height: 1, color: AppColors.cardBorder),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Subtotal',
                                  style: AppTextStyles.bodySmall.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                                Text(
                                  AppCurrency.format(cart.totalPrice),
                                  style: AppTextStyles.price.copyWith(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 30,
                                vertical: 14,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: () {
                              Navigator.pop(sheetContext);
                              _goToCheckout(cart);
                            },
                            child: const Text(
                              'Checkout',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildSheetStepper(CartProvider cart, CartItem item) {
    Widget btn(IconData icon, VoidCallback onTap, {bool filled = false}) {
      return GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: filled ? AppColors.primary : AppColors.surface,
            borderRadius: BorderRadius.circular(9),
            border: filled
                ? null
                : Border.all(color: AppColors.primary, width: 1.3),
          ),
          child: Icon(
            icon,
            size: 18,
            color: filled ? Colors.white : AppColors.primary,
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        btn(
          item.quantity == 1
              ? Icons.delete_outline_rounded
              : Icons.remove_rounded,
          () => cart.decrement(item.id),
        ),
        GestureDetector(
          onTap: () =>
              CartActions.promptAndSetCartQuantity(context, item.product),
          behavior: HitTestBehavior.opaque,
          child: Container(
            constraints: const BoxConstraints(minWidth: 40),
            margin: const EdgeInsets.symmetric(horizontal: 5),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.35),
              ),
            ),
            child: Text(
              '${item.quantity}',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ),
        btn(Icons.add_rounded, () => cart.add(item.product), filled: true),
      ],
    );
  }
}