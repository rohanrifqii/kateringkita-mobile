// Halaman Detail Pesanan: menampilkan timeline progres, info dapur & titik temu, rincian menu & biaya,
// status pembayaran Midtrans, serta aksi kontekstual (Lanjutkan Pembayaran, Batalkan, Selesaikan, WhatsApp, Pesan Lagi)
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

class OrderDetailScreen extends StatefulWidget {
  const OrderDetailScreen({super.key});

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen>
    with WidgetsBindingObserver {
  static const List<FontFeature> _tabular = [FontFeature.tabularFigures()];

  bool _argsLoaded = false;
  String? _orderCode;
  OrderModel? _order;
  bool _isLoading = true;
  bool _isMutating = false;
  String? _errorMessage;
  Timer? _countdownTimer;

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
      _order = args;
      _orderCode = args.orderCode;
      _isLoading = false;
      _setupCountdown();
      _loadDetail(silent: true);
    } else if (args is String && args.trim().isNotEmpty) {
      _orderCode = args.trim();
      _loadDetail();
    } else if (args is Map) {
      final rawOrder = args['order'];
      final rawCode = args['orderCode']?.toString().trim();
      if (rawOrder is OrderModel) {
        _order = rawOrder;
        _orderCode = rawOrder.orderCode;
        _isLoading = false;
        _setupCountdown();
        _loadDetail(silent: true);
      } else if (rawCode != null && rawCode.isNotEmpty) {
        _orderCode = rawCode;
        _loadDetail();
      } else {
        _isLoading = false;
        _errorMessage = 'Pesanan tidak ditemukan.';
      }
    } else {
      _isLoading = false;
      _errorMessage = 'Pesanan tidak ditemukan.';
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _orderCode != null) {
      _loadDetail(silent: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _countdownTimer?.cancel();
    super.dispose();
  }

  void _setupCountdown() {
    _countdownTimer?.cancel();
    final order = _order;
    if (order == null ||
        order.backendStatus != 'holding' ||
        (order.secondsLeft ?? 0) <= 0) {
      return;
    }
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final current = _order;
      if (!mounted ||
          current == null ||
          current.backendStatus != 'holding') {
        timer.cancel();
        return;
      }
      final left = current.secondsLeft ?? 0;
      if (left > 0) {
        setState(() {
          _order = current.copyWith(secondsLeft: left - 1);
        });
      } else {
        timer.cancel();
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted) _loadDetail(silent: true);
        });
      }
    });
  }

  Future<void> _loadDetail({bool silent = false}) async {
    final code = _orderCode;
    if (code == null || code.isEmpty) return;
    if (!silent && mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final detail = await OrderService.getOrderDetail(
        code,
        silentPoll: silent,
      );
      if (!mounted) return;
      setState(() {
        _order = detail;
        _isLoading = false;
        _errorMessage = null;
      });
      _setupCountdown();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        if (_order == null) _errorMessage = e.message;
      });
    }
  }

  Future<void> _handleCancel() async {
    final order = _order;
    if (order == null || _isMutating) return;

    final confirmed = await AppModalDialog.show<bool>(
      context: context,
      type: AppModalType.question,
      title: 'Batalkan Pesanan?',
      message:
          'Pesanan dari ${order.merchantName} akan dibatalkan dan kuota menu akan dikembalikan.',
      primaryButtonText: 'Ya, Batalkan',
      secondaryButtonText: 'Kembali',
      onPrimaryPressed: () => Navigator.pop(context, true),
      onSecondaryPressed: () => Navigator.pop(context, false),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isMutating = true);
    try {
      final updated = await OrderService.cancelOrder(order.orderCode);
      if (!mounted) return;
      setState(() {
        _order = updated;
        _isMutating = false;
      });
      _countdownTimer?.cancel();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Pesanan berhasil dibatalkan.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _isMutating = false);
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
        _loadDetail(silent: true);
      }
    }
  }

  Future<void> _handleComplete() async {
    final order = _order;
    if (order == null || _isMutating) return;

    final confirmed = await AppModalDialog.show<bool>(
      context: context,
      type: AppModalType.question,
      title: 'Pesanan Sudah Diterima?',
      message:
          'Pastikan seluruh menu pesananmu sudah kamu terima dengan lengkap.',
      primaryButtonText: 'Ya, Selesai',
      secondaryButtonText: 'Belum',
      onPrimaryPressed: () => Navigator.pop(context, true),
      onSecondaryPressed: () => Navigator.pop(context, false),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isMutating = true);
    try {
      final updated = await OrderService.completeOrder(order.orderCode);
      if (!mounted) return;
      setState(() {
        _order = updated;
        _isMutating = false;
      });
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Pesanan selesai! Terima kasih telah memesan.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _isMutating = false);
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

  Future<void> _openWhatsApp() async {
    final order = _order;
    if (order == null) return;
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
    final product = await _resolveFirstProduct(order);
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

  Future<ProductModel> _resolveFirstProduct(OrderModel order) async {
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
      merchantSlug: order.merchantSlug,
    );
  }

  Future<void> _reorder() async {
    final order = _order;
    if (order == null) return;
    final product = await _resolveFirstProduct(order);
    if (!mounted) return;
    Navigator.pushNamed(
      context,
      AppRoutes.productDetail,
      arguments: product,
    );
  }

  Future<void> _continuePayment() async {
    final order = _order;
    if (order == null) return;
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
      _loadDetail(silent: true);
    }
  }

  String _formatWibDateTime(DateTime? dt) {
    if (dt == null) return '-';
    final wib = dt.toUtc().add(const Duration(hours: 7));
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'Mei',
      'Jun',
      'Jul',
      'Agu',
      'Sep',
      'Okt',
      'Nov',
      'Des',
    ];
    final hh = wib.hour.toString().padLeft(2, '0');
    final mm = wib.minute.toString().padLeft(2, '0');
    return '${wib.day} ${months[wib.month - 1]} ${wib.year}, $hh:$mm WIB';
  }

  String _formatWibTime(DateTime? dt) {
    if (dt == null) return '';
    final wib = dt.toUtc().add(const Duration(hours: 7));
    final hh = wib.hour.toString().padLeft(2, '0');
    final mm = wib.minute.toString().padLeft(2, '0');
    return '$hh:$mm WIB';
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
          'Detail Pesanan',
          style: AppTextStyles.h3.copyWith(fontSize: 18),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : (_errorMessage != null && _order == null)
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _errorMessage!,
                          textAlign: TextAlign.center,
                          style: AppTextStyles.bodyMedium
                              .copyWith(color: AppColors.danger),
                        ),
                        const SizedBox(height: 12),
                        ElevatedButton(
                          onPressed: _loadDetail,
                          child: const Text('Coba Lagi'),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  color: AppColors.primary,
                  onRefresh: _loadDetail,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildStatusBanner(_order!),
                        if (_order!.status != 'cancelled') ...[
                          const SizedBox(height: 14),
                          _buildProgressTimeline(_order!),
                        ],
                        const SizedBox(height: 14),
                        _buildMerchantAndPickupCard(_order!),
                        const SizedBox(height: 14),
                        _buildItemsAndPaymentCard(_order!),
                        const SizedBox(height: 14),
                        _buildMetadataFooter(_order!),
                      ],
                    ),
                  ),
                ),
      bottomNavigationBar: _order == null ? null : _buildBottomBar(_order!),
    );
  }

  Widget _buildStatusBanner(OrderModel order) {
    Color bg;
    Color border;
    Color fg;
    IconData icon;
    String title;
    String subtitle;

    switch (order.backendStatus) {
      case 'holding':
        bg = AppColors.primarySoft;
        border = AppColors.primary.withValues(alpha: 0.25);
        fg = AppColors.primaryDark;
        icon = Icons.timer_outlined;
        title = order.needsOnlinePayment
            ? 'Menunggu Pembayaran'
            : 'Menunggu Konfirmasi Dapur';
        subtitle = order.needsOnlinePayment
            ? 'Segera selesaikan pembayaran sebelum batas waktu habis.'
            : 'Dapur sedang meninjau pesanan kamu.';
        break;
      case 'confirmed':
        bg = AppColors.blueLight;
        border = AppColors.blue.withValues(alpha: 0.25);
        fg = AppColors.blue;
        icon = Icons.thumb_up_alt_rounded;
        title = 'Pesanan Diterima Dapur';
        subtitle = 'Pembayaran terkonfirmasi & antrean pesanan telah masuk.';
        break;
      case 'cooking':
        bg = AppColors.primarySoft;
        border = AppColors.primary.withValues(alpha: 0.3);
        fg = AppColors.primaryDark;
        icon = Icons.soup_kitchen_rounded;
        title = 'Sedang Dimasak';
        subtitle = 'Pesananmu sedang disiapkan secara segar oleh dapur.';
        break;
      case 'ready':
        bg = AppColors.successLight;
        border = AppColors.success.withValues(alpha: 0.35);
        fg = AppColors.successDark;
        icon = Icons.shopping_bag_rounded;
        title = 'Siap Diambil';
        subtitle = 'Pesananmu siap di titik temu ${order.pickupPointName}.';
        break;
      case 'completed':
        bg = AppColors.successLight;
        border = AppColors.success.withValues(alpha: 0.35);
        fg = AppColors.successDark;
        icon = Icons.check_circle_rounded;
        title = 'Pesanan Selesai';
        subtitle = 'Terima kasih telah memesan melalui KateringKita!';
        break;
      case 'expired':
        bg = AppColors.dangerLight;
        border = AppColors.danger.withValues(alpha: 0.3);
        fg = AppColors.danger;
        icon = Icons.timer_off_rounded;
        title = 'Pesanan Kedaluwarsa';
        subtitle = order.cancelReason ??
            'Batas waktu konfirmasi/pembayaran telah berakhir.';
        break;
      case 'cancelled':
      default:
        bg = AppColors.dangerLight;
        border = AppColors.danger.withValues(alpha: 0.3);
        fg = AppColors.danger;
        icon = Icons.cancel_outlined;
        title = 'Pesanan Dibatalkan';
        subtitle = order.cancelReason ?? 'Pesanan ini telah dibatalkan.';
        break;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: fg, size: 22),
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
                        title,
                        style: AppTextStyles.h4.copyWith(
                          color: fg,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (order.backendStatus == 'holding' &&
                        (order.secondsLeft ?? 0) > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${(order.secondsLeft! ~/ 60).toString().padLeft(2, '0')}:${(order.secondsLeft! % 60).toString().padLeft(2, '0')}',
                          style: TextStyle(
                            color: fg,
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                            fontFeatures: _tabular,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textPrimary,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressTimeline(OrderModel order) {
    final steps = [
      (
        label: 'Dipesan',
        time: _formatWibTime(order.createdAt),
        done: true,
      ),
      (
        label: 'Diterima',
        time: _formatWibTime(order.timeline.confirmedAt),
        done: order.timeline.confirmedAt != null ||
            const ['confirmed', 'cooking', 'ready', 'completed']
                .contains(order.backendStatus),
      ),
      (
        label: 'Dimasak',
        time: _formatWibTime(order.timeline.cookingAt),
        done: order.timeline.cookingAt != null ||
            const ['cooking', 'ready', 'completed']
                .contains(order.backendStatus),
      ),
      (
        label: 'Siap Diambil',
        time: _formatWibTime(order.timeline.readyAt),
        done: order.timeline.readyAt != null ||
            const ['ready', 'completed'].contains(order.backendStatus),
      ),
      (
        label: 'Selesai',
        time: _formatWibTime(order.timeline.completedAt),
        done: order.timeline.completedAt != null ||
            order.backendStatus == 'completed',
      ),
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.cardBorder.withValues(alpha: 0.85)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Progres Pesanan',
            style: AppTextStyles.h4.copyWith(fontSize: 14),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < steps.length; i++) ...[
            Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: steps[i].done
                        ? AppColors.primary
                        : AppColors.secondaryBg,
                    shape: BoxShape.circle,
                    border: steps[i].done
                        ? null
                        : Border.all(color: AppColors.cardBorder),
                  ),
                  child: Icon(
                    steps[i].done ? Icons.check_rounded : Icons.circle,
                    size: steps[i].done ? 13 : 6,
                    color: steps[i].done ? Colors.white : AppColors.textMuted,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    steps[i].label,
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight:
                          steps[i].done ? FontWeight.w700 : FontWeight.w500,
                      color: steps[i].done
                          ? AppColors.textPrimary
                          : AppColors.textMuted,
                      fontSize: 13,
                    ),
                  ),
                ),
                if (steps[i].time.isNotEmpty)
                  Text(
                    steps[i].time,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textSecondary,
                      fontSize: 11.5,
                      fontFeatures: _tabular,
                    ),
                  ),
              ],
            ),
            if (i < steps.length - 1)
              Padding(
                padding: const EdgeInsets.only(left: 10),
                child: Container(
                  width: 2,
                  height: 14,
                  color: steps[i + 1].done
                      ? AppColors.primary
                      : AppColors.cardBorder,
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildMerchantAndPickupCard(OrderModel order) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.cardBorder.withValues(alpha: 0.85)),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              final slug = order.merchantSlug ??
                  CatalogService.slugForVendorName(order.merchantName);
              Navigator.pushNamed(
                context,
                AppRoutes.storeProfile,
                arguments: {
                  'name': order.merchantName,
                  'slug': slug,
                },
              );
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppColors.primarySoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.storefront_rounded,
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
                          order.merchantName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.h4.copyWith(fontSize: 14),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Kunjungi profil dapur',
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w600,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded,
                      color: AppColors.textMuted),
                ],
              ),
            ),
          ),
          if (order.pickupPointName.isNotEmpty) ...[
            Divider(height: 22, color: AppColors.cardBorder),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.location_on_outlined,
                    size: 18, color: AppColors.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Titik Pengambilan',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        order.pickupPointName,
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
          if (order.note != null && order.note!.isNotEmpty) ...[
            Divider(height: 22, color: AppColors.cardBorder),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.sticky_note_2_outlined,
                    size: 18, color: AppColors.textSecondary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Catatan Khusus',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        order.note!,
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildItemsAndPaymentCard(OrderModel order) {
    final hasItems = order.items.isNotEmpty;
    final subtotal = order.subtotal > 0 ? order.subtotal : order.totalPrice;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.cardBorder.withValues(alpha: 0.85)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Rincian Menu & Pembayaran',
            style: AppTextStyles.h4.copyWith(fontSize: 14),
          ),
          const SizedBox(height: 12),
          if (hasItems)
            for (final item in order.items)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: AppColors.primarySoft,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${item.qty}x',
                        style: const TextStyle(
                          color: AppColors.primaryDark,
                          fontWeight: FontWeight.w800,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.menuName,
                            style: AppTextStyles.bodyMedium.copyWith(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                          if (item.options.isNotEmpty)
                            Text(
                              item.options.join(', '),
                              style: AppTextStyles.bodySmall.copyWith(
                                color: AppColors.textSecondary,
                                fontSize: 11,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      AppCurrency.format(item.lineTotal > 0
                          ? item.lineTotal
                          : item.unitPrice * item.qty),
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        fontFeatures: _tabular,
                      ),
                    ),
                  ],
                ),
              )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      '${order.quantity}x ${order.productName}',
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Text(
                    AppCurrency.format(order.totalPrice),
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      fontFeatures: _tabular,
                    ),
                  ),
                ],
              ),
            ),
          Divider(height: 18, color: AppColors.cardBorder),
          _priceRow('Subtotal', AppCurrency.format(subtotal)),
          if (order.discount > 0) ...[
            const SizedBox(height: 6),
            _priceRow('Diskon Promo', '-${AppCurrency.format(order.discount)}',
                valueColor: AppColors.success),
          ],
          if (order.serviceFee > 0) ...[
            const SizedBox(height: 6),
            _priceRow('Biaya Layanan', AppCurrency.format(order.serviceFee)),
          ],
          Divider(height: 20, color: AppColors.cardBorder),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total Pembayaran',
                style: AppTextStyles.h4.copyWith(fontSize: 14.5),
              ),
              Text(
                AppCurrency.format(order.totalPrice),
                style: AppTextStyles.price.copyWith(
                  fontSize: 17,
                  fontFeatures: _tabular,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
                      'Metode Pembayaran',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      order.paymentMethodLabel,
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: order.isPaid
                        ? AppColors.successLight
                        : AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    order.paymentStatusLabel,
                    style: TextStyle(
                      color: order.isPaid
                          ? AppColors.successDark
                          : AppColors.primaryDark,
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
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

  Widget _priceRow(String label, String value, {Color? valueColor}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: AppTextStyles.bodySmall.copyWith(
            color: AppColors.textSecondary,
            fontSize: 12.5,
          ),
        ),
        Text(
          value,
          style: AppTextStyles.bodySmall.copyWith(
            color: valueColor ?? AppColors.textPrimary,
            fontWeight: FontWeight.w600,
            fontSize: 12.5,
            fontFeatures: _tabular,
          ),
        ),
      ],
    );
  }

  Widget _buildMetadataFooter(OrderModel order) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder.withValues(alpha: 0.6)),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Waktu Pemesanan',
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textMuted,
                  fontSize: 11.5,
                ),
              ),
              Text(
                _formatWibDateTime(order.createdAt),
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w600,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'ID Referensi',
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textMuted,
                  fontSize: 11.5,
                ),
              ),
              GestureDetector(
                onTap: () {
                  Clipboard.setData(ClipboardData(text: order.orderCode));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('ID Referensi disalin'),
                      duration: Duration(seconds: 1),
                    ),
                  );
                },
                child: Row(
                  children: [
                    Text(
                      order.orderCode,
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w600,
                        fontSize: 11.5,
                        fontFamily: 'monospace',
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.copy_rounded,
                        size: 13, color: AppColors.textMuted),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget? _buildBottomBar(OrderModel order) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(
          top: BorderSide(color: AppColors.cardBorder.withValues(alpha: 0.7)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          child: _isMutating
              ? const SizedBox(
                  height: 48,
                  child: Center(child: CircularProgressIndicator()),
                )
              : order.needsOnlinePayment
                  ? Row(
                      children: [
                        if (order.canCancel) ...[
                          Expanded(
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                side: BorderSide(color: AppColors.danger),
                                foregroundColor: AppColors.danger,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              onPressed: _handleCancel,
                              child: const Text(
                                'Batalkan',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          flex: 2,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              padding:
                                  const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: _continuePayment,
                            child: const Text(
                              'Lanjutkan Pembayaran',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ],
                    )
                  : order.status == 'active'
                      ? Row(
                          children: [
                            if (order.canCancel) ...[
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  side: BorderSide(color: AppColors.danger),
                                  foregroundColor: AppColors.danger,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 16, vertical: 14),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                onPressed: _handleCancel,
                                child: const Text(
                                  'Batalkan',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                              ),
                              const SizedBox(width: 10),
                            ],
                            Expanded(
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: order.canComplete
                                      ? AppColors.primary
                                      : AppColors.success,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                onPressed: order.canComplete
                                    ? _handleComplete
                                    : _openWhatsApp,
                                icon: Icon(
                                  order.canComplete
                                      ? Icons.check_circle_outline_rounded
                                      : Icons.chat_rounded,
                                  size: 18,
                                ),
                                label: Text(
                                  order.canComplete
                                      ? 'Pesanan Diterima'
                                      : 'Hubungi Dapur via WhatsApp',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700),
                                ),
                              ),
                            ),
                          ],
                        )
                      : (order.status == 'completed' && order.canReview)
                          ? Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      side: const BorderSide(
                                          color: AppColors.primary),
                                      foregroundColor: AppColors.primary,
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 14),
                                      shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(14),
                                      ),
                                    ),
                                    onPressed: _reorder,
                                    child: const Text(
                                      'Pesan Lagi',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  flex: 2,
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primary,
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 14),
                                      shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(14),
                                      ),
                                    ),
                                    onPressed: () async {
                                      final ok = await ReviewOrderSheet.show(
                                        context,
                                        order: order,
                                      );
                                      if (ok && mounted) {
                                        _loadDetail(silent: true);
                                      }
                                    },
                                    icon: const Icon(Icons.star_outline_rounded,
                                        size: 18),
                                    label: const Text(
                                      'Beri Penilaian',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14.5,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            )
                          : SizedBox(
                              width: double.infinity,
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                onPressed: _reorder,
                                child: const Text(
                                  'Pesan Lagi',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                            ),
        ),
      ),
    );
  }
}
