import 'package:flutter/material.dart';

import '../../core/app_colors.dart';
import '../../core/app_routes.dart';
import '../../core/app_text_styles.dart';
import '../../services/api_client.dart';

class NotificationItem {
  final int id;
  final String title;
  final String message;
  final String time;
  final String category; // 'Pesanan', 'Promo', 'Info'
  final IconData icon;
  final Color iconColor;
  bool isRead;

  NotificationItem({
    required this.id,
    required this.title,
    required this.message,
    required this.time,
    required this.category,
    required this.icon,
    required this.iconColor,
    this.isRead = false,
  });

  factory NotificationItem.fromBackendJson(Map<String, dynamic> json) {
    final type = (json['type'] ?? '').toString();
    String category = 'Info';
    IconData icon = Icons.info_outline_rounded;
    Color iconColor = AppColors.blue;

    if (type == 'order_status' || type == 'chat_message') {
      category = 'Pesanan';
      icon = type == 'chat_message'
          ? Icons.chat_bubble_outline_rounded
          : Icons.check_circle_outline_rounded;
      iconColor = AppColors.success;
    } else if (type == 'promo') {
      category = 'Promo';
      icon = Icons.local_offer_outlined;
      iconColor = AppColors.primary;
    } else if (type == 'moderation') {
      category = 'Info';
      icon = Icons.warning_amber_rounded;
      iconColor = AppColors.warning;
    }

    final createdRaw = (json['created_at'] ?? '').toString();
    final timeLabel = createdRaw.length >= 16
        ? '${createdRaw.substring(0, 10)} ${createdRaw.substring(11, 16)}'
        : createdRaw;

    return NotificationItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      title: (json['title'] ?? 'Notifikasi').toString(),
      message: (json['body'] ?? '').toString(),
      time: timeLabel,
      category: category,
      icon: icon,
      iconColor: iconColor,
      isRead: json['read_at'] != null,
    );
  }
}

class NotificationScreen extends StatefulWidget {
  const NotificationScreen({super.key});

  @override
  State<NotificationScreen> createState() => _NotificationScreenState();
}

class _NotificationScreenState extends State<NotificationScreen> {
  String _selectedCategory = 'Semua';
  List<NotificationItem> _notifications = const [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadNotifications();
  }

