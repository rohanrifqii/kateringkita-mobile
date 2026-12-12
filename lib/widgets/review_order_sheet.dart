// Modal bottom sheet interaktif untuk memberi rating (1-5 bintang) & ulasan menu pesanan yang sudah selesai
import 'package:flutter/material.dart';

import '../core/app_colors.dart';
import '../core/app_text_styles.dart';
import '../models/order_model.dart';
import '../services/api_client.dart';
import '../services/order_service.dart';

class ReviewOrderSheet extends StatefulWidget {
  final OrderModel order;

  const ReviewOrderSheet({super.key, required this.order});

  /// Menampilkan form ulasan untuk [order]. Mengembalikan `true` jika ulasan berhasil terkirim ke server.
  static Future<bool> show(
    BuildContext context, {
    required OrderModel order,
  }) async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => ReviewOrderSheet(order: order),
    );
    return result == true;
  }

  @override
  State<ReviewOrderSheet> createState() => _ReviewOrderSheetState();
}

class _ReviewOrderSheetState extends State<ReviewOrderSheet> {
  late OrderModel _order;
  bool _isLoadingItems = false;
  bool _isSubmitting = false;
  String? _errorMessage;

  final List<({int menuId, String menuName})> _uniqueMenus = [];
  final Map<int, int> _ratings = {};
  final Map<int, TextEditingController> _commentControllers = {};

  @override
  void initState() {
    super.initState();
    _order = widget.order;
    if (_order.items.isNotEmpty) {
      _initMenusFromOrder(_order);
    } else {
      _loadOrderItems();
    }
  }

  Future<void> _loadOrderItems() async {
    setState(() {
      _isLoadingItems = true;
      _errorMessage = null;
    });
    try {
      final detail = await OrderService.getOrderDetail(_order.orderCode);
      if (!mounted) return;
      _order = detail;
      _initMenusFromOrder(detail);
      setState(() => _isLoadingItems = false);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoadingItems = false;
        _errorMessage = e.message;
      });
    }
  }

  void _initMenusFromOrder(OrderModel order) {
    final seen = <int>{};
    _uniqueMenus.clear();
    for (final item in order.items) {
      final menuId = item.menuId;
      if (menuId == null || seen.contains(menuId)) continue;
      seen.add(menuId);
      _uniqueMenus.add((menuId: menuId, menuName: item.menuName));
      _ratings.putIfAbsent(menuId, () => 5);
      _commentControllers.putIfAbsent(menuId, () => TextEditingController());
    }
    if (_uniqueMenus.isEmpty && order.firstMenuId != null) {
      final menuId = order.firstMenuId!;
      _uniqueMenus.add((menuId: menuId, menuName: order.productName));
      _ratings[menuId] = 5;
      _commentControllers[menuId] = TextEditingController();
    }
  }

  @override
  void dispose() {
    for (final ctrl in _commentControllers.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  String _ratingDescription(int stars) {
    switch (stars) {
      case 1:
        return 'Sangat Kurang';
      case 2:
        return 'Kurang';
      case 3:
        return 'Cukup';
      case 4:
        return 'Enak';
      case 5:
      default:
        return 'Sangat Enak!';
    }
  }

  Future<void> _submit() async {
    if (_isSubmitting || _uniqueMenus.isEmpty) return;
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final payload = _uniqueMenus
          .map(
            (m) => (
              menuId: m.menuId,
              rating: _ratings[m.menuId] ?? 5,
              comment: _commentControllers[m.menuId]?.text,
            ),
          )
          .toList();

      await OrderService.submitReview(
        orderCode: _order.orderCode,
        items: payload,
      );
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context, true);
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Penilaian berhasil dikirim! Terima kasih atas ulasanmu.',
            ),
            backgroundColor: AppColors.successDark,
            behavior: SnackBarBehavior.floating,
          ),
        );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 16 + bottomInset),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.cardBorder,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Beri Penilaian',
                style: AppTextStyles.h3.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _order.merchantName,
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 14),
              if (_errorMessage != null) ...[
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.dangerLight,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _errorMessage!,
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.danger,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
              if (_isLoadingItems)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 32),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_uniqueMenus.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      'Tidak ada menu yang dapat dinilai pada pesanan ini.',
                      textAlign: TextAlign.center,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: _uniqueMenus.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (_, index) {
                      final menu = _uniqueMenus[index];
                      final currentRating = _ratings[menu.menuId] ?? 5;
                      final ctrl = _commentControllers[menu.menuId]!;

                      return Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.background,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.cardBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              menu.menuName,
                              style: AppTextStyles.h4.copyWith(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                for (var star = 1; star <= 5; star++)
                                  GestureDetector(
                                    onTap: _isSubmitting
                                        ? null
                                        : () {
                                            setState(() {
                                              _ratings[menu.menuId] = star;
                                            });
                                          },
                                    child: Padding(
                                      padding: const EdgeInsets.only(right: 6),
                                      child: Icon(
                                        star <= currentRating
                                            ? Icons.star_rounded
                                            : Icons.star_outline_rounded,
                                        size: 32,
                                        color: star <= currentRating
                                            ? const Color(0xFFF59E0B)
                                            : AppColors.textMuted
                                                .withValues(alpha: 0.5),
                                      ),
                                    ),
                                  ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    _ratingDescription(currentRating),
                                    style: AppTextStyles.bodySmall.copyWith(
                                      color: AppColors.primary,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: ctrl,
                              enabled: !_isSubmitting,
                              maxLength: 500,
                              minLines: 2,
                              maxLines: 3,
                              style: AppTextStyles.bodyMedium.copyWith(
                                fontSize: 13,
                                color: AppColors.textPrimary,
                              ),
                              decoration: InputDecoration(
                                hintText:
                                    'Tulis ulasan tentang rasa, porsi, atau pelayanan (opsional)',
                                hintStyle: AppTextStyles.bodySmall.copyWith(
                                  color: AppColors.textMuted,
                                  fontSize: 12,
                                ),
                                counterText: '',
                                filled: true,
                                fillColor: AppColors.surface,
                                contentPadding: const EdgeInsets.all(12),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide:
                                      BorderSide(color: AppColors.cardBorder),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide:
                                      BorderSide(color: AppColors.cardBorder),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: const BorderSide(
                                    color: AppColors.primary,
                                    width: 1.4,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 16),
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
                  onPressed:
                      (_isLoadingItems || _isSubmitting || _uniqueMenus.isEmpty)
                          ? null
                          : _submit,
                  child: _isSubmitting
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Kirim Penilaian',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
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
