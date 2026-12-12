import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_colors.dart';
import '../core/app_text_styles.dart';

/// Data satu langkah dalam tur panduan interaktif KateringKita.
class TourStepData {
  /// Null berarti kartu sambutan di tengah layar (tanpa sorotan target).
  final GlobalKey? targetKey;
  final IconData icon;
  final String badge;
  final String title;
  final String description;
  final double highlightRadius;
  final EdgeInsets highlightPadding;
  final bool isScrollableTarget;
  final Future<void> Function()? onBeforeShow;
  final List<String>? journeySteps;

  const TourStepData({
    this.targetKey,
    required this.icon,
    required this.badge,
    required this.title,
    required this.description,
    this.highlightRadius = 16,
    this.highlightPadding = const EdgeInsets.all(6),
    this.isScrollableTarget = false,
    this.onBeforeShow,
    this.journeySteps,
  });
}

/// Overlay spotlight coachmark profesional untuk memandu pengguna baru mengenal fitur aplikasi.
class AppOnboardingTourOverlay extends StatefulWidget {
  final List<TourStepData> steps;
  final VoidCallback onFinish;
  final VoidCallback onSkip;
  final String finalButtonLabel;

  const AppOnboardingTourOverlay({
    super.key,
    required this.steps,
    required this.onFinish,
    required this.onSkip,
    this.finalButtonLabel = 'Mulai Jelajah',
  });

  @override
  State<AppOnboardingTourOverlay> createState() =>
      _AppOnboardingTourOverlayState();
}

