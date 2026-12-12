import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_colors.dart';
import '../core/app_text_styles.dart';
import '../models/vendor_model.dart';
import '../services/api_client.dart';
import '../services/catalog_service.dart';
import '../services/voucher_service.dart';

/// Penyimpan status tampil harian untuk pop-up promo mobile (/popup).
class PromoPopupStore {
  PromoPopupStore._();

  static String _seenDateKey(int popupId) => 'promo_popup_seen_date_$popupId';

  static String _formatDate(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Tampilkan pop-up maksimal 1x per hari dan lewati bila vouchernya sudah diklaim / habis.
  static Future<bool> shouldShowToday(
    PopupDto popup, {
    DateTime? now,
  }) async {
    if (popup.id <= 0 || popup.imageUrl.trim().isEmpty) return false;
    final promo = popup.promo;
    if (promo != null && (promo.claimed || promo.soldOut)) return false;

    try {
      final prefs = await SharedPreferences.getInstance();
      final lastSeen = prefs.getString(_seenDateKey(popup.id));
      final today = _formatDate(now ?? DateTime.now());
      return lastSeen != today;
    } catch (_) {
      return true;
    }
  }

  /// Catat tanggal hari ini agar pop-up yang sama tidak muncul berulang di hari yang sama.
  static Future<void> markShownToday(
    int popupId, {
    DateTime? now,
  }) async {
    if (popupId <= 0) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _seenDateKey(popupId),
        _formatDate(now ?? DateTime.now()),
      );
    } catch (_) {}
  }
}

/// Dialog pop-up promo beranda dengan dukungan klaim voucher langsung.
class PromoPopupDialog extends StatefulWidget {
  final PopupDto popup;
  final Future<VendorPromo> Function(int voucherId)? claimVoucherFn;

  const PromoPopupDialog({
    super.key,
    required this.popup,
    this.claimVoucherFn,
  });

  static Future<void> show(BuildContext context, PopupDto popup) {
    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => PromoPopupDialog(popup: popup),
    );
  }

  @override
  State<PromoPopupDialog> createState() => _PromoPopupDialogState();
}

class _PromoPopupDialogState extends State<PromoPopupDialog> {
  bool _isClaiming = false;
  late bool _isClaimed;

  @override
  void initState() {
    super.initState();
    _isClaimed = widget.popup.promo?.claimed == true;
  }

  Future<void> _claimPromo() async {
    final promo = widget.popup.promo;
    final voucherId = promo?.voucherId;
    if (promo == null || voucherId == null || _isClaiming) return;
    if (_isClaimed) {
      Navigator.pop(context);
      return;
    }

    setState(() => _isClaiming = true);
    try {
      final fn = widget.claimVoucherFn ?? VoucherService.claimVoucher;
      final claimed = await fn(voucherId);
      if (!mounted) return;
      setState(() {
        _isClaiming = false;
        _isClaimed = true;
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
      Navigator.pop(context);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _isClaiming = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: AppColors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _isClaiming = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Gagal mengklaim voucher. Silakan coba lagi.'),
          backgroundColor: AppColors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final popup = widget.popup;
    final promo = popup.promo;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.22),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Stack(
                children: [
                  AspectRatio(
                    aspectRatio: 4 / 3,
                    child: Container(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      child: Image.network(
                        popup.imageUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.local_offer_rounded,
                                size: 48,
                                color: AppColors.primary.withValues(alpha: 0.8),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Promo KateringKita',
                                style: AppTextStyles.bodySmall.copyWith(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Material(
                      color: Colors.black.withValues(alpha: 0.52),
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => Navigator.pop(context),
                        child: const Padding(
                          padding: EdgeInsets.all(6),
                          child: Icon(
                            Icons.close_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      popup.title.isNotEmpty
                          ? popup.title
                          : 'Promo Spesial Hari Ini',
                      style: AppTextStyles.h3.copyWith(
                        fontSize: 16.5,
                        height: 1.3,
                      ),
                    ),
                    if (promo != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppColors.primary.withValues(alpha: 0.28),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primary,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                promo.code,
                                style: AppTextStyles.badge.copyWith(
                                  color: Colors.white,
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
                                    promo.benefitLabel,
                                    style: AppTextStyles.bodyMedium.copyWith(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    promo.displaySubtitle,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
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
                      ),
                    ],
                    const SizedBox(height: 16),
                    if (promo != null && promo.voucherId != null)
                      SizedBox(
                        height: 44,
                        child: ElevatedButton(
                          onPressed: _isClaiming ? null : _claimPromo,
                          style: ElevatedButton.styleFrom(
                            backgroundColor:
                                _isClaimed ? AppColors.success : AppColors.primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            elevation: 0,
                          ),
                          child: _isClaiming
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  _isClaimed
                                      ? 'Voucher Diklaim'
                                      : 'Klaim Voucher',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                  ),
                                ),
                        ),
                      )
                    else
                      SizedBox(
                        height: 44,
                        child: ElevatedButton(
                          onPressed: () => Navigator.pop(context),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            elevation: 0,
                          ),
                          child: const Text(
                            'Tutup',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
