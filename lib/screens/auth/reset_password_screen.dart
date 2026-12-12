import 'package:flutter/material.dart';

import '../../core/app_colors.dart';
import '../../core/app_routes.dart';
import '../../core/app_text_styles.dart';
import '../../core/password_validator.dart';
import '../../data/auth_repository.dart';
import '../../data/token_store.dart';
import '../../widgets/app_modal_dialog.dart';
import '../../widgets/auth_scaffold.dart';
import '../../widgets/custom_text_field.dart';
import '../../widgets/password_requirements_checklist.dart';
import '../../widgets/primary_button.dart';

class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({super.key});

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final TextEditingController _newController = TextEditingController();
  final TextEditingController _confirmController = TextEditingController();

  bool _obscureNew = true;
  bool _obscureConfirm = true;
  String? _newError;
  String? _confirmError;
  bool _isLoading = false;

  @override
  void dispose() {
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  String? _validateNew(String v) => PasswordValidator.validate(v);

  String? _validateConfirm(String v) {
    if (v.isEmpty) return 'Konfirmasi password wajib diisi';
    if (v != _newController.text) return 'Password tidak sama';
    return null;
  }

  void _backToLogin([String? email]) {
    Navigator.pushNamedAndRemoveUntil(
      context,
      AppRoutes.login,
      (route) => false,
      arguments: email,
    );
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();

    final newError = _validateNew(_newController.text);
    final confirmError = _validateConfirm(_confirmController.text);
    if (newError != null || confirmError != null) {
      setState(() {
        _newError = newError;
        _confirmError = confirmError;
      });
      return;
    }

    setState(() => _isLoading = true);

    // Ambil email dari arguments rute (atau sesi tersimpan)
    final args = ModalRoute.of(context)?.settings.arguments;
    final email = (args is String && args.isNotEmpty)
        ? args.trim()
        : (await TokenStore.readSessionEmail() ?? '');
    if (email.isEmpty) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _newError = 'Email akun tidak ditemukan. Ulangi proses lupa sandi.';
      });
      return;
    }

    // Simpan password baru ke server MySQL lewat OTP
    if (!mounted) return;
    const repo = AuthRepository();
    final apiError = await repo.resetPassword(
      email: email,
      newPassword: _newController.text,
    );

    if (!mounted) return;
    setState(() => _isLoading = false);

    if (apiError != null) {
      setState(() => _newError = apiError);
      return;
    }

    AppModalDialog.showPasswordResetSuccess(
      context,
      onConfirm: () => _backToLogin(email),
    );
  }

  Widget _eyeButton(bool obscure, VoidCallback onTap) {
    return IconButton(
      icon: Icon(
        obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        color: AppColors.textMuted,
        size: 20,
      ),
      onPressed: onTap,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AuthScaffold(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Reset Password',
            style: AppTextStyles.h3.copyWith(
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Enter your new password below. Make sure it is at least 8 characters long.',
            style: AppTextStyles.bodyMedium.copyWith(fontSize: 12.5),
          ),
          const SizedBox(height: 20),
          CustomTextField(
            label: 'New Password',
            hint: 'Enter new password',
            controller: _newController,
            obscureText: _obscureNew,
            suffixIcon: _eyeButton(
              _obscureNew,
              () => setState(() => _obscureNew = !_obscureNew),
            ),
            onChanged: (_) => setState(() {
              _newError = null;
            }),
          ),
          AuthFieldError(_newError),
          const SizedBox(height: 16),
          CustomTextField(
            label: 'Confirm Password',
            hint: 'Re-enter new password',
            controller: _confirmController,
            obscureText: _obscureConfirm,
            suffixIcon: _eyeButton(
              _obscureConfirm,
              () => setState(() => _obscureConfirm = !_obscureConfirm),
            ),
            onChanged: (_) {
              if (_confirmError != null) setState(() => _confirmError = null);
            },
          ),
          AuthFieldError(_confirmError),
          const SizedBox(height: 12),
          PasswordRequirementsChecklist(
            password: _newController.text,
          ),
          const SizedBox(height: 20),
          PrimaryButton(
            text: 'Save New Password',
            isLoading: _isLoading,
            onPressed: _save,
          ),
          const SizedBox(height: 12),
          Center(
            child: TextButton(
              onPressed: () => _backToLogin(),
              child: Text(
                'Cancel and Return to Login',
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.blue,
                  fontWeight: FontWeight.w700,
                  fontSize: 12.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}