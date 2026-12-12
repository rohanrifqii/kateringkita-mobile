import 'package:flutter/material.dart';

import '../core/app_colors.dart';
import '../core/app_text_styles.dart';
import '../core/password_validator.dart';

/// Indikator interaktif syarat pembuatan password (minimal 8 karakter, 1 huruf kapital, 1 angka, tanpa spasi).
class PasswordRequirementsChecklist extends StatelessWidget {
  final String password;
  final bool isEn;

  const PasswordRequirementsChecklist({
    super.key,
    required this.password,
    this.isEn = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final hasAnyText = password.isNotEmpty;
    final minLenOk = PasswordValidator.hasMinLength(password);
    final upperOk = PasswordValidator.hasUppercase(password);
    final digitOk = PasswordValidator.hasDigit(password);
    final hasSpaceError = hasAnyText && !PasswordValidator.hasNoSpaces(password);
    final noSpaceOk = hasAnyText && !hasSpaceError;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSecondaryBg : AppColors.secondaryBg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildRow(
            label: isEn ? 'At least 8 characters' : 'Minimal 8 karakter',
            met: minLenOk,
            isError: false,
            isDark: isDark,
          ),
          const SizedBox(height: 5),
          _buildRow(
            label: isEn
                ? 'At least 1 uppercase letter (A-Z)'
                : 'Minimal 1 huruf kapital (A-Z)',
            met: upperOk,
            isError: false,
            isDark: isDark,
          ),
          const SizedBox(height: 5),
          _buildRow(
            label:
                isEn ? 'At least 1 number (0-9)' : 'Minimal 1 angka (0-9)',
            met: digitOk,
            isError: false,
            isDark: isDark,
          ),
          const SizedBox(height: 5),
          _buildRow(
            label: isEn
                ? 'No spaces allowed'
                : 'Tidak boleh mengandung spasi',
            met: noSpaceOk,
            isError: hasSpaceError,
            isDark: isDark,
          ),
        ],
      ),
    );
  }

  Widget _buildRow({
    required String label,
    required bool met,
    required bool isError,
    required bool isDark,
  }) {
    final IconData icon;
    final Color color;

    if (isError) {
      icon = Icons.cancel_rounded;
      color = AppColors.danger;
    } else if (met) {
      icon = Icons.check_circle_rounded;
      color = AppColors.success;
    } else {
      icon = Icons.radio_button_unchecked_rounded;
      color = isDark ? AppColors.darkTextMuted : AppColors.lightTextMuted;
    }

    return Row(
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: AppTextStyles.bodySmall.copyWith(
              fontSize: 11.5,
              fontWeight: (met || isError) ? FontWeight.w600 : FontWeight.w500,
              color: isError
                  ? AppColors.danger
                  : (met
                      ? (isDark
                          ? AppColors.darkTextPrimary
                          : AppColors.lightTextPrimary)
                      : (isDark
                          ? AppColors.darkTextSecondary
                          : AppColors.lightTextSecondary)),
            ),
          ),
        ),
      ],
    );
  }
}
