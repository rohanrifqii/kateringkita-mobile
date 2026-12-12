import 'package:flutter/material.dart';

import '../../core/app_colors.dart';
import '../../core/app_routes.dart';
import '../../core/app_text_styles.dart';
import '../../services/api_client.dart';
import '../../widgets/primary_button.dart';

/// Layar informasi ramah pengguna saat koneksi internet terputus atau layanan sedang pemeliharaan.
class ServerOfflineScreen extends StatefulWidget {
  const ServerOfflineScreen({super.key});

  @override
  State<ServerOfflineScreen> createState() => _ServerOfflineScreenState();
}

class _ServerOfflineScreenState extends State<ServerOfflineScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _entranceController;
  late final Animation<double> _fadeAnimation;
  late final Animation<Offset> _slideAnimation;

  bool _retrying = false;
  bool _isMaintenance = false;
  bool _argsParsed = false;

  @override
  void initState() {
    super.initState();
    ApiClient.isOfflineScreenVisible = true;
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    )..forward();
    _fadeAnimation = CurvedAnimation(
      parent: _entranceController,
      curve: Curves.easeOut,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.08),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: Curves.easeOutCubic,
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_argsParsed) return;
    _argsParsed = true;
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map) {
      _isMaintenance = args['isMaintenance'] == true;
    }
  }

  @override
  void dispose() {
    _entranceController.dispose();
    ApiClient.isOfflineScreenVisible = false;
    super.dispose();
  }

  Future<void> _retryConnection() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    final status = await ApiClient.checkBackendStatus();
    if (!mounted) return;
    setState(() => _retrying = false);

    if (status.ok) {
      Navigator.pushNamedAndRemoveUntil(
        context,
        AppRoutes.splash,
        (route) => false,
      );
      return;
    }

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text(
            'Belum ada koneksi internet. Cek Wi-Fi atau paket data kamu lalu coba lagi.',
          ),
          backgroundColor: AppColors.primary,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    AppColors.isDarkMode = isDark;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor:
            isDark ? AppColors.darkBackground : AppColors.background,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
              child: FadeTransition(
                opacity: _fadeAnimation,
                child: SlideTransition(
                  position: _slideAnimation,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Ilustrasi lingkaran berlapis hangat & bersih
                      SizedBox(
                        width: 136,
                        height: 136,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Container(
                              width: 136,
                              height: 136,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppColors.primarySoft.withValues(
                                  alpha: isDark ? 0.16 : 0.75,
                                ),
                              ),
                            ),
                            Container(
                              width: 102,
                              height: 102,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: AppColors.primary.withValues(
                                  alpha: isDark ? 0.22 : 0.14,
                                ),
                              ),
                            ),
                            Container(
                              width: 72,
                              height: 72,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: AppColors.primaryGradient,
                                boxShadow: [
                                  BoxShadow(
                                    color:
                                        AppColors.primary.withValues(alpha: 0.30),
                                    blurRadius: 18,
                                    offset: const Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: Icon(
                                _isMaintenance
                                    ? Icons.handyman_rounded
                                    : Icons.wifi_off_rounded,
                                size: 34,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 28),
                      Text(
                        _isMaintenance
                            ? 'Sedang Dalam Perbaikan'
                            : 'Yah, Koneksi Terputus',
                        textAlign: TextAlign.center,
                        style: AppTextStyles.h2.copyWith(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: isDark
                              ? AppColors.darkTextPrimary
                              : AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 300),
                        child: Text(
                          _isMaintenance
                              ? 'KateringKita sedang ditingkatkan agar makin nyaman digunakan. Silakan coba kembali beberapa saat lagi.'
                              : 'Periksa kembali koneksi Wi-Fi atau paket data kamu, lalu coba muat ulang.',
                          textAlign: TextAlign.center,
                          style: AppTextStyles.bodyMedium.copyWith(
                            color: isDark
                                ? AppColors.darkTextSecondary
                                : AppColors.textSecondary,
                            height: 1.55,
                          ),
                        ),
                      ),
                      const SizedBox(height: 32),
                      PrimaryButton(
                        text: _retrying ? 'Menghubungkan...' : 'Coba Lagi',
                        onPressed: _retrying ? null : _retryConnection,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
