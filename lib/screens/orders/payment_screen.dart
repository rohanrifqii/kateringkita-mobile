// Halaman pembayaran nyata terhubung ke Midtrans API backend (QRIS & Virtual Account)
// Tidak ada konfirmasi manual oleh user: status pembayaran diverifikasi otomatis lewat polling GET /orders/:code
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_colors.dart';
import '../../core/app_currency.dart';
import '../../core/app_routes.dart';
import '../../core/app_text_styles.dart';
import '../../models/order_model.dart';
import '../../services/api_client.dart';
import '../../services/order_service.dart';
import '../../widgets/payment_method_tile.dart';

class PaymentScreen extends StatefulWidget {
  const PaymentScreen({super.key});

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen>
    with WidgetsBindingObserver {
  static const List<String> _vaBanks = ['BCA', 'BNI', 'BRI'];
  static const List<FontFeature> _tabular = [FontFeature.tabularFigures()];

  bool _argsLoaded = false;
  bool _isLoadingOrder = false;
  String? _loadOrderError;

  OrderModel? _order;
  PaymentMethod _paymentMethod = PaymentMethod.qris;
  String _selectedBank = 'BCA';

  bool _isGeneratingPayment = false;
  String? _paymentInitError;
  bool _isSnapFallbackError = false;

  bool _isPolling = false;
  bool _isVerified = false;
  bool _isTerminal = false;
  bool _successDialogShown = false;

  int _remainingSeconds = 300;
  Timer? _countdownTimer;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_argsLoaded) return;
    _argsLoaded = true;

    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is OrderModel) {
      _initializeWithOrder(args);
    } else if (args is String && args.trim().isNotEmpty) {
      _loadOrderByCode(args.trim());
    } else if (args is Map) {
      final rawOrder = args['order'];
      final rawCode = args['orderCode']?.toString().trim();
      final rawMethod = args['paymentMethod'];
      if (rawMethod is PaymentMethod) {
        _paymentMethod = rawMethod;
      }
      if (rawOrder is OrderModel) {
        _initializeWithOrder(rawOrder);
      } else if (rawCode != null && rawCode.isNotEmpty) {
        _loadOrderByCode(rawCode);
      } else {
        setState(() {
          _loadOrderError = 'Data pesanan untuk pembayaran tidak ditemukan.';
        });
      }
    } else {
      setState(() {
        _loadOrderError = 'Data pesanan untuk pembayaran tidak ditemukan.';
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _order != null &&
        !_isVerified &&
        !_isTerminal) {
      _pollOrderStatus();
    }
  }

  Future<void> _loadOrderByCode(String code) async {
    setState(() {
      _isLoadingOrder = true;
      _loadOrderError = null;
    });
    try {
      final detail = await OrderService.getOrderDetail(code);
      if (!mounted) return;
      _initializeWithOrder(detail);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingOrder = false;
        _loadOrderError = e.message;
      });
    }
  }

  void _initializeWithOrder(OrderModel order) {
    setState(() {
      _order = order;
      _isLoadingOrder = false;
      _loadOrderError = null;
      _paymentMethod = order.paymentMethod == 'va'
          ? PaymentMethod.virtualAccount
          : (order.paymentMethod == 'cod'
              ? PaymentMethod.cod
              : PaymentMethod.qris);
      _remainingSeconds = order.secondsLeft ?? 300;
      if (order.va != null && order.va!.bank.isNotEmpty) {
        _selectedBank = order.va!.bank.toUpperCase();
      }
    });

    if (order.isPaid) {
      _handlePaidState(order);
      return;
    }

    if (order.backendStatus == 'expired' ||
        order.backendStatus == 'cancelled') {
      _handleTerminalState(order);
      return;
    }

    _startCountdown();
    _startPolling();

    if (order.paymentMethod == 'online' &&
        order.qris == null &&
        order.needsOnlinePayment) {
      _initQris();
    }
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _isVerified || _isTerminal) {
        timer.cancel();
        return;
      }
      if (_remainingSeconds > 0) {
        setState(() => _remainingSeconds--);
      } else {
        timer.cancel();
        // Cek status terakhir ke server beberapa detik setelah waktu habis
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted && !_isVerified && !_isTerminal) {
            _pollOrderStatus();
          }
        });
      }
    });
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      _pollOrderStatus();
    });
  }

  Future<void> _initQris() async {
    final order = _order;
    if (order == null || _isGeneratingPayment) return;
    setState(() {
      _isGeneratingPayment = true;
      _paymentInitError = null;
      _isSnapFallbackError = false;
    });

    try {
      final updated = await OrderService.createQris(order.orderCode);
      if (!mounted) return;
      setState(() {
        _order = updated;
        _isGeneratingPayment = false;
        if (updated.secondsLeft != null) {
          _remainingSeconds = updated.secondsLeft!;
        }
      });
      if (updated.isPaid) {
        _handlePaidState(updated);
      } else if (updated.backendStatus == 'expired' ||
          updated.backendStatus == 'cancelled') {
        _handleTerminalState(updated);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      // Jika server mengembalikan 409 (misal sudah lunas / kedaluwarsa / sudah pakai Snap), sinkronkan detail order
      if (e.statusCode == 409) {
        try {
          final latest = await OrderService.getOrderDetail(
            order.orderCode,
            silentPoll: true,
          );
          if (!mounted) return;
          if (latest.isPaid) {
            _handlePaidState(latest);
            return;
          }
          if (latest.backendStatus == 'expired' ||
              latest.backendStatus == 'cancelled') {
            _handleTerminalState(latest);
            return;
          }
          if (latest.qris != null) {
            setState(() {
              _order = latest;
              _isGeneratingPayment = false;
              _paymentInitError = null;
            });
            return;
          }
        } catch (_) {}
      }

      if (!mounted) return;
      final lower = e.message.toLowerCase();
      setState(() {
        _isGeneratingPayment = false;
        _paymentInitError = e.message;
        _isSnapFallbackError = e.statusCode == 409 &&
            (lower.contains('midtrans') || lower.contains('snap'));
      });
    }
  }

  Future<void> _generateVa() async {
    final order = _order;
    if (order == null || _isGeneratingPayment) return;
    setState(() {
      _isGeneratingPayment = true;
      _paymentInitError = null;
    });

    try {
      final updated =
          await OrderService.createVa(order.orderCode, _selectedBank);
      if (!mounted) return;
      setState(() {
        _order = updated;
        _isGeneratingPayment = false;
        if (updated.va != null && updated.va!.bank.isNotEmpty) {
          _selectedBank = updated.va!.bank.toUpperCase();
        }
        if (updated.secondsLeft != null) {
          _remainingSeconds = updated.secondsLeft!;
        }
      });
      if (updated.isPaid) {
        _handlePaidState(updated);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isGeneratingPayment = false;
        _paymentInitError = e.message;
      });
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

  Future<void> _openSnapPage() async {
    final order = _order;
    if (order == null) return;
    setState(() => _isGeneratingPayment = true);
    try {
      String? url = order.paymentUrl;
      if (url == null || url.isEmpty) {
        final updated = await OrderService.createOnlineSnap(order.orderCode);
        if (!mounted) return;
        _order = updated;
        url = updated.paymentUrl;
      }
      if (!mounted) return;
      setState(() => _isGeneratingPayment = false);
      if (url == null || url.isEmpty) {
        throw const ApiException(
          statusCode: 500,
          message: 'Tautan halaman Midtrans tidak tersedia.',
        );
      }
      await _launchExternalUrl(url);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _isGeneratingPayment = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: AppColors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _pollOrderStatus({bool manual = false}) async {
    final order = _order;
    if (order == null || _isPolling || _isVerified || _isTerminal || !mounted) {
      return;
    }
    setState(() => _isPolling = true);
    try {
      final detail = await OrderService.getOrderDetail(
        order.orderCode,
        silentPoll: !manual,
      );
      if (!mounted) return;
      setState(() {
        _order = detail;
        _isPolling = false;
        if (detail.secondsLeft != null) {
          _remainingSeconds = detail.secondsLeft!;
        }
      });

      if (detail.isPaid) {
        _handlePaidState(detail);
        return;
      }

      if (detail.backendStatus == 'expired' ||
          detail.backendStatus == 'cancelled') {
        _handleTerminalState(detail);
        return;
      }

      if (manual && mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text(
                'Pembayaran belum terdeteksi oleh Midtrans. Selesaikan pembayaran lalu tunggu beberapa detik.',
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _isPolling = false);
      if (manual) {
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
  }

  void _handlePaidState(OrderModel detail) {
    _countdownTimer?.cancel();
    _pollTimer?.cancel();
    OrderService.notifyOrdersChanged();
    if (!mounted) return;
    setState(() {
      _order = detail;
      _isVerified = true;
      _isGeneratingPayment = false;
      _isPolling = false;
    });
    if (!_successDialogShown) {
      _successDialogShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showPaymentSuccessDialog(detail);
      });
    }
  }

  void _handleTerminalState(OrderModel detail) {
    _countdownTimer?.cancel();
    _pollTimer?.cancel();
    OrderService.notifyOrdersChanged();
    if (!mounted) return;
    setState(() {
      _order = detail;
      _isTerminal = true;
      _isGeneratingPayment = false;
      _isPolling = false;
    });
  }

  Future<void> _launchExternalUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    final launched =
        await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tidak dapat membuka tautan di browser.')),
      );
    }
  }

  void _copyToClipboard(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle_rounded,
                  color: Colors.white, size: 18),
              const SizedBox(width: 8),
              Expanded(child: Text('$label berhasil disalin!')),
            ],
          ),
          backgroundColor: AppColors.successDark,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
  }

  void _showPaymentSuccessDialog(OrderModel detail) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return PopScope(
          canPop: false,
          child: Dialog(
            backgroundColor: Colors.transparent,
            insetPadding:
                const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            elevation: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 22),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: AppColors.cardBorder, width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.16),
                    blurRadius: 28,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 76,
                    height: 76,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppColors.successLight,
                    ),
                    alignment: Alignment.center,
                    child: Container(
                      width: 58,
                      height: 58,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: AppColors.success,
                      ),
                      child: const Icon(
                        Icons.check_rounded,
                        color: Colors.white,
                        size: 34,
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'Pembayaran Anda Berhasil!',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.h3.copyWith(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Pembayaran sebesar ${AppCurrency.format(detail.totalPrice)} untuk ${detail.merchantName} sudah diverifikasi otomatis oleh sistem Midtrans. Pesanan kamu diteruskan ke dapur.',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontSize: 13,
                      height: 1.45,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.secondaryBg,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      children: [
                        _dialogRow('Dapur', detail.merchantName),
                        const SizedBox(height: 6),
                        _dialogRow(
                            'Total Lunas', AppCurrency.format(detail.totalPrice),
                            highlight: true),
                        if (detail.pickupPointName.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          _dialogRow('Titik Temu', detail.pickupPointName),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        Navigator.pushNamedAndRemoveUntil(
                          context,
                          AppRoutes.mainNav,
                          (r) => false,
                          arguments: 1,
                        );
                      },
                      child: const Text(
                        'Lihat Pesanan',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: AppColors.cardBorder),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        Navigator.pushNamedAndRemoveUntil(
                          context,
                          AppRoutes.mainNav,
                          (r) => false,
                          arguments: 0,
                        );
                      },
                      child: Text(
                        'Kembali ke Beranda',
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _dialogRow(String label, String value, {bool highlight = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: AppTextStyles.bodySmall.copyWith(
            color: AppColors.textSecondary,
            fontSize: 12,
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.bodySmall.copyWith(
              color: highlight ? AppColors.primaryDark : AppColors.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 12.5,
            ),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _countdownTimer?.cancel();
    _pollTimer?.cancel();
    super.dispose();
  }

  String _formatTimer(int sec) {
    final safe = sec < 0 ? 0 : sec;
    final hours = safe ~/ 3600;
    final minutes = (safe % 3600) ~/ 60;
    final seconds = safe % 60;
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }

  String _getAppBarTitle() {
    switch (_paymentMethod) {
      case PaymentMethod.qris:
        return 'Pembayaran QRIS';
      case PaymentMethod.virtualAccount:
        return 'Transfer Virtual Account';
      case PaymentMethod.cod:
        return 'Detail Pembayaran';
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingOrder) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(title: Text(_getAppBarTitle())),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_loadOrderError != null || _order == null) {
      return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: Text(_getAppBarTitle()),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline_rounded,
                    size: 48, color: AppColors.danger),
                const SizedBox(height: 12),
                Text(
                  _loadOrderError ?? 'Pesanan tidak ditemukan.',
                  textAlign: TextAlign.center,
                  style: AppTextStyles.bodyMedium,
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () => Navigator.pushNamedAndRemoveUntil(
                    context,
                    AppRoutes.mainNav,
                    (r) => false,
                    arguments: 1,
                  ),
                  child: const Text('Lihat Daftar Pesanan'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final order = _order!;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          _getAppBarTitle(),
          style: AppTextStyles.h3.copyWith(fontSize: 18),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () {
            if (Navigator.canPop(context)) {
              Navigator.pop(context);
            } else {
              Navigator.pushNamedAndRemoveUntil(
                context,
                AppRoutes.mainNav,
                (r) => false,
                arguments: 1,
              );
            }
          },
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildTimerCard(order),
            const SizedBox(height: 16),
            if (_isTerminal)
              _buildTerminalCard(order)
            else if (_paymentMethod == PaymentMethod.qris)
              _buildQrisSection(order)
            else if (_paymentMethod == PaymentMethod.virtualAccount)
              _buildVirtualAccountSection(order),
            const SizedBox(height: 16),
            _buildOrderSummaryCard(order),
            if (!_isTerminal && !_isVerified) ...[
              const SizedBox(height: 16),
              _buildInstructionCard(),
            ],
          ],
        ),
      ),
      bottomNavigationBar: _buildBottomBar(),
    );
  }

  Widget _buildBottomBar() {
    if (_isVerified || _isTerminal) {
      return Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          border: Border(
            top: BorderSide(color: AppColors.cardBorder.withValues(alpha: 0.6)),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      side: BorderSide(color: AppColors.cardBorder),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () => Navigator.pushNamedAndRemoveUntil(
                      context,
                      AppRoutes.mainNav,
                      (r) => false,
                      arguments: 0,
                    ),
                    child: const Text('Beranda'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: () => Navigator.pushNamedAndRemoveUntil(
                      context,
                      AppRoutes.mainNav,
                      (r) => false,
                      arguments: 1,
                    ),
                    child: const Text('Lihat Pesanan'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Status pasif verifikasi otomatis Midtrans (tidak ada tombol manual "Saya Sudah Membayar")
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(
          top: BorderSide(color: AppColors.cardBorder.withValues(alpha: 0.6)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 14, 12),
          child: Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Menunggu verifikasi otomatis Midtrans...',
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                    Text(
                      'Halaman akan lanjut otomatis saat pembayaran diterima.',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed:
                    _isPolling ? null : () => _pollOrderStatus(manual: true),
                child: Text(
                  _isPolling ? 'Mengecek...' : 'Cek Status',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTimerCard(OrderModel order) {
    final isExpiredOrCancelled = _isTerminal;
    final badgeText = _isVerified
        ? 'Lunas'
        : isExpiredOrCancelled
            ? order.statusBadgeLabel
            : 'Menunggu Bayar';
    final badgeBg = _isVerified
        ? AppColors.successLight
        : const Color(0xFFFEE2E2);
    final badgeFg =
        _isVerified ? AppColors.successDark : const Color(0xFFDC2626);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _isVerified ? AppColors.successLight : AppColors.primarySoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _isVerified
              ? AppColors.success.withValues(alpha: 0.35)
              : AppColors.primary.withValues(alpha: 0.28),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            child: Icon(
              _isVerified
                  ? Icons.check_circle_outline_rounded
                  : Icons.timer_outlined,
              color: _isVerified ? AppColors.success : AppColors.primaryDark,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isVerified
                      ? 'Pembayaran Terverifikasi'
                      : isExpiredOrCancelled
                          ? 'Batas Waktu Pembayaran Berakhir'
                          : 'Selesaikan Pembayaran Dalam',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _isVerified
                      ? 'Midtrans Settlement'
                      : _formatTimer(_remainingSeconds),
                  style: AppTextStyles.h3.copyWith(
                    color: _isVerified
                        ? AppColors.successDark
                        : AppColors.primaryDark,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    fontFeatures: _tabular,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: badgeBg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              badgeText,
              style: AppTextStyles.bodySmall.copyWith(
                color: badgeFg,
                fontWeight: FontWeight.w700,
                fontSize: 11,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTerminalCard(OrderModel order) {
    final isExpired = order.backendStatus == 'expired';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.dangerLight,
              shape: BoxShape.circle,
            ),
            child: Icon(
              isExpired ? Icons.timer_off_rounded : Icons.cancel_outlined,
              color: AppColors.danger,
              size: 30,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            isExpired
                ? 'Waktu Pembayaran Habis'
                : 'Pesanan Telah Dibatalkan',
            style: AppTextStyles.h4.copyWith(fontSize: 16),
          ),
          const SizedBox(height: 6),
          Text(
            order.cancelReason ??
                (isExpired
                    ? 'Batas waktu tahan kuota telah berakhir sebelum pembayaran diterima Midtrans.'
                    : 'Pesanan ini tidak lagi menunggu pembayaran.'),
            textAlign: TextAlign.center,
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textSecondary,
              fontSize: 12.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQrisSection(OrderModel order) {
    final qris = order.qris;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.cardBorder.withValues(alpha: 0.8)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFDC2626),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'QRIS',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF0052CC),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'GPN',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            order.merchantName,
            textAlign: TextAlign.center,
            style: AppTextStyles.h4.copyWith(fontSize: 15),
          ),
          const SizedBox(height: 2),
          Text(
            'Pembayaran Resmi via Midtrans',
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textMuted,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 16),
          if (_isGeneratingPayment)
            Container(
              width: 246,
              height: 246,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(color: AppColors.primary),
                  const SizedBox(height: 14),
                  Text(
                    'Menyiapkan kode QRIS\ndari Midtrans...',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            )
          else if (_paymentInitError != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.dangerLight,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  Icon(Icons.qr_code_2_rounded,
                      size: 36, color: AppColors.danger),
                  const SizedBox(height: 8),
                  Text(
                    _paymentInitError!,
                    textAlign: TextAlign.center,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.danger,
                      fontWeight: FontWeight.w600,
                      fontSize: 12.5,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed:
                        _isSnapFallbackError ? _openSnapPage : _initQris,
                    icon: Icon(
                      _isSnapFallbackError
                          ? Icons.open_in_new_rounded
                          : Icons.refresh_rounded,
                      size: 16,
                    ),
                    label: Text(
                      _isSnapFallbackError
                          ? 'Buka Halaman Midtrans'
                          : 'Coba Lagi',
                    ),
                  ),
                ],
              ),
            )
          else if (qris != null) ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.cardBorder, width: 1.5),
              ),
              child: Column(
                children: [
                  if (qris.qrString.isNotEmpty)
                    QrImageView(
                      data: qris.qrString,
                      version: QrVersions.auto,
                      size: 226,
                      backgroundColor: Colors.white,
                      padding: const EdgeInsets.all(10),
                      errorCorrectionLevel: QrErrorCorrectLevel.M,
                    )
                  else if (qris.qrUrl.isNotEmpty)
                    Image.network(
                      qris.qrUrl,
                      width: 226,
                      height: 226,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const SizedBox(
                        width: 226,
                        height: 226,
                        child: Center(
                          child: Text('Gagal memuat gambar QRIS'),
                        ),
                      ),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    'Scan QR dengan e-Wallet atau m-Banking apa saja',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: const Color(0xFF475569),
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            if (qris.qrUrl.isNotEmpty) ...[
              const SizedBox(height: 10),
              TextButton.icon(
                onPressed: () => _launchExternalUrl(qris.qrUrl),
                icon: const Icon(Icons.open_in_new_rounded, size: 15),
                label: const Text(
                  'Buka Gambar QR di Browser',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ],
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.secondaryBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Total Pembayaran',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      AppCurrency.format(order.totalPrice),
                      style: AppTextStyles.price.copyWith(
                        fontSize: 18,
                        fontFeatures: _tabular,
                      ),
                    ),
                  ],
                ),
                GestureDetector(
                  onTap: () => _copyToClipboard(
                    order.totalPrice.round().toString(),
                    'Nominal Pembayaran',
                  ),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.cardBorder),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.copy_rounded,
                            size: 14, color: AppColors.primary),
                        SizedBox(width: 4),
                        Text(
                          'Salin',
                          style: TextStyle(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: const [
              'GoPay',
              'OVO',
              'ShopeePay',
              'DANA',
              'BCA Mobile',
              'Livin Mandiri',
              'BRImo',
            ].map((ewallet) {
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.secondaryBg,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  ewallet,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildVirtualAccountSection(OrderModel order) {
    final va = order.va;
    final hasVa = va != null && va.vaNumber.isNotEmpty;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.cardBorder.withValues(alpha: 0.8)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hasVa
                ? 'Bank Tujuan (${va.bank.toUpperCase()})'
                : 'Pilih Bank Virtual Account',
            style: AppTextStyles.h4.copyWith(fontSize: 14),
          ),
          const SizedBox(height: 12),
          Row(
            children: _vaBanks.map((bank) {
              final isSelected = _selectedBank == bank;
              return Expanded(
                child: GestureDetector(
                  onTap: hasVa || _isGeneratingPayment
                      ? null
                      : () => setState(() => _selectedBank = bank),
                  child: Container(
                    margin: EdgeInsets.only(
                        right: bank == _vaBanks.last ? 0 : 8),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? AppColors.primarySoft
                          : AppColors.secondaryBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isSelected
                            ? AppColors.primary
                            : AppColors.cardBorder,
                        width: isSelected ? 1.5 : 1,
                      ),
                    ),
                    child: Center(
                      child: Text(
                        bank,
                        style: AppTextStyles.bodySmall.copyWith(
                          fontWeight: FontWeight.w800,
                          color: isSelected
                              ? AppColors.primaryDark
                              : (hasVa
                                  ? AppColors.textMuted
                                  : AppColors.textSecondary),
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 18),
          if (!hasVa) ...[
            if (_paymentInitError != null) ...[
              Text(
                _paymentInitError!,
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.danger,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 10),
            ],
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _isGeneratingPayment ? null : _generateVa,
                child: _isGeneratingPayment
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        'Buat Nomor Virtual Account $_selectedBank',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
              ),
            ),
          ] else ...[
            Text(
              'Nomor Virtual Account ($_selectedBank)',
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textSecondary,
                fontSize: 11.5,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: AppColors.secondaryBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      va.vaNumber,
                      style: AppTextStyles.h3.copyWith(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        fontFamily: 'monospace',
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => _copyToClipboard(
                      va.vaNumber,
                      'Nomor VA $_selectedBank',
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.cardBorder),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.copy_rounded,
                              size: 14, color: AppColors.primary),
                          SizedBox(width: 4),
                          Text(
                            'Salin',
                            style: TextStyle(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: AppColors.secondaryBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Total Tagihan',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
                Row(
                  children: [
                    Text(
                      AppCurrency.format(order.totalPrice),
                      style: AppTextStyles.price.copyWith(
                        fontSize: 17,
                        fontFeatures: _tabular,
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () => _copyToClipboard(
                        order.totalPrice.round().toString(),
                        'Nominal',
                      ),
                      child: const Icon(Icons.copy_rounded,
                          size: 16, color: AppColors.primary),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrderSummaryCard(OrderModel order) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorder.withValues(alpha: 0.8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Rincian Pesanan',
            style: AppTextStyles.h4.copyWith(fontSize: 14),
          ),
          const SizedBox(height: 10),
          _summaryRow('Dapur', order.merchantName),
          const SizedBox(height: 6),
          _summaryRow(
            'Menu (${order.quantity} Porsi)',
            order.productName,
          ),
          if (order.pickupPointName.isNotEmpty) ...[
            const SizedBox(height: 6),
            _summaryRow('Titik Temu', order.pickupPointName),
          ],
          if (order.serviceFee > 0) ...[
            const SizedBox(height: 6),
            _summaryRow(
              'Biaya Layanan',
              AppCurrency.format(order.serviceFee),
            ),
          ],
          if (order.note != null && order.note!.isNotEmpty) ...[
            const SizedBox(height: 6),
            _summaryRow('Catatan', order.note!),
          ],
        ],
      ),
    );
  }

  Widget _summaryRow(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 112,
          child: Text(
            label,
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textSecondary,
              fontSize: 12,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInstructionCard() {
    final steps = _paymentMethod == PaymentMethod.qris
        ? const [
            'Buka aplikasi e-Wallet (GoPay, OVO, DANA, ShopeePay) atau m-Banking.',
            'Pilih fitur Scan QR / Bayar QRIS lalu arahkan ke kode QR di atas.',
            'Pastikan nominal pembayaran sudah sesuai lalu konfirmasi pembayaran.',
            'Jangan tutup aplikasi: Midtrans akan memverifikasi otomatis dalam beberapa detik.',
          ]
        : [
            'Buka m-Banking, ATM, atau Internet Banking $_selectedBank.',
            'Pilih menu Transfer -> Virtual Account.',
            'Masukkan Nomor Virtual Account di atas lalu periksa nominal tagihan.',
            'Selesaikan transfer dan sistem akan memverifikasi otomatis.',
          ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.cardBorder.withValues(alpha: 0.8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.info_outline_rounded,
                  size: 16, color: AppColors.primary),
              const SizedBox(width: 6),
              Text(
                'Cara Pembayaran',
                style: AppTextStyles.h4.copyWith(fontSize: 14),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 20,
                    height: 20,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${i + 1}',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.primaryDark,
                        fontWeight: FontWeight.w800,
                        fontSize: 10,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      steps[i],
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
