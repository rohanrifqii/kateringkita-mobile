import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_colors.dart';
import '../../data/auth_repository.dart';
import '../../data/onboarding_tour_store.dart';
import '../../data/token_store.dart';
import '../../providers/theme_provider.dart';
import '../../services/order_service.dart';
import '../../widgets/app_onboarding_tour.dart';
import '../../widgets/custom_bottom_navbar.dart';
import '../ai/ai_assistant_screen.dart';
import '../home/home_screen.dart';
import '../liked/liked_screen.dart';
import '../orders/orders_screen.dart';
import '../profile/profile_screen.dart';

class MainNavigationScreen extends StatefulWidget {
  final int initialIndex;
  final bool forceShowTour;

  const MainNavigationScreen({
    super.key,
    this.initialIndex = 0,
    this.forceShowTour = false,
  });

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  late int _currentIndex;
  bool _showTour = false;

  final GlobalKey _locationTourKey = GlobalKey();
  final GlobalKey _searchTourKey = GlobalKey();
  final GlobalKey _aiParamTourKey = GlobalKey();
  final GlobalKey _aiFocusTourKey = GlobalKey();
  final GlobalKey _ordersTabsTourKey = GlobalKey();
  final GlobalKey _navHomeTourKey = GlobalKey();
  final GlobalKey _navOrdersTourKey = GlobalKey();
  final GlobalKey _navAiTourKey = GlobalKey();
  final GlobalKey _navLikedTourKey = GlobalKey();
  final GlobalKey _navProfileTourKey = GlobalKey();

  late final List<TourStepData> _tourSteps;

