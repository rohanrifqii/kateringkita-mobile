import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/app_colors.dart';
import '../../core/app_router.dart';
import '../../core/app_routes.dart';
import '../../core/app_text_styles.dart';
import '../../data/auth_repository.dart';
import '../../data/liked_store.dart';
import '../../models/user_model.dart';
import '../../services/api_client.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _entranceController;
  late final AnimationController _pulseController;
  late final AnimationController _progressController;

  late final Animation<double> _logoFade;
  late final Animation<double> _logoScale;
  late final Animation<double> _titleFade;
  late final Animation<Offset> _titleSlide;
  late final Animation<double> _subtitleFade;
  late final Animation<Offset> _subtitleSlide;
  late final Animation<double> _barFade;
  late final Animation<double> _pulseCurve;
  late final Animation<double> _progressCurve;

  Timer? _navigationTimer;

  @override
  void initState() {
    super.initState();
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..forward();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);

    _progressController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..forward();

    _logoFade = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.0, 0.55, curve: Curves.easeOut),
    );
    _logoScale = Tween<double>(begin: 0.80, end: 1.0).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: const Interval(0.0, 0.60, curve: Curves.easeOutBack),
      ),
    );
    _titleFade = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.22, 0.72, curve: Curves.easeOut),
    );
    _titleSlide = Tween<Offset>(
      begin: const Offset(0, 0.25),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: const Interval(0.22, 0.72, curve: Curves.easeOutCubic),
      ),
    );
    _subtitleFade = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.36, 0.85, curve: Curves.easeOut),
    );
    _subtitleSlide = Tween<Offset>(
      begin: const Offset(0, 0.25),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _entranceController,
        curve: const Interval(0.36, 0.85, curve: Curves.easeOutCubic),
      ),
    );
    _barFade = CurvedAnimation(
      parent: _entranceController,
      curve: const Interval(0.45, 0.95, curve: Curves.easeOut),
    );
    _pulseCurve = CurvedAnimation(
      parent: _pulseController,
      curve: Curves.easeInOut,
    );
    _progressCurve = CurvedAnimation(
      parent: _progressController,
      curve: Curves.easeInOutCubic,
    );

    _navigationTimer = Timer(const Duration(milliseconds: 2500), () async {
      final status = await ApiClient.checkBackendStatus();
      if (!mounted) return;
      if (!status.ok) {
        _navigateWithFade(AppRoutes.serverOffline);
        return;
      }

      User? user;
      try {
        // Auto-login: token valid di server -> masuk beranda.
        const repo = AuthRepository();
        user = await repo.currentUser();
        if (user == null) {
          await repo.logout();
        } else {
          await LikedStore.fetchFavoritesFromBackend();
        }
      } on ApiException {
        if (!mounted) return;
        _navigateWithFade(AppRoutes.serverOffline);
        return;
      } catch (e) {
        debugPrint('Splash auto-login check failed: $e');
        user = null;
      }
      if (!mounted) return;
      _navigateWithFade(
        user != null ? AppRoutes.mainNav : AppRoutes.login,
      );
    });
  }

  void _navigateWithFade(String routeName, {Object? arguments}) {
    final builder = AppRouter.routes[routeName];
    if (builder == null) {
      Navigator.pushReplacementNamed(context, routeName, arguments: arguments);
      return;
    }
    Navigator.pushReplacement(
      context,
      PageRouteBuilder(
        settings: RouteSettings(name: routeName, arguments: arguments),
        transitionDuration: const Duration(milliseconds: 350),
        pageBuilder: (ctx, animation, secondaryAnimation) => builder(ctx),
        transitionsBuilder: (ctx, animation, secondaryAnimation, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  void dispose() {
    _navigationTimer?.cancel();
    _entranceController.dispose();
    _pulseController.dispose();
    _progressController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: [
            const Spacer(flex: 3),
            // Animated Floating Logo
            FadeTransition(
              opacity: _logoFade,
              child: ScaleTransition(
                scale: _logoScale,
                child: AnimatedBuilder(
                  animation: _pulseCurve,
                  builder: (context, child) {
                    final t = _pulseCurve.value;
                    final dy = lerpDouble(-3.0, 3.0, t) ?? 0.0;
                    final blur = lerpDouble(18.0, 28.0, t) ?? 20.0;
                    final shadowAlpha = lerpDouble(0.24, 0.42, t) ?? 0.32;
                    return Transform.translate(
                      offset: Offset(0, dy),
                      child: Container(
                        width: 90,
                        height: 90,
                        decoration: BoxDecoration(
                          gradient: AppColors.primaryGradient,
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: [
                            BoxShadow(
                              color:
                                  AppColors.primary.withValues(alpha: shadowAlpha),
                              blurRadius: blur,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: child,
                      ),
                    );
                  },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: Image.asset(
                      'assets/images/logo.png',
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => const Icon(
                        Icons.room_service_rounded,
                        size: 46,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            // Animated App Title
            FadeTransition(
              opacity: _titleFade,
              child: SlideTransition(
                position: _titleSlide,
                child: Text(
                  'KateringKita',
                  style: AppTextStyles.h1.copyWith(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            // Animated Subtitle
            FadeTransition(
              opacity: _subtitleFade,
              child: SlideTransition(
                position: _subtitleSlide,
                child: Text(
                  'Simple shopping experience',
                  style: AppTextStyles.bodyMedium.copyWith(
                    color: AppColors.textSecondary,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
            const Spacer(flex: 4),
            // Clean Smooth Gradient Loading Pill
            FadeTransition(
              opacity: _barFade,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 76),
                child: AnimatedBuilder(
                  animation: _progressCurve,
                  builder: (context, child) {
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        height: 5,
                        width: double.infinity,
                        color: AppColors.primarySoft,
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: _progressCurve.value.clamp(0.0, 1.0),
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: AppColors.primaryGradient,
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 44),
          ],
        ),
      ),
    );
  }
}