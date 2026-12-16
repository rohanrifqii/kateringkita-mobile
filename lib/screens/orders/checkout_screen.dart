// Halaman checkout buat ngecek ulang pesanan, isi data pemesan + titik antar,
// pilih metode bayar, terus lanjut ke halaman pembayaran.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../data/auth_repository.dart';
import '../../data/onboarding_tour_store.dart';
import '../../data/settings_store.dart';
import '../../data/token_store.dart';
import '../../core/app_colors.dart';
import '../../core/app_currency.dart';
import '../../core/app_routes.dart';
import '../../core/app_text_styles.dart';
import '../../models/cart_item.dart';
import '../../models/order_model.dart';
import '../../models/product_model.dart';
import '../../models/vendor_model.dart';
import '../../providers/cart_provider.dart';
import '../../services/api_client.dart';
import '../../services/catalog_service.dart';
import '../../services/map_service.dart';
import '../../services/order_service.dart';
import '../../services/voucher_service.dart';
import '../../widgets/app_modal_dialog.dart';
import '../../widgets/app_onboarding_tour.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/cart_actions.dart';
import '../../widgets/payment_method_tile.dart';
import '../../widgets/primary_button.dart';
import 'location_picker_screen.dart';

// Widget utama halaman Checkout, bisa terima 1 produk langsung atau banyak dari keranjang
class CheckoutScreen extends StatefulWidget {
  // Produk opsional kalo user langsung klik "Pesan" dari detail produk
  final ProductModel? product;
  final bool forceShowTour;

  const CheckoutScreen({
    super.key,
    this.product,
    this.forceShowTour = false,
  });

  // Bikin state buat ngatur isi halaman checkout
  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

// State yang nyimpen daftar menu, form pemesan, lokasi, timer, dan metode bayar
class _CheckoutScreenState extends State<CheckoutScreen> {
  // Biar lebar angka timer & harga seragam, gak geser-geser pas berubah
  static const List<FontFeature> _tabular = [FontFeature.tabularFigures()];

  // Daftar pilihan metode pembayaran yang ditampilin di layar
  static List<PaymentMethodOption> get _paymentOptions => [
    PaymentMethodOption(
      method: PaymentMethod.qris,
      code: 'QR',
      title: 'QRIS / Instant E-Wallet',
      subtitle: 'GoPay, OVO, ShopeePay, DANA, Mobile Banking',
      badge: 'Cepat',
      accent: AppColors.primaryDark,
      accentBg: AppColors.primarySoft,
    ),
    PaymentMethodOption(
      method: PaymentMethod.virtualAccount,
      code: 'VA',
      title: 'Transfer Virtual Account',
      subtitle: 'BCA, BNI, BRI',
      accent: AppColors.blue,
      accentBg: AppColors.blueLight,
    ),
    PaymentMethodOption(
      method: PaymentMethod.cod,
      code: 'COD',
      title: 'Tunai saat Pengambilan',
      subtitle: 'Bayar langsung di titik pengambilan',
      accent: const Color(0xFFD97706),
      accentBg: AppColors.warningLight,
    ),
  ];

  /// Daftar menu yang di-checkout (bisa lebih dari satu, selalu dari 1 dapur).
  List<CartItem> _lines = [];
  // Penanda order ini datang dari keranjang atau beli langsung
  bool _fromCart = false;
  // Biar data item gak ke-load berkali-kali pas didChangeDependencies kepanggil
  bool _itemsLoaded = false;

  // Hitung total semua porsi dari seluruh menu yang dipesan
  int get _totalQuantity => _lines.fold<int>(0, (s, l) => s + l.quantity);
  // Hitung total harga semua menu sebelum biaya lain-lain
  double get _subtotal => _lines.fold<double>(0, (s, l) => s + l.subtotal);
  // Ambil nama dapur/vendor dari item pertama (karena 1 order = 1 dapur)
  String get _vendorName => _lines.isEmpty ? '' : _lines.first.product.vendor;
  // Metode bayar yang lagi dipilih user, defaultnya QRIS
  PaymentMethod _selectedPayment = PaymentMethod.qris;

  // ValueNotifier: hanya teks timer yang rebuild tiap detik,
  // bukan seluruh layar (termasuk form).
  final ValueNotifier<int> _secondsLeft = ValueNotifier<int>(299); // 04:59
  // Timer buat ngitung mundur holding kuota porsi
  Timer? _timer;

  // Controller buat input teks data pemesan & catatan
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _locationController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();
  // Biaya layanan live dari GET /meta/settings (default 250 sesuai server produksi)
  double _serviceFee = 250;
  bool _isSubmitting = false;
  String _idempotencyKey = ApiClient.generateUuidV4();
  // State voucher diklaim & diskon terpasang dari server
  List<VendorPromo> _myVouchers = const [];
  List<VendorPromo> _selectedVouchers = [];
  double _voucherDiscount = 0;
  bool _isLoadingVouchers = false;

  int? get _merchantId =>
      _lines.isEmpty ? null : _lines.first.product.merchantId;

  String get _backendPaymentMethod => switch (_selectedPayment) {
        PaymentMethod.cod => 'cod',
        PaymentMethod.virtualAccount => 'va',
        PaymentMethod.qris => 'online',
      };
  // Controller buat gerakin peta mini di kartu lokasi
  final MapController _miniMapController = MapController();
  // Alamat lengkap dan koordinat titik antar yang dipilih (default dari SettingsStore)
  String _selectedLocationAddress =
      'Dinoyo, Jalan Mt Haryono Gang 5 No 273B, LOWOKWARU, KOTA MALANG, JAWA TIMUR';
  double _selectedLat = SettingsStore.defaultLat;
  double _selectedLng = SettingsStore.defaultLng;
  // Biar profil user & lokasi tersimpan cuma diambil sekali
  bool _userDataLoaded = false;