  Future<void> _switchTabForTour(int index) async {
    if (!mounted || _currentIndex == index) return;
    setState(() => _currentIndex = index);
  }

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _tourSteps = [
      TourStepData(
        icon: Icons.explore_rounded,
        badge: 'PANDUAN SINGKAT',
        title: 'Selamat Datang di KateringKita!',
        description:
            'Yuk kenalan langsung dengan Beranda, Asisten AI (termasuk Paket Lintas Dapur), hingga alur Checkout sampai barang diterima.',
        onBeforeShow: () => _switchTabForTour(0),
      ),
      TourStepData(
        targetKey: _locationTourKey,
        icon: Icons.location_on_rounded,
        badge: 'Langkah 1 dari 8',
        title: 'Atur Titik Pengantaran',
        description:
            'Pilih titik temu kampus atau lokasi pengantaranmu agar kurir bisa mengantar pesanan tepat ke tempat tujuan.',
        highlightRadius: 12,
        highlightPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        isScrollableTarget: true,
        onBeforeShow: () => _switchTabForTour(0),
      ),
      TourStepData(
        targetKey: _searchTourKey,
        icon: Icons.search_rounded,
        badge: 'Langkah 2 dari 8',
        title: 'Cari Menu & Kategori',
        description:
            'Ketik menu atau dapur favorit, lalu gunakan filter kategori (Nasi Box, Ayam, Snack, Minuman) untuk belanja cepat.',
        highlightRadius: 16,
        isScrollableTarget: true,
        onBeforeShow: () => _switchTabForTour(0),
      ),
      TourStepData(
        targetKey: _aiParamTourKey,
        icon: Icons.tune_rounded,
        badge: 'Langkah 3 dari 8',
        title: 'Asisten AI: Atur Modal & Porsi',
        description:
            'Masukkan total modal dan target porsi (opsional). AI hanya merekomendasikan menu aktif dari dapur yang sedang buka.',
        highlightRadius: 14,
        highlightPadding: const EdgeInsets.all(6),
        isScrollableTarget: true,
        onBeforeShow: () => _switchTabForTour(2),
      ),
      TourStepData(
        targetKey: _aiFocusTourKey,
        icon: Icons.auto_awesome_rounded,
        badge: 'Langkah 4 dari 8',
        title: 'Profit Maksimal & Paket Lintas Dapur',
        description:
            'Pilih Profit Maksimal (1 menu paling untung) atau Variasi Menu (hingga 5 menu). Bila berasal dari beberapa dapur, gunakan Paket Lintas Dapur untuk atur porsi & checkout tiap dapur.',
        highlightRadius: 18,
        highlightPadding: const EdgeInsets.all(6),
        isScrollableTarget: true,
        onBeforeShow: () => _switchTabForTour(2),
        journeySteps: const [
          'Atur Modal',
          'Lintas Dapur',
          'Atur Porsi',
          'Checkout per Dapur',
        ],
      ),
      TourStepData(
        targetKey: _ordersTabsTourKey,
        icon: Icons.payments_rounded,
        badge: 'Langkah 5 dari 8',
        title: 'Alur Checkout, Bayar & Terima Barang',
        description:
            'Di halaman Checkout, cek porsi, titik pengantaran & voucher. Bayar via QRIS/VA (terverifikasi otomatis) atau COD, lalu pantau proses dapur hingga pesanan tiba.',
        highlightRadius: 14,
        highlightPadding: const EdgeInsets.all(6),
        onBeforeShow: () => _switchTabForTour(1),
        journeySteps: const [
          'Checkout & Voucher',
          'Bayar Otomatis',
          'Diproses Dapur',
          'Terima & Ulasan',
        ],
      ),
      TourStepData(
        targetKey: _navOrdersTourKey,
        icon: Icons.receipt_long_rounded,
        badge: 'Langkah 6 dari 8',
        title: 'Lacak, Terima & Beri Ulasan',
        description:
            'Pantau pesanan di tab Aktif, konfirmasi ketika makanan sudah kamu terima, lalu berikan penilaian bintang di tab Selesai.',
        highlightRadius: 22,
        highlightPadding: const EdgeInsets.all(4),
        onBeforeShow: () => _switchTabForTour(1),
      ),
      TourStepData(
        targetKey: _navLikedTourKey,
        icon: Icons.favorite_rounded,
        badge: 'Langkah 7 dari 8',
        title: 'Simpan Menu & Dapur Favorit',
        description:
            'Tandai menu dan dapur andalanmu dengan ikon hati supaya lebih cepat ditemukan dan dipesan ulang kapan saja.',
        highlightRadius: 22,
        highlightPadding: const EdgeInsets.all(4),
        onBeforeShow: () => _switchTabForTour(0),
      ),
      TourStepData(
        targetKey: _navProfileTourKey,
        icon: Icons.account_circle_rounded,
        badge: 'Langkah 8 dari 8',
        title: 'Kelola Profil & Ulangi Panduan',
        description:
            'Lengkapi bio, unggah foto profil, verifikasi email, atau ulangi panduan tur ini kapan saja lewat menu Panduan Aplikasi.',
        highlightRadius: 22,
        highlightPadding: const EdgeInsets.all(4),
        onBeforeShow: () => _switchTabForTour(0),
      ),
    ];

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkAndStartFirstTimeTour();
    });
  }

  Future<void> _checkAndStartFirstTimeTour() async {
    if (!mounted) return;
    if (widget.forceShowTour) {
      _startTourOnHomeTab();
      return;
    }

    String? email = AuthRepository.cachedSessionUser?.email;
    if (email == null || email.isEmpty) {
      try {
        email = await TokenStore.readSessionEmail();
      } catch (_) {}
    }

    final shouldStart = await OnboardingTourStore.shouldStartTour(email);
    if (!mounted || !shouldStart) return;
    _startTourOnHomeTab();
  }

  void _startTourOnHomeTab() {
    FocusScope.of(context).unfocus();
    if (_currentIndex != 0) {
      setState(() => _currentIndex = 0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _showTour = true);
      });
    } else {
      setState(() => _showTour = true);
    }
  }

  Future<void> _completeTour() async {
    if (!mounted) return;
    setState(() {
      _showTour = false;
      _currentIndex = 0;
    });
    String? email = AuthRepository.cachedSessionUser?.email;
    if (email == null || email.isEmpty) {
      try {
        email = await TokenStore.readSessionEmail();
      } catch (_) {}
    }
    await OnboardingTourStore.markCompleted(email);
  }

  void _onTabTapped(int index) {
    setState(() {
      _currentIndex = index;
    });
    if (index == 1) {
      OrderService.notifyOrdersChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    // Subscribe ke ThemeProvider agar seluruh halaman di IndexedStack ikut ter-rebuild
    // secara instan ketika mode Terang / Gelap diubah.
    final isDark = context.watch<ThemeProvider>().isDarkMode;
    AppColors.isDarkMode = isDark;
    final bool isKeyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    final List<Widget> screens = [
      HomeScreen(
        onTabChange: _onTabTapped,
        locationTourKey: _locationTourKey,
        searchTourKey: _searchTourKey,
        suppressPromoPopup: _showTour || widget.forceShowTour,
      ),
      OrdersScreen(tabsTourKey: _ordersTabsTourKey),
      AIAssistantScreen(
        parameterTourKey: _aiParamTourKey,
        focusTourKey: _aiFocusTourKey,
      ),
      LikedScreen(key: ValueKey('liked_$isDark')),
      ProfileScreen(onReplayTour: _startTourOnHomeTab),
    ];

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          // Current Tab Page
          IndexedStack(
            index: _currentIndex,
            children: screens,
          ),

          // Sembunyikan Bottom Navbar saat keyboard muncul (user sedang mengetik),
          // dan tampilkan kembali saat selesai mengetik / tekan enter.
          if (!isKeyboardOpen || _showTour)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: CustomBottomNavbar(
                currentIndex: _currentIndex,
                onTap: _onTabTapped,
                itemKeys: [
                  _navHomeTourKey,
                  _navOrdersTourKey,
                  _navAiTourKey,
                  _navLikedTourKey,
                  _navProfileTourKey,
                ],
              ),
            ),

          if (_showTour)
            Positioned.fill(
              child: AppOnboardingTourOverlay(
                steps: _tourSteps,
                onFinish: _completeTour,
                onSkip: _completeTour,
              ),
            ),
        ],
      ),
    );
  }
}