class _AppOnboardingTourOverlayState extends State<AppOnboardingTourOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _curve;

  int _currentIndex = 0;
  Rect? _previousRect;
  Rect? _currentRect;
  bool _isTransitioning = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
    _curve = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.steps.isEmpty) return;
      _prepareStep(0, isInitial: true);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _prepareStep(int index, {bool isInitial = false}) async {
    if (!mounted || index < 0 || index >= widget.steps.length) return;
    final step = widget.steps[index];

    if (step.onBeforeShow != null) {
      await step.onBeforeShow!();
      if (!mounted) return;
      final frameDone = Completer<void>();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!frameDone.isCompleted) frameDone.complete();
      });
      await frameDone.future;
      if (!mounted) return;
    }

    if (step.isScrollableTarget && step.targetKey?.currentContext != null) {
      try {
        await Scrollable.ensureVisible(
          step.targetKey!.currentContext!,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: 0.15,
        );
      } catch (_) {}
      if (!mounted) return;
    }

    final nextRect = _measureTarget(step);
    setState(() {
      _previousRect = isInitial ? nextRect : _currentRect;
      _currentRect = nextRect;
      _currentIndex = index;
      _isTransitioning = false;
    });
    _controller.forward(from: 0);
  }

  Rect? _measureTarget(TourStepData step) {
    final key = step.targetKey;
    if (key == null) return null;

    final targetObj = key.currentContext?.findRenderObject();
    final overlayObj = context.findRenderObject();
    if (targetObj is! RenderBox ||
        overlayObj is! RenderBox ||
        !targetObj.attached ||
        !overlayObj.attached ||
        !targetObj.hasSize ||
        !overlayObj.hasSize) {
      return null;
    }

    final size = targetObj.size;
    if (size.isEmpty) return null;

    final topLeft = targetObj.localToGlobal(Offset.zero, ancestor: overlayObj);
    final rawRect = topLeft & size;
    final p = step.highlightPadding;
    final inflated = Rect.fromLTRB(
      rawRect.left - p.left,
      rawRect.top - p.top,
      rawRect.right + p.right,
      rawRect.bottom + p.bottom,
    );

    final bounds = Offset.zero & overlayObj.size;
    final maxLeft = (bounds.width - 8.0).clamp(4.0, bounds.width);
    final maxTop = (bounds.height - 8.0).clamp(4.0, bounds.height);
    final clampedLeft = inflated.left.clamp(4.0, maxLeft);
    final clampedTop = inflated.top.clamp(4.0, maxTop);
    final maxRight = (bounds.width - 4.0).clamp(clampedLeft, bounds.width);
    final maxBottom = (bounds.height - 4.0).clamp(clampedTop, bounds.height);
    final clampedRight = inflated.right.clamp(clampedLeft, maxRight);
    final clampedBottom = inflated.bottom.clamp(clampedTop, maxBottom);

    return Rect.fromLTRB(
      clampedLeft,
      clampedTop,
      clampedRight,
      clampedBottom,
    );
  }

  Future<void> _goNext() async {
    if (_isTransitioning) return;
    if (_currentIndex >= widget.steps.length - 1) {
      widget.onFinish();
      return;
    }
    _isTransitioning = true;
    await _prepareStep(_currentIndex + 1);
  }

  Future<void> _goBack() async {
    if (_isTransitioning || _currentIndex <= 0) return;
    _isTransitioning = true;
    await _prepareStep(_currentIndex - 1);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.steps.isEmpty) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final step = widget.steps[_currentIndex];
    final isWelcome = step.targetKey == null;
    final hasWelcome = widget.steps.first.targetKey == null;
    final totalSpotlightSteps =
        hasWelcome ? widget.steps.length - 1 : widget.steps.length;
    final spotlightIndex = hasWelcome ? _currentIndex : _currentIndex + 1;
    final isLastStep = _currentIndex == widget.steps.length - 1;
    final canGoBack = hasWelcome ? _currentIndex > 1 : _currentIndex > 0;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_currentIndex > 0) {
          _goBack();
        } else {
          widget.onSkip();
        }
      },
      child: Material(
        type: MaterialType.transparency,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final height = constraints.maxHeight;
            final safePadding = MediaQuery.paddingOf(context);

            return Stack(
              fit: StackFit.expand,
              children: [
                // Penyerap tap latar belakang agar interaksi terarah ke kartu panduan
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {},
                  child: AnimatedBuilder(
                    animation: _curve,
                    builder: (context, _) {
                      final Rect? activeRect;
                      if (_currentRect == null && _previousRect == null) {
                        activeRect = null;
                      } else if (_previousRect != null && _currentRect != null) {
                        activeRect = Rect.lerp(
                          _previousRect,
                          _currentRect,
                          _curve.value,
                        );
                      } else {
                        activeRect = _currentRect;
                      }

                      return CustomPaint(
                        painter: _SpotlightBackdropPainter(
                          holeRect: activeRect,
                          borderRadius: step.highlightRadius,
                          focusProgress: _currentRect != null ? _curve.value : 0,
                        ),
                      );
                    },
                  ),
                ),

                if (isWelcome)
                  SafeArea(
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 22,
                          vertical: 16,
                        ),
                        child: FadeTransition(
                          opacity: _curve,
                          child: ScaleTransition(
                            scale: Tween<double>(begin: 0.94, end: 1.0)
                                .animate(_curve),
                            child: _buildWelcomeCard(isDark, step),
                          ),
                        ),
                      ),
                    ),
                  )
                else
                  _buildPositionedTooltip(
                    width: width,
                    height: height,
                    safePadding: safePadding,
                    isDark: isDark,
                    step: step,
                    spotlightIndex: spotlightIndex,
                    totalSpotlightSteps: totalSpotlightSteps,
                    canGoBack: canGoBack,
                    isLastStep: isLastStep,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildWelcomeCard(bool isDark, TourStepData step) {
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final borderColor =
        isDark ? AppColors.darkCardBorder : AppColors.lightCardBorder;
    final textPrimary =
        isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 344),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: borderColor.withValues(alpha: 0.85)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.18),
              blurRadius: 28,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                gradient: AppColors.primaryGradient,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.35),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Icon(step.icon, color: Colors.white, size: 28),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.darkPrimarySoft
                    : AppColors.primaryBackground,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                step.badge,
                style: const TextStyle(
                  color: AppColors.primary,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              step.title,
              textAlign: TextAlign.center,
              style: AppTextStyles.h2.copyWith(
                fontSize: 18.5,
                fontWeight: FontWeight.w800,
                color: textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              step.description,
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMedium.copyWith(
                fontSize: 12.8,
                height: 1.45,
                color: textSecondary,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              alignment: WrapAlignment.center,
              children: [
                _featureChip(Icons.restaurant_menu_rounded, 'Menu & Dapur', isDark),
                _featureChip(Icons.auto_awesome_rounded, 'AI Rekomendasi', isDark),
                _featureChip(Icons.receipt_long_rounded, 'Lacak Pesanan', isDark),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                TextButton(
                  onPressed: widget.onSkip,
                  style: TextButton.styleFrom(
                    foregroundColor: textSecondary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  child: const Text(
                    'Lewati',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.30),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: ElevatedButton.icon(
                      onPressed: _goNext,
                      icon: const Icon(
                        Icons.play_arrow_rounded,
                        size: 19,
                        color: Colors.white,
                      ),
                      label: const Text(
                        'Mulai Tur',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _featureChip(IconData icon, String label, bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSecondaryBg : AppColors.lightSecondaryBg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13.5, color: AppColors.primary),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: isDark
                    ? AppColors.darkTextPrimary
                    : AppColors.lightTextPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPositionedTooltip({
    required double width,
    required double height,
    required EdgeInsets safePadding,
    required bool isDark,
    required TourStepData step,
    required int spotlightIndex,
    required int totalSpotlightSteps,
    required bool canGoBack,
    required bool isLastStep,
  }) {
    final targetRect = _currentRect;
    final cardWidth = (width - 36).clamp(240.0, 348.0);
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;

    final cardContent = _buildCoachmarkCard(
      isDark: isDark,
      step: step,
      spotlightIndex: spotlightIndex,
      totalSpotlightSteps: totalSpotlightSteps,
      canGoBack: canGoBack,
      isLastStep: isLastStep,
    );

    if (targetRect == null) {
      return SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: cardWidth),
              child: FadeTransition(opacity: _curve, child: cardContent),
            ),
          ),
        ),
      );
    }

    final left = (targetRect.center.dx - cardWidth / 2)
        .clamp(18.0, width - cardWidth - 18.0);
    final arrowOffsetInCard =
        (targetRect.center.dx - left - 9.0).clamp(20.0, cardWidth - 38.0);

    final spaceBelow = height - safePadding.bottom - targetRect.bottom - 16.0;
    final spaceAbove = targetRect.top - safePadding.top - 16.0;
    final requiredHeight =
        (step.journeySteps != null && step.journeySteps!.isNotEmpty)
            ? 380.0
            : 340.0;
    final bool fitsBelow = spaceBelow >= requiredHeight;
    final bool fitsAbove = spaceAbove >= requiredHeight;
    final bool fitsOneSide = fitsBelow || fitsAbove;
    final bool showBelow =
        fitsOneSide && (fitsBelow && (!fitsAbove || spaceBelow >= spaceAbove || targetRect.center.dy < height * 0.45));

    final double topBound;
    final double bottomBound;
    final Alignment alignment;
    if (!fitsOneSide) {
      topBound = safePadding.top + 16.0;
      bottomBound = safePadding.bottom + 16.0;
      alignment = Alignment.bottomCenter;
    } else if (showBelow) {
      topBound = (targetRect.bottom + 8.0).clamp(
        safePadding.top + 12.0,
        height - safePadding.bottom - 16.0,
      );
      bottomBound = safePadding.bottom + 14.0;
      alignment = Alignment.topCenter;
    } else {
      topBound = safePadding.top + 14.0;
      bottomBound = (height - targetRect.top + 8.0).clamp(
        safePadding.bottom + 12.0,
        height - safePadding.top - 16.0,
      );
      alignment = Alignment.bottomCenter;
    }

    return Positioned(
      left: left,
      width: cardWidth,
      top: topBound,
      bottom: bottomBound,
      child: Align(
        alignment: alignment,
        child: FadeTransition(
          opacity: _curve,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: Offset(0, showBelow ? -0.04 : 0.04),
              end: Offset.zero,
            ).animate(_curve),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (fitsOneSide && showBelow)
                  Padding(
                    padding: EdgeInsets.only(left: arrowOffsetInCard),
                    child: CustomPaint(
                      size: const Size(18, 9),
                      painter: _ArrowPointerPainter(
                        color: surface,
                        pointUp: true,
                      ),
                    ),
                  ),
                Flexible(
                  child: SingleChildScrollView(child: cardContent),
                ),
                if (fitsOneSide && !showBelow)
                  Padding(
                    padding: EdgeInsets.only(left: arrowOffsetInCard),
                    child: CustomPaint(
                      size: const Size(18, 9),
                      painter: _ArrowPointerPainter(
                        color: surface,
                        pointUp: false,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCoachmarkCard({
    required bool isDark,
    required TourStepData step,
    required int spotlightIndex,
    required int totalSpotlightSteps,
    required bool canGoBack,
    required bool isLastStep,
  }) {
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final borderColor =
        isDark ? AppColors.darkCardBorder : AppColors.lightCardBorder;
    final textPrimary =
        isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final textSecondary =
        isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor.withValues(alpha: 0.9)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.16),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.darkPrimarySoft
                      : AppColors.primaryBackground,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  step.badge,
                  style: const TextStyle(
                    color: AppColors.primary,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              InkWell(
                onTap: widget.onSkip,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  child: Text(
                    'Lewati',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: textSecondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: isDark
                      ? AppColors.darkPrimarySoft
                      : AppColors.primaryBackground,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(step.icon, color: AppColors.primary, size: 19),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  step.title,
                  style: AppTextStyles.h4.copyWith(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          Text(
            step.description,
            style: AppTextStyles.bodySmall.copyWith(
              fontSize: 12.8,
              height: 1.48,
              color: textSecondary,
            ),
          ),
          if (step.journeySteps != null && step.journeySteps!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.darkSecondaryBg
                    : AppColors.lightSecondaryBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (int i = 0; i < step.journeySteps!.length; i++) ...[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 16,
                          height: 16,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(
                            color: AppColors.primary,
                            shape: BoxShape.circle,
                          ),
                          child: Text(
                            '${i + 1}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          step.journeySteps![i],
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: textPrimary,
                          ),
                        ),
                      ],
                    ),
                    if (i < step.journeySteps!.length - 1)
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 12,
                        color: textSecondary,
                      ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              for (int i = 1; i <= totalSpotlightSteps; i++) ...[
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: i == spotlightIndex ? 18 : 6,
                  height: 6,
                  margin: const EdgeInsets.only(right: 5),
                  decoration: BoxDecoration(
                    color: i == spotlightIndex
                        ? AppColors.primary
                        : (isDark
                            ? AppColors.darkCardBorder
                            : AppColors.lightCardBorder),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              if (canGoBack) ...[
                OutlinedButton(
                  onPressed: _goBack,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: textPrimary,
                    side: BorderSide(color: borderColor),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'Kembali',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: ElevatedButton(
                  onPressed: _goNext,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          isLastStep ? widget.finalButtonLabel : 'Lanjut',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        isLastStep
                            ? Icons.check_rounded
                            : Icons.arrow_forward_rounded,
                        size: 16,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SpotlightBackdropPainter extends CustomPainter {
  final Rect? holeRect;
  final double borderRadius;
  final double focusProgress;

  const _SpotlightBackdropPainter({
    required this.holeRect,
    required this.borderRadius,
    required this.focusProgress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final fullPath = Path()..addRect(Offset.zero & size);
    final scrimPaint = Paint()..color = const Color(0xC2110E0C);

    if (holeRect == null) {
      canvas.drawPath(fullPath, scrimPaint);
      return;
    }

    final rrect = RRect.fromRectAndRadius(
      holeRect!,
      Radius.circular(borderRadius),
    );
    final holePath = Path()..addRRect(rrect);
    final cutoutPath = Path.combine(
      PathOperation.difference,
      fullPath,
      holePath,
    );
    canvas.drawPath(cutoutPath, scrimPaint);

    if (focusProgress > 0) {
      final glowPaint = Paint()
        ..color = AppColors.primary.withValues(alpha: 0.35 * focusProgress)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);
      canvas.drawRRect(rrect, glowPaint);

      final ringPaint = Paint()
        ..color = AppColors.primary.withValues(alpha: focusProgress)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2;
      canvas.drawRRect(rrect, ringPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _SpotlightBackdropPainter oldDelegate) {
    return oldDelegate.holeRect != holeRect ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.focusProgress != focusProgress;
  }
}

class _ArrowPointerPainter extends CustomPainter {
  final Color color;
  final bool pointUp;

  const _ArrowPointerPainter({
    required this.color,
    required this.pointUp,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final path = Path();
    if (pointUp) {
      path
        ..moveTo(0, size.height)
        ..lineTo(size.width / 2, 0)
        ..lineTo(size.width, size.height)
        ..close();
    } else {
      path
        ..moveTo(0, 0)
        ..lineTo(size.width / 2, size.height)
        ..lineTo(size.width, 0)
        ..close();
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _ArrowPointerPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.pointUp != pointUp;
  }
}