  Future<void> _loadNotifications() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    if (!await ApiClient.hasBackendToken()) {
      if (!mounted) return;
      setState(() {
        _notifications = const [];
        _isLoading = false;
      });
      return;
    }
    try {
      final res = await ApiClient.get(
        '/me/notifications',
        query: {'limit': '50'},
      );
      final rawList = res['data'];
      final parsed = (rawList is List)
          ? rawList
              .whereType<Map<String, dynamic>>()
              .map(NotificationItem.fromBackendJson)
              .toList()
          : <NotificationItem>[];
      if (!mounted) return;
      setState(() {
        _notifications = parsed;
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

  List<NotificationItem> get _filteredNotifications {
    if (_selectedCategory == 'Semua') return _notifications;
    return _notifications.where((n) => n.category == _selectedCategory).toList();
  }

  Future<void> _markAllAsRead() async {
    try {
      await ApiClient.post('/me/notifications/read', body: {'all': true});
      if (!mounted) return;
      setState(() {
        for (final n in _notifications) {
          n.isRead = true;
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Semua notifikasi telah ditandai sudah dibaca'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          backgroundColor: AppColors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _markOneAsRead(NotificationItem item) async {
    if (item.isRead) return;
    setState(() => item.isRead = true);
    if (item.id > 0) {
      try {
        await ApiClient.post(
          '/me/notifications/read',
          body: {'ids': [item.id]},
        );
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _filteredNotifications;
    final unreadCount = _notifications.where((n) => !n.isRead).length;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(
          'Notifikasi',
          style: AppTextStyles.h3.copyWith(fontSize: 18),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          if (unreadCount > 0)
            TextButton(
              onPressed: _markAllAsRead,
              child: const Text(
                'Tandai Dibaca',
                style: TextStyle(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          // Filter Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Row(
              children: ['Semua', 'Pesanan', 'Promo', 'Info'].map((cat) {
                final isSelected = _selectedCategory == cat;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: InkWell(
                    onTap: () => setState(() => _selectedCategory = cat),
                    borderRadius: BorderRadius.circular(20),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(
                        color:
                            isSelected ? AppColors.primary : AppColors.surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: isSelected
                              ? AppColors.primary
                              : AppColors.cardBorder,
                        ),
                      ),
                      child: Text(
                        cat,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight:
                              isSelected ? FontWeight.w700 : FontWeight.w500,
                          color: isSelected
                              ? Colors.white
                              : AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),

          // List Notifikasi dari MySQL
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _errorMessage != null
                    ? Center(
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
                                onPressed: _loadNotifications,
                                child: const Text('Coba Lagi'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        color: AppColors.primary,
                        onRefresh: _loadNotifications,
                        child: list.isEmpty
                            ? ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                children: [
                                  SizedBox(
                                    height: 360,
                                    child: Center(
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.notifications_none_rounded,
                                            size: 56,
                                            color: AppColors.textMuted,
                                          ),
                                          const SizedBox(height: 12),
                                          Text(
                                            'Tidak ada notifikasi',
                                            style: AppTextStyles.h4.copyWith(
                                              color: AppColors.textSecondary,
                                              fontSize: 15,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'Belum ada notifikasi di server untuk kategori "$_selectedCategory".',
                                            textAlign: TextAlign.center,
                                            style:
                                                AppTextStyles.bodySmall.copyWith(
                                              color: AppColors.textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : ListView.separated(
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding:
                                    const EdgeInsets.fromLTRB(20, 4, 20, 24),
                                itemCount: list.length,
                                separatorBuilder: (context, index) =>
                                    const SizedBox(height: 10),
                                itemBuilder: (context, index) {
                                  final item = list[index];
                                  return InkWell(
                                    onTap: () {
                                      _markOneAsRead(item);
                                      if (item.category == 'Pesanan') {
                                        Navigator.pushNamed(
                                            context, AppRoutes.orders);
                                      }
                                    },
                                    borderRadius: BorderRadius.circular(16),
                                    child: Container(
                                      padding: const EdgeInsets.all(14),
                                      decoration: BoxDecoration(
                                        color: item.isRead
                                            ? AppColors.surface
                                            : const Color(0xFFFFF9F5),
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                          color: item.isRead
                                              ? AppColors.cardBorder
                                              : AppColors.primary
                                                  .withValues(alpha: 0.35),
                                          width: item.isRead ? 1 : 1.2,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black
                                                .withValues(alpha: 0.02),
                                            blurRadius: 6,
                                            offset: const Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Container(
                                            width: 40,
                                            height: 40,
                                            decoration: BoxDecoration(
                                              color: item.iconColor
                                                  .withValues(alpha: 0.12),
                                              shape: BoxShape.circle,
                                            ),
                                            child: Icon(
                                              item.icon,
                                              color: item.iconColor,
                                              size: 22,
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      child: Text(
                                                        item.title,
                                                        style: AppTextStyles
                                                            .bodyMedium
                                                            .copyWith(
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          fontSize: 13.5,
                                                          color: AppColors
                                                              .textPrimary,
                                                        ),
                                                      ),
                                                    ),
                                                    if (!item.isRead)
                                                      Container(
                                                        width: 8,
                                                        height: 8,
                                                        margin: const EdgeInsets
                                                            .only(left: 6),
                                                        decoration:
                                                            const BoxDecoration(
                                                          color:
                                                              AppColors.primary,
                                                          shape:
                                                              BoxShape.circle,
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                                const SizedBox(height: 4),
                                                Text(
                                                  item.message,
                                                  style: AppTextStyles.bodySmall
                                                      .copyWith(
                                                    color:
                                                        AppColors.textSecondary,
                                                    fontSize: 12,
                                                    height: 1.35,
                                                  ),
                                                ),
                                                const SizedBox(height: 8),
                                                Text(
                                                  item.time,
                                                  style: AppTextStyles.bodySmall
                                                      .copyWith(
                                                    color: AppColors.textMuted,
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w500,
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
                              ),
                      ),
          ),
        ],
      ),
    );
  }
}