  // Tour kontekstual halaman Checkout (pembayaran sampai terima barang)
  final GlobalKey _timerAndItemsTourKey = GlobalKey();
  final GlobalKey _ordererTourKey = GlobalKey();
  final GlobalKey _paymentVoucherTourKey = GlobalKey();
  final GlobalKey _payButtonTourKey = GlobalKey();
  bool _showCheckoutTour = false;
  late final List<TourStepData> _checkoutTourSteps;

  // Jalan otomatis pas halaman checkout kebuka, langsung mulai timer
  @override
  void initState() {
    super.initState();
    _checkoutTourSteps = [
      TourStepData(
        targetKey: _timerAndItemsTourKey,
        icon: Icons.timer_outlined,
        badge: 'Langkah 1 dari 4',
        title: 'Kunci Kuota 5 Menit & Cek Porsi',
        description:
            'Porsimu dikunci sementara selama 5 menit. Kamu masih bisa ubah jumlah porsi (+/-) di sini sebelum bayar.',
        highlightRadius: 16,
        isScrollableTarget: true,
      ),
      TourStepData(
        targetKey: _ordererTourKey,
        icon: Icons.location_on_rounded,
        badge: 'Langkah 2 dari 4',
        title: 'Data Pemesan & Titik Pengantaran',
        description:
            'Pastikan nama, nomor WhatsApp aktif, titik temu peta, dan catatan khususmu (bila ada) sudah sesuai.',
        highlightRadius: 16,
        isScrollableTarget: true,
      ),
      TourStepData(
        targetKey: _paymentVoucherTourKey,
        icon: Icons.payments_outlined,
        badge: 'Langkah 3 dari 4',
        title: 'Metode Bayar & Pasang Voucher',
        description:
            'Pilih QRIS / Virtual Account (terverifikasi otomatis) atau COD. Jangan lupa pasang voucher yang sudah diklaim agar lebih hemat!',
        highlightRadius: 16,
        isScrollableTarget: true,
      ),
      TourStepData(
        targetKey: _payButtonTourKey,
        icon: Icons.local_shipping_rounded,
        badge: 'Langkah 4 dari 4',
        title: 'Dari Pembayaran Hingga Terima Barang',
        description:
            'Setelah membayar, pesanan otomatis diteruskan ke dapur. Pantau status di tab Pesanan dan tekan Selesai saat makanan sudah kamu terima.',
        highlightRadius: 16,
        highlightPadding: const EdgeInsets.all(4),
        journeySteps: const [
          'Bayar QRIS / VA / COD',
          'Verifikasi Otomatis',
          'Diproses Dapur',
          'Terima & Ulasan',
        ],
      ),
    ];
    _startTimer();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkAndStartCheckoutTour();
    });
  }

  Future<void> _checkAndStartCheckoutTour() async {
    if (!mounted) return;
    if (widget.forceShowTour) {
      FocusScope.of(context).unfocus();
      setState(() => _showCheckoutTour = true);
      return;
    }

    String? email = AuthRepository.cachedSessionUser?.email;
    if (email == null || email.isEmpty) {
      try {
        email = await TokenStore.readSessionEmail();
      } catch (_) {}
    }

    final shouldStart = await OnboardingTourStore.shouldStartCheckoutTour(email);
    if (!mounted || !shouldStart) return;
    FocusScope.of(context).unfocus();
    setState(() => _showCheckoutTour = true);
  }

  Future<void> _completeCheckoutTour() async {
    if (!mounted) return;
    setState(() => _showCheckoutTour = false);
    String? email = AuthRepository.cachedSessionUser?.email;
    if (email == null || email.isEmpty) {
      try {
        email = await TokenStore.readSessionEmail();
      } catch (_) {}
    }
    await OnboardingTourStore.markCheckoutTourCompleted(email);
  }

  // Kurangin sisa waktu 1 detik sekali, kalo udah 0 matiin timernya
  void _startTimer() {
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_secondsLeft.value > 0) {
        _secondsLeft.value--;
      } else {
        timer.cancel();
      }
    });
  }

  // Jalan setelah initState, dipake buat baca argumen kiriman route & load data user
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Ambil daftar pesanan sekali aja biar gak ketimpa pas widget rebuild
    if (!_itemsLoaded) {
      final args = ModalRoute.of(context)?.settings.arguments;
      // Cek format argumen: bisa CheckoutRequest (banyak item), ProductModel, atau fallback default
      if (args is CheckoutRequest) {
        _lines = args.items.map((i) => i.copy()).toList();
        _fromCart = args.fromCart;
      } else if (args is ProductModel) {
        _lines = [CartItem(product: args)];
      } else {
        _lines = [
          CartItem(product: widget.product ?? ProductModel.empty),
        ];
      }
      _itemsLoaded = true;
    }
    // Load nama, nomor HP, sama titik temu tersimpan sekali aja
    if (!_userDataLoaded) {
      _loadUserData();
      _userDataLoaded = true;
    }
  }

  // Ambil data user yang lagi login + titik antar terakhir + biaya layanan dari server
  Future<void> _loadUserData() async {
    dynamic user;
    try {
      const repo = AuthRepository();
      user = await repo.currentUser();
    } catch (_) {
      user = AuthRepository.cachedSessionUser;
    }

    String meeting = SettingsStore.defaultMeetingPoint;
    String savedAddress = '';
    double lat = SettingsStore.defaultLat;
    double lng = SettingsStore.defaultLng;
    try {
      meeting = await SettingsStore.loadMeetingPoint();
      savedAddress = await SettingsStore.loadMeetingAddress();
      final coords = await SettingsStore.loadMeetingCoordinates();
      lat = coords.$1;
      lng = coords.$2;
    } catch (_) {}

    double fetchedFee = _serviceFee;
    try {
      final settings = await CatalogService.fetchSettings();
      fetchedFee = settings.serviceFee;
    } catch (_) {}
    // Kalo user udah keburu keluar halaman pas data belum beres, batalin
    if (!mounted) return;
    // Kalo ada user login, auto-isi nama & HP dari MySQL
    if (user != null) {
      _nameController.text = user.fullName;
      _phoneController.text = user.phone;
    } else {
      _nameController.text = '';
      _phoneController.text = '';
    }
    // Update state alamat, koordinat, & biaya layanan
    setState(() {
      _locationController.text = meeting;
      _selectedLocationAddress = savedAddress;
      _selectedLat = lat;
      _selectedLng = lng;
      _serviceFee = fetchedFee;
    });
    // Muat daftar voucher yang diklaim user untuk toko/subtotal saat ini
    unawaited(_refreshVouchersAndDiscount());
    // Geser peta mini setelah frame selesai dirender biar controller udah siap
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        try {
          _miniMapController.move(LatLng(_selectedLat, _selectedLng), 15.8);
        } catch (_) {}
      }
    });
  }

  // Buka halaman pilih lokasi di peta, tunggu user milih titik pengantaran baru
  Future<void> _openLocationPicker() async {
    final result = await Navigator.push<DeliveryLocation>(
      context,
      MaterialPageRoute(
        builder: (context) => LocationPickerScreen(
          currentLocationName: _locationController.text.trim(),
          initialLat: _selectedLat,
          initialLng: _selectedLng,
        ),
      ),
    );

    // Kalo user jadi milih lokasi baru, update UI, geser peta mini, lalu simpan biar diingat
    if (result != null) {
      setState(() {
        _idempotencyKey = ApiClient.generateUuidV4();
        _locationController.text = result.name;
        _selectedLocationAddress = result.fullAddress;
        _selectedLat = result.latitude;
        _selectedLng = result.longitude;
      });
      // Coba geser kamera peta mini ke titik baru
      try {
        _miniMapController.move(LatLng(_selectedLat, _selectedLng), 15.8);
      } catch (_) {}
      // Simpan ke storage lokal biar checkout berikutnya gak usah pilih ulang
      await SettingsStore.saveMeetingPoint(
        result.name,
        fullAddress: result.fullAddress,
        latitude: result.latitude,
        longitude: result.longitude,
      );
      unawaited(_refreshVouchersAndDiscount());
    }
  }

  Future<void> _refreshVouchersAndDiscount() async {
    if (!mounted) return;
    setState(() => _isLoadingVouchers = true);
    try {
      final fetched = await VoucherService.fetchMyVouchers(
        merchantId: _merchantId,
        subtotal: _subtotal.round(),
        paymentMethod: _backendPaymentMethod,
      );
      if (!mounted) return;

      final byCode = {
        for (final v in fetched) v.code.toUpperCase(): v,
      };
      final stillValid = <VendorPromo>[];
      String? droppedReason;
      for (final selected in _selectedVouchers) {
        final refreshed = byCode[selected.code.toUpperCase()];
        if (refreshed != null && !refreshed.usable) {
          droppedReason ??=
              '${refreshed.code} dilepas: ${refreshed.reason ?? "tidak memenuhi syarat"}';
          continue;
        }
        if (selected.slot == 'platform' &&
            _backendPaymentMethod == 'cod') {
          droppedReason ??=
              '${selected.code} dilepas: Voucher platform hanya untuk pembayaran non-tunai.';
          continue;
        }
        stillValid.add(refreshed ?? selected);
      }

      setState(() {
        _myVouchers = fetched;
        _selectedVouchers = stillValid;
        _isLoadingVouchers = false;
      });

      if (droppedReason != null && mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(droppedReason),
              backgroundColor: AppColors.warning,
              behavior: SnackBarBehavior.floating,
            ),
          );
      }

      await _syncSelectedVoucherQuote();
    } catch (_) {
      if (mounted) setState(() => _isLoadingVouchers = false);
    }
  }

  Future<void> _syncSelectedVoucherQuote() async {
    if (!mounted) return;
    if (_selectedVouchers.isEmpty) {
      setState(() => _voucherDiscount = 0);
      return;
    }

    try {
      final quote = await OrderService.quoteOrder(
        items: _lines,
        locationName: _locationController.text.trim(),
        promoCodes: _selectedVouchers.map((v) => v.code).toList(),
      );
      if (!mounted) return;
      setState(() {
        _voucherDiscount = quote.discount;
        _serviceFee = quote.serviceFee;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _selectedVouchers = [];
        _voucherDiscount = 0;
      });
      AppToast.showError(context, e.message);
    } catch (_) {
      // Hitung estimasi lokal sementara bila quote belum siap
      double remaining = _subtotal;
      double disc = 0;
      for (final v in _selectedVouchers) {
        final d = v.estimateDiscount(remaining, _serviceFee);
        disc += d;
        if (v.type != 'free_service_fee') {
          remaining = math.max(0, remaining - d);
        }
      }
      if (mounted) setState(() => _voucherDiscount = disc);
    }
  }

  Future<void> _openVoucherPicker() async {
    FocusScope.of(context).unfocus();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _VoucherPickerSheet(
        myVouchers: _myVouchers,
        selectedVouchers: _selectedVouchers,
        paymentMethod: _backendPaymentMethod,
        subtotal: _subtotal,
        serviceFee: _serviceFee,
        onValidateManualCode: (code, currentSelection) async {
          final mergedCodes = <String>{
            ...currentSelection.map((v) => v.code),
            code.toUpperCase(),
          }.toList();
          return OrderService.quoteOrder(
            items: _lines,
            locationName: _locationController.text.trim(),
            promoCodes: mergedCodes,
          );
        },
        onApplySelection: (nextSelection, serverQuote) async {
          setState(() {
            _idempotencyKey = ApiClient.generateUuidV4();
            _selectedVouchers = nextSelection;
            if (serverQuote != null) {
              _voucherDiscount = serverQuote.discount;
              _serviceFee = serverQuote.serviceFee;
            }
          });
          if (serverQuote == null) {
            await _syncSelectedVoucherQuote();
          }
        },
      ),
    );
  }

  // Bersih-bersih timer, notifier, dan semua controller pas keluar halaman biar gak makan memori
  @override
  void dispose() {
    _timer?.cancel();
    _secondsLeft.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _locationController.dispose();
    _noteController.dispose();
    _miniMapController.dispose();
    super.dispose();
  }

  // Ubah sisa detik jadi teks format menit:detik (contoh: 04:59)
  String _formatTimer(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  // Format angka double jadi teks Rupiah
  String _price(double value) => AppCurrency.format(value);

  // Tampilin popup konfirmasi dulu; kalo user klik lanjut, kirim pesanan ke MySQL lalu arahkan ke pembayaran
  void _confirmOrder(double total) {
    if (_isSubmitting) return;
    AppModalDialog.showPaymentConfirmation(
      context,
      total: total,
      onConfirm: _submitOrderToBackend,
    );
  }

  Future<void> _submitOrderToBackend() async {
    if (_isSubmitting || !mounted) return;
    setState(() => _isSubmitting = true);
    final cart = context.read<CartProvider>();

    try {
      final createdOrder = await OrderService.submitOrder(
        items: _lines,
        paymentMethod: _selectedPayment,
        customerName: _nameController.text.trim(),
        customerPhone: _phoneController.text.trim(),
        locationName: _locationController.text.trim(),
        note: _noteController.text.trim(),
        promoCodes: _selectedVouchers.map((v) => v.code).toList(),
        idempotencyKey: _idempotencyKey,
      );
      if (!mounted) return;

      if (_fromCart) {
        cart.clear();
      }
      setState(() => _isSubmitting = false);

      if (_selectedPayment == PaymentMethod.cod) {
        _showCodSuccessDialog(createdOrder);
        return;
      }

      Navigator.pushReplacementNamed(
        context,
        AppRoutes.payment,
        arguments: {
          'order': createdOrder,
          'paymentMethod': _selectedPayment,
        },
      );
    } on ApiException catch (e) {
      _idempotencyKey = ApiClient.generateUuidV4();
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      AppToast.showError(context, e.message);
    }
  }

  void _showCodSuccessDialog(OrderModel order) {
    AppModalDialog.show(
      context: context,
      barrierDismissible: false,
      type: AppModalType.success,
      title: 'Pesanan Berhasil Dibuat!',
      message:
          'Pesanan tunai ke ${order.merchantName} sebesar ${AppCurrency.format(order.totalPrice)} sudah dicatat sistem. Silakan bayar saat pengambilan di ${order.pickupPointName}.',
      primaryButtonText: 'Lihat Pesanan',
      onPrimaryPressed: () {
        Navigator.pop(context);
        Navigator.pushNamedAndRemoveUntil(
          context,
          AppRoutes.mainNav,
          (r) => false,
          arguments: 1,
        );
      },
      secondaryButtonText: 'Kembali ke Beranda',
      onSecondaryPressed: () {
        Navigator.pop(context);
        Navigator.pushNamedAndRemoveUntil(
          context,
          AppRoutes.mainNav,
          (r) => false,
          arguments: 0,
        );
      },
    );
  }

  // Style kotak putih standar yang dipake ulang buat kartu-kartu di checkout
  BoxDecoration get _cardDecoration => BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorder.withValues(alpha: 0.8)),
      );

  // Bangun seluruh tampilan halaman Checkout
  @override
  Widget build(BuildContext context) {
    // Hitung subtotal, potongan voucher, biaya layanan dari server, & total akhir
    final subtotal = _subtotal;
    final discount = _voucherDiscount.clamp(0.0, subtotal + _serviceFee);
    final serviceFee = _serviceFee;
    final total = math.max(0.0, subtotal - discount + serviceFee);

    return Stack(
      children: [
        Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
              // Balik ke halaman sebelumnya
              onPressed: () => Navigator.pop(context),
            ),
            title: Text('Checkout', style: AppTextStyles.h3.copyWith(fontSize: 18)),
            actions: [
              IconButton(
                tooltip: 'Panduan Checkout',
                icon: const Icon(Icons.help_outline_rounded, size: 21),
                onPressed: () {
                  FocusScope.of(context).unfocus();
                  setState(() => _showCheckoutTour = true);
                },
              ),
            ],
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              // Tutup keyboard otomatis kalo user mulai nge-scroll
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  KeyedSubtree(
                    key: _timerAndItemsTourKey,
                    // Banner timer kunci porsi 5 menit
                    child: _buildTimerBanner(),
                  ),
                  const SizedBox(height: 16),
                  // Daftar menu yang mau dipesan
                  _buildItemsSection(),
                  const SizedBox(height: 22),
                  _sectionLabel('DATA PEMESAN'),
                  const SizedBox(height: 10),
                  // Form nama, WA, lokasi peta, dan catatan
                  _buildOrdererForm(),
                  const SizedBox(height: 22),
                  Column(
                    key: _paymentVoucherTourKey,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header metode bayar + daftar pilihan (QRIS, VA, COD)
                      _buildPaymentHeader(),
                      const SizedBox(height: 10),
                      for (final option in _paymentOptions)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: PaymentMethodTile(
                            option: option,
                            selected: _selectedPayment == option.method,
                            // Ganti metode bayar yang aktif pas kartu diklik
                            onTap: () {
                              setState(() {
                                _selectedPayment = option.method;
                                _idempotencyKey = ApiClient.generateUuidV4();
                              });
                              unawaited(_refreshVouchersAndDiscount());
                            },
                          ),
                        ),
                      const SizedBox(height: 12),
                      _sectionLabel('VOUCHER & PROMO'),
                      const SizedBox(height: 10),
                      _buildVoucherCard(),
                    ],
                  ),
                  const SizedBox(height: 16),
                  // Kartu ringkasan subtotal, diskon voucher, biaya layanan, & total harga
                  _buildSummaryCard(subtotal, discount, serviceFee, total),
                ],
              ),
            ),
          ),
          // bottomNavigationBar (bukan bottomSheet + padding manual) agar tinggi
          // area scroll otomatis menyesuaikan tinggi tombol di semua ukuran layar.
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              color: AppColors.background,
              border: Border(
                top: BorderSide(color: AppColors.cardBorder.withValues(alpha: 0.6)),
              ),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: KeyedSubtree(
                  key: _payButtonTourKey,
                  child: PrimaryButton(
                    text: _isSubmitting ? 'Memproses Pesanan...' : 'Proses Pembayaran',
                    isLoading: _isSubmitting,
                    // Klik tombol utama -> buka popup konfirmasi pembayaran
                    onPressed: _isSubmitting ? null : () => _confirmOrder(total),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_showCheckoutTour)
          Positioned.fill(
            child: AppOnboardingTourOverlay(
              steps: _checkoutTourSteps,
              onFinish: _completeCheckoutTour,
              onSkip: _completeCheckoutTour,
              finalButtonLabel: 'Siap Bayar!',
            ),
          ),
      ],
    );
  }

  // ---------- Sections ----------

  // Label judul kecil buat tiap seksi form
  Widget _sectionLabel(String text) {
    return Text(
      text,
      style: AppTextStyles.bodySmall.copyWith(
        color: AppColors.textSecondary,
        fontWeight: FontWeight.w700,
        letterSpacing: 1,
        fontSize: 11,
      ),
    );
  }

  // Banner info timer 5 menit buat ngunci kuota porsi sementara
  Widget _buildTimerBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFFEDD5)),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.timer_outlined,
              color: AppColors.primaryDark,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Dengerin _secondsLeft aja biar cuma teks timer ini yang ke-update tiap detik
                ValueListenableBuilder<int>(
                  valueListenable: _secondsLeft,
                  builder: (context, seconds, _) {
                    return Text(
                      'Holding Timer: ${_formatTimer(seconds)}',
                      style: AppTextStyles.h4.copyWith(
                        color: AppColors.primaryDark,
                        fontSize: 14,
                        // Angka lebar-tetap agar teks tidak "bergetar".
                        fontFeatures: _tabular,
                      ),
                    );
                  },
                ),
                const SizedBox(height: 2),
                Text(
                  'Kuota porsi dikunci 5 menit agar tidak diserobot.',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Bagian daftar menu yang dipesan lengkap sama nama dapur & tombol tambah menu
  Widget _buildItemsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Baris nama dapur / vendor katering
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
                _vendorName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.bodyMedium.copyWith(
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        // Render satu kartu untuk tiap item menu yang dipesan
        for (final line in _lines) ...[
          _buildItemCard(line),
          const SizedBox(height: 10),
        ],
        // Tombol balik ke halaman sebelumnya kalo mau nambah menu lagi
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
            label: const Text(
              'Tambah menu lain',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
            ),
          ),
        ),
      ],
    );
  }

  // Kartu satuan buat 1 menu: foto, nama, harga per porsi, sama tombol atur jumlah
  Widget _buildItemCard(CartItem line) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _cardDecoration,
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: line.product.image.startsWith('http')
                ? Image.network(
                    line.product.image,
                    width: 64,
                    height: 64,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) => Container(
                      width: 64,
                      height: 64,
                      color: AppColors.secondaryBg,
                      child: const Icon(Icons.image_not_supported_outlined),
                    ),
                  )
                : Image.asset(
                    line.product.image,
                    width: 64,
                    height: 64,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stackTrace) => Container(
                      width: 64,
                      height: 64,
                      color: AppColors.secondaryBg,
                      child: const Icon(Icons.image_not_supported_outlined),
                    ),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  line.product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.h4.copyWith(fontSize: 15),
                ),
                if (line.selectedOptions.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    line.optionsSummary,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.primary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: _price(line.unitPrice),
                        style: AppTextStyles.price.copyWith(fontSize: 14),
                      ),
                      TextSpan(
                        text: ' / ${line.product.unitLabel ?? 'porsi'}',
                        style: AppTextStyles.bodySmall.copyWith(fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          // Tombol +/- buat ubah jumlah porsi
          _buildStepper(line),
        ],
      ),
    );
  }

  // Tambah atau kurangin jumlah porsi suatu menu
  void _changeQuantity(CartItem line, int delta) {
    final next = line.quantity + delta;
    // Jangan izinin lewat batas maksimal per item
    if (next > CartProvider.maxQuantityPerItem) return;
    // Kalo dikurangin sampe 0, hapus menu dari daftar
    if (next <= 0) {
      _removeLine(line);
      return;
    }
    setState(() {
      _idempotencyKey = ApiClient.generateUuidV4();
      line.quantity = next;
    });
    // Kalo checkout dari keranjang, ikut sinkronin jumlahnya ke CartProvider
    if (_fromCart) {
      context.read<CartProvider>().setQuantity(line.id, next);
    }
    unawaited(_refreshVouchersAndDiscount());
  }

  // Hapus 1 menu dari list checkout (dan dari keranjang kalo asalnya dari sana)
  void _removeLine(CartItem line) {
    setState(() {
      _idempotencyKey = ApiClient.generateUuidV4();
      _lines.removeWhere((l) => l.id == line.id);
    });
    if (_fromCart) context.read<CartProvider>().remove(line.id);
    // Kalo semua menu udah kehapus, kasih notif terus keluar dari checkout
    if (_lines.isEmpty && mounted) {
      AppToast.showInfo(context, 'Keranjang kosong. Pilih menu dulu ya.');
      Navigator.pop(context);
      return;
    }
    unawaited(_refreshVouchersAndDiscount());
  }

  // Buka dialog input angka manual pas user nge-tap kotak jumlah porsi
  Future<void> _promptLineQuantity(CartItem line) async {
    final newQty = await CartActions.showQuantityDialog(
      context,
      product: line.product,
      initialQuantity: line.quantity,
      allowZeroRemove: true,
    );
    // Kalo batal atau halaman udah ketutup, gak usah ngapa-ngapain
    if (newQty == null || !mounted) return;
    // Kalo diisi 0, hapus itemnya
    if (newQty <= 0) {
      _removeLine(line);
      return;
    }
    setState(() {
      _idempotencyKey = ApiClient.generateUuidV4();
      line.quantity = newQty;
    });
    // Sinkronin ke keranjang juga kalo checkout dari keranjang
    if (_fromCart) {
      context.read<CartProvider>().setQuantity(line.id, newQty);
    }
    unawaited(_refreshVouchersAndDiscount());
  }

  // Widget stepper [- / angka / +] buat ngatur jumlah porsi tiap menu
  Widget _buildStepper(CartItem line) {
    // Helper lokal biar tombol minus & plus gak nulis ulang kode yang sama
    Widget button(String label, Color color, VoidCallback onTap) {
      return InkResponse(
        onTap: onTap,
        radius: 20,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: AppColors.secondaryBg,
        borderRadius: BorderRadius.circular(20),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Kalo sisa 1 porsi ikonnya jadi '×' tanda hapus, selain itu '-'
          button(
            line.quantity == 1 ? '×' : '-',
            AppColors.textPrimary,
            () => _changeQuantity(line, -1),
          ),
          // Tap angka jumlah buat ketik porsi manual lewat dialog
          GestureDetector(
            onTap: () => _promptLineQuantity(line),
            behavior: HitTestBehavior.opaque,
            child: Container(
              constraints: const BoxConstraints(minWidth: 36),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                '${line.quantity}',
                textAlign: TextAlign.center,
                style: AppTextStyles.h4.copyWith(fontSize: 14),
              ),
            ),
          ),
          // Tombol tambah 1 porsi
          button('+', AppColors.primary, () => _changeQuantity(line, 1)),
        ],
      ),
    );
  }

  // Bagian form data pemesan: nama, nomor WA, kartu lokasi peta, sama catatan
  Widget _buildOrdererForm() {
    return Column(
      children: [
        _OrderField(label: 'Nama Lengkap', controller: _nameController),
        const SizedBox(height: 12),
        _OrderField(
          label: 'Kontak Penerima',
          controller: _phoneController,
          keyboardType: TextInputType.phone,
          trailing: Text(
            '(WhatsApp Aktif)',
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.success,
              fontWeight: FontWeight.w600,
              fontSize: 11,
            ),
          ),
        ),
        const SizedBox(height: 12),
        KeyedSubtree(
          key: _ordererTourKey,
          child: _buildLocationSelectorCard(),
        ),
        const SizedBox(height: 12),
        _OrderField(
          label: 'Catatan Khusus',
          controller: _noteController,
          hint: 'Contoh: Sambal dipisah, diambil jam istirahat (opsional)',
          fillColor: AppColors.secondaryBg,
          lines: 2,
          action: TextInputAction.done,
        ),
      ],
    );
  }

  // Kartu pilih titik pengantaran + preview peta mini OpenStreetMap
  Widget _buildLocationSelectorCard() {
    // Kalo nama lokasi masih kosong, kasih teks ajakan pilih lokasi
    final title = _locationController.text.trim().isEmpty
        ? 'Pilih Lokasi Pengantaran'
        : _locationController.text.trim();
    final targetLatLng = LatLng(_selectedLat, _selectedLng);
    // Hitung estimasi waktu antar dari koordinat titik pilihan
    final etaText = MapService.estimateEta(targetLatLng);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // Tap kartu ini langsung buka halaman pilih peta full-screen
      onTap: _openLocationPicker,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: AppColors.cardBorder,
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.02),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Lokasi Pengambilan / Pengantaran',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.bodySmall.copyWith(
                      fontSize: 11,
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Buka Peta',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w700,
                          fontSize: 10.5,
                        ),
                      ),
                      const SizedBox(width: 2),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 14,
                        color: AppColors.primary,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            // Mini Live Map Preview di Halaman Checkout (OpenStreetMap Resmi)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                height: 110,
                width: double.infinity,
                child: Stack(
                  children: [
                    // Matiin sentuhan di peta mini biar gak bentrok pas halaman di-scroll
                    IgnorePointer(
                      child: FlutterMap(
                        mapController: _miniMapController,
                        options: MapOptions(
                          initialCenter: targetLatLng,
                          initialZoom: 16.0,
                        ),
                        children: [
                          TileLayer(
                            urlTemplate: MapService.osmStandardTileUrl,
                            userAgentPackageName:
                                MapService.userAgentPackageName,
                          ),
                          // Pin merah penanda titik lokasi tujuan
                          MarkerLayer(
                            markers: [
                              Marker(
                                point: targetLatLng,
                                width: 38,
                                height: 38,
                                alignment: Alignment.topCenter,
                                child: const Icon(
                                  Icons.location_on_rounded,
                                  size: 34,
                                  color: Color(0xFFE53935),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    // Badge kecil estimasi waktu antar di pojok kiri bawah peta
                    Positioned(
                      left: 8,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          'Estimasi Pengantaran $etaText',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            // Info nama titik temu & alamat lengkapnya di bawah peta mini
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEE2E2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.location_on,
                    color: Color(0xFFE53935),
                    size: 18,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyles.bodyMedium.copyWith(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      // Tampilin alamat detail cuma kalo ada isinya
                      if (_selectedLocationAddress.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          _selectedLocationAddress,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // Header seksi metode pembayaran + badge hijau Auto-Verifikasi
  Widget _buildPaymentHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(child: _sectionLabel('METODE PEMBAYARAN')),
        const SizedBox(width: 8),
        _pill('Auto-Verifikasi'),
      ],
    );
  }

  // Badge kecil warna hijau buat info singkat
  Widget _pill(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppColors.successLight,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: AppTextStyles.bodySmall.copyWith(
          color: AppColors.successDark,
          fontWeight: FontWeight.w700,
          fontSize: 10,
        ),
      ),
    );
  }

  Widget _buildVoucherCard() {
    final usableCount = _myVouchers.where((v) => v.usable).length;
    final hasSelected = _selectedVouchers.isNotEmpty;

    return InkWell(
      onTap: _openVoucherPicker,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: hasSelected ? AppColors.primarySoft : AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: hasSelected
                ? AppColors.primary.withValues(alpha: 0.45)
                : AppColors.cardBorder.withValues(alpha: 0.8),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: hasSelected
                    ? AppColors.primary.withValues(alpha: 0.16)
                    : AppColors.primarySoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.confirmation_number_rounded,
                color: AppColors.primary,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hasSelected
                        ? _selectedVouchers.map((v) => v.code).join(' + ')
                        : 'Pakai Voucher',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.h4.copyWith(
                      fontSize: 13.5,
                      color: hasSelected
                          ? AppColors.primaryDark
                          : AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    hasSelected
                        ? (_voucherDiscount > 0
                            ? 'Hemat ${_price(_voucherDiscount)} diterapkan'
                            : 'Voucher aktif pada pesanan ini')
                        : (_isLoadingVouchers
                            ? 'Memuat voucher yang sudah diklaim...'
                            : (usableCount > 0
                                ? '$usableCount voucher siap dipakai untuk pesanan ini'
                                : (_myVouchers.isNotEmpty
                                    ? '${_myVouchers.length} voucher diklaim (cek syarat)'
                                    : 'Pilih voucher diklaim atau ketik kode promo'))),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.bodySmall.copyWith(
                      fontSize: 11.5,
                      fontWeight:
                          hasSelected ? FontWeight.w700 : FontWeight.w500,
                      color: hasSelected
                          ? AppColors.success
                          : AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              hasSelected ? 'Ubah' : 'Pilih',
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.primary,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.primary,
              size: 18,
            ),
          ],
        ),
      ),
    );
  }

  // Kartu ringkasan harga: subtotal, diskon voucher, biaya layanan dari server, dan total akhir
  Widget _buildSummaryCard(
    double subtotal,
    double discount,
    double serviceFee,
    double total,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Subtotal ($_totalQuantity Porsi)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyles.bodyMedium,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _price(subtotal),
                style: AppTextStyles.bodyLarge.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: _tabular,
                ),
              ),
            ],
          ),
          if (discount > 0) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Diskon Voucher (${_selectedVouchers.map((v) => v.code).join(', ')})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: AppColors.success,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '-${_price(discount)}',
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: AppColors.success,
                    fontWeight: FontWeight.w700,
                    fontFeatures: _tabular,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Biaya Layanan', style: AppTextStyles.bodyMedium),
              Flexible(
                child: Text(
                  serviceFee <= 0 ? 'Gratis' : _price(serviceFee),
                  textAlign: TextAlign.end,
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: serviceFee <= 0
                        ? AppColors.success
                        : AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontFeatures: _tabular,
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Divider(color: AppColors.cardBorder, height: 1),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Total Pembayaran',
                      style: AppTextStyles.h4.copyWith(fontSize: 16),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Termasuk pajak & kemasan ramah lingkungan',
                      style: AppTextStyles.bodySmall.copyWith(fontSize: 10),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _price(total),
                style: AppTextStyles.price.copyWith(
                  fontSize: 18,
                  fontFeatures: _tabular,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _VoucherPickerSheet extends StatefulWidget {
  final List<VendorPromo> myVouchers;
  final List<VendorPromo> selectedVouchers;
  final String paymentMethod;
  final double subtotal;
  final double serviceFee;
  final Future<OrderQuoteResult> Function(
    String code,
    List<VendorPromo> currentSelection,
  ) onValidateManualCode;
  final Future<void> Function(
    List<VendorPromo> selection,
    OrderQuoteResult? quote,
  ) onApplySelection;

  const _VoucherPickerSheet({
    required this.myVouchers,
    required this.selectedVouchers,
    required this.paymentMethod,
    required this.subtotal,
    required this.serviceFee,
    required this.onValidateManualCode,
    required this.onApplySelection,
  });

  @override
  State<_VoucherPickerSheet> createState() => _VoucherPickerSheetState();
}

class _VoucherPickerSheetState extends State<_VoucherPickerSheet> {
  final TextEditingController _codeController = TextEditingController();
  late List<VendorPromo> _draftSelection;
  String? _errorMessage;
  bool _isCheckingCode = false;

  @override
  void initState() {
    super.initState();
    _draftSelection = List<VendorPromo>.from(widget.selectedVouchers);
  }

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _submitManualCode() async {
    final code = _codeController.text.trim().toUpperCase();
    if (code.isEmpty || _isCheckingCode) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _isCheckingCode = true;
      _errorMessage = null;
    });

    try {
      final quote = await widget.onValidateManualCode(code, _draftSelection);
      if (!mounted) return;
      final matchedFromList = widget.myVouchers
          .where((v) => v.code.toUpperCase() == code)
          .firstOrNull;
      final appliedRow = quote.vouchersApplied
          .where((a) => a.code.toUpperCase() == code)
          .firstOrNull;
      final slot = matchedFromList?.slot ?? appliedRow?.slot ?? 'toko';
      final next = _draftSelection.where((v) => v.slot != slot).toList();
      next.add(
        matchedFromList ??
            VendorPromo(
              id: 'manual-$code',
              title: code,
              subtitle: 'Kode promo diterapkan',
              code: code,
              slot: slot,
              value: appliedRow?.amount.round() ?? 0,
            ),
      );
      await widget.onApplySelection(next, quote);
      if (mounted) Navigator.pop(context);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isCheckingCode = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isCheckingCode = false;
        _errorMessage = 'Gagal memeriksa kode voucher di server.';
      });
    }
  }

  void _toggleVoucher(VendorPromo v) {
    if (!v.usable) return;
    final alreadySelected =
        _draftSelection.any((s) => s.code.toUpperCase() == v.code.toUpperCase());
    setState(() {
      _errorMessage = null;
      if (alreadySelected) {
        _draftSelection.removeWhere(
          (s) => s.code.toUpperCase() == v.code.toUpperCase(),
        );
      } else {
        // Satu slot toko + satu slot platform
        _draftSelection.removeWhere((s) => s.slot == v.slot);
        _draftSelection.add(v);
      }
    });
  }

  double get _estimatedTotalSavings {
    double rem = widget.subtotal;
    double sum = 0;
    for (final v in _draftSelection) {
      final d = v.estimateDiscount(rem, widget.serviceFee);
      sum += d;
      if (v.type != 'free_service_fee') rem = math.max(0, rem - d);
    }
    return sum;
  }

  @override
  Widget build(BuildContext context) {
    final sorted = List<VendorPromo>.from(widget.myVouchers)
      ..sort((a, b) => (b.usable ? 1 : 0).compareTo(a.usable ? 1 : 0));

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Pilih Voucher',
                    style: AppTextStyles.h3.copyWith(fontSize: 17),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _codeController,
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(
                        hintText: 'Ketik kode voucher (mis. DONATENAK11)',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  ElevatedButton(
                    onPressed: _isCheckingCode ? null : _submitManualCode,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(_isCheckingCode ? '...' : 'Pakai'),
                  ),
                ],
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  _errorMessage!,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Text(
                'Voucher yang Kamu Klaim (${sorted.length})',
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: sorted.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: Text(
                            'Belum ada voucher tersimpan. Klaim voucher di halaman Profil Dapur terlebih dahulu atau ketik kode di atas.',
                            textAlign: TextAlign.center,
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: sorted.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (_, index) {
                          final v = sorted[index];
                          final isSelected = _draftSelection.any(
                            (s) => s.code.toUpperCase() == v.code.toUpperCase(),
                          );
                          return InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: v.usable ? () => _toggleVoucher(v) : null,
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: !v.usable
                                    ? AppColors.secondaryBg
                                    : (isSelected
                                        ? AppColors.primarySoft
                                        : AppColors.surface),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: isSelected
                                      ? AppColors.primary
                                      : AppColors.cardBorder,
                                  width: isSelected ? 1.5 : 1,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Text(
                                              v.code,
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w800,
                                                color: v.usable
                                                    ? AppColors.primary
                                                    : AppColors.textMuted,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 7,
                                                vertical: 2,
                                              ),
                                              decoration: BoxDecoration(
                                                color: AppColors.secondaryBg,
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                v.slot == 'platform'
                                                    ? 'Voucher KateringKita'
                                                    : 'Voucher Dapur',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w700,
                                                  color:
                                                      AppColors.textSecondary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          v.benefitLabel,
                                          style: AppTextStyles.h4.copyWith(
                                            fontSize: 13,
                                            color: v.usable
                                                ? AppColors.textPrimary
                                                : AppColors.textMuted,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          v.conditionLabel,
                                          style: AppTextStyles.bodySmall.copyWith(
                                            fontSize: 11,
                                            color: AppColors.textSecondary,
                                          ),
                                        ),
                                        if (!v.usable &&
                                            v.reason != null &&
                                            v.reason!.isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            v.reason!,
                                            style: AppTextStyles.bodySmall
                                                .copyWith(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: AppColors.danger,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Icon(
                                    isSelected
                                        ? Icons.check_circle_rounded
                                        : Icons.circle_outlined,
                                    color: v.usable
                                        ? (isSelected
                                            ? AppColors.primary
                                            : AppColors.textMuted)
                                        : AppColors.cardBorder,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: PrimaryButton(
                  text: _draftSelection.isEmpty
                      ? 'Gunakan Tanpa Voucher'
                      : 'Terapkan Voucher (Hemat ${AppCurrency.format(_estimatedTotalSavings)})',
                  onPressed: () async {
                    final nav = Navigator.of(context);
                    await widget.onApplySelection(_draftSelection, null);
                    if (mounted) nav.pop();
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Kolom data pemesan: label kecil di dalam kotak, border berubah saat fokus.
// Widget input custom buat form checkout biar tampilannya seragam kayak kartu
class _OrderField extends StatefulWidget {
  final String label;
  final TextEditingController controller;
  final String? hint;
  final TextInputType? keyboardType;
  final TextInputAction action;
  final Widget? trailing;
  final Color? fillColor;
  final int lines;

  const _OrderField({
    required this.label,
    required this.controller,
    this.hint,
    this.keyboardType,
    this.action = TextInputAction.next,
    this.trailing,
    this.fillColor,
    this.lines = 1,
  });

  // Bikin state buat mantau fokus input
  @override
  State<_OrderField> createState() => _OrderFieldState();
}

// State _OrderField buat ganti warna border pas user klik/ngetik di kolom
class _OrderFieldState extends State<_OrderField> {
  // Deteksi apakah kotak input lagi aktif diketik atau nggak
  final FocusNode _focusNode = FocusNode();

  // Pasang listener biar tiap fokus berubah, border langsung ikut berubah
  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() => setState(() {}));
  }

  // Buang focus node pas widget dihapus biar gak bocor memori
  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  // Bangun kotak input dengan label di atas & textfield di bawahnya
  @override
  Widget build(BuildContext context) {
    final focused = _focusNode.hasFocus;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // Tap area mana aja di kotak langsung fokusin kursor ke textfield
      onTap: _focusNode.requestFocus,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
        decoration: BoxDecoration(
          color: widget.fillColor ?? AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            // Border jadi warna utama & agak tebal pas lagi fokus
            color: focused ? AppColors.primary : AppColors.cardBorder,
            width: focused ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.label,
              style: AppTextStyles.bodySmall.copyWith(fontSize: 11),
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: widget.lines > 1
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: TextField(
                    controller: widget.controller,
                    focusNode: _focusNode,
                    keyboardType: widget.keyboardType,
                    textInputAction: widget.action,
                    minLines: widget.lines,
                    maxLines: widget.lines,
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      errorBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      contentPadding: EdgeInsets.zero,
                      hintText: widget.hint ?? '',
                      hintStyle: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.textMuted,
                        fontWeight: FontWeight.w400,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
                // Tampilin widget tambahan di kanan (misal teks WhatsApp Aktif) kalo ada
                if (widget.trailing != null) ...[
                  const SizedBox(width: 8),
                  widget.trailing!,
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}