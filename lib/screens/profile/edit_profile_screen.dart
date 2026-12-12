import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_colors.dart';
import '../../core/app_text_styles.dart';
import '../../data/auth_repository.dart';
import '../../models/user_model.dart';
import '../../providers/theme_provider.dart';
import '../../services/api_client.dart';
import '../../services/order_service.dart';

/// Data tambahan profil pengguna yang disimpan di SharedPreferences
class UserProfileExtras {
  final String bio;
  final String gender;
  final String birthDate;
  final String avatarPath; // Cache lokal fallback bila ada

  const UserProfileExtras({
    this.bio = '',
    this.gender = 'Pria',
    this.birthDate = '',
    this.avatarPath = '',
  });

  UserProfileExtras copyWith({
    String? bio,
    String? gender,
    String? birthDate,
    String? avatarPath,
  }) {
    return UserProfileExtras(
      bio: bio ?? this.bio,
      gender: gender ?? this.gender,
      birthDate: birthDate ?? this.birthDate,
      avatarPath: avatarPath ?? this.avatarPath,
    );
  }

  static final SharedPreferencesAsync _prefs = SharedPreferencesAsync();

  static String _scope(String email) {
    if (email.trim().isEmpty) return 'default';
    return email.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_');
  }

  static Future<UserProfileExtras> load(String email) async {
    try {
      final s = _scope(email);
      final bio = await _prefs.getString('prof_bio_$s') ?? '';
      final gender = await _prefs.getString('prof_gender_$s') ?? 'Pria';
      final birthDate = await _prefs.getString('prof_birth_$s') ?? '';
      final avatarPath = await _prefs.getString('prof_avatar_path_$s') ?? '';

      return UserProfileExtras(
        bio: bio,
        gender: gender,
        birthDate: birthDate,
        avatarPath: avatarPath,
      );
    } catch (_) {
      return const UserProfileExtras();
    }
  }

  static Future<void> save(String email, UserProfileExtras data) async {
    try {
      final s = _scope(email);
      await _prefs.setString('prof_bio_$s', data.bio);
      await _prefs.setString('prof_gender_$s', data.gender);
      await _prefs.setString('prof_birth_$s', data.birthDate);
      await _prefs.setString('prof_avatar_path_$s', data.avatarPath);
    } catch (_) {}
  }
}

/// Halaman "Ubah Profil" (Kelola Profil) bergaya Shopee dengan tema KateringKita
class EditProfileScreen extends StatefulWidget {
  final User? initialUser;
  final UserProfileExtras initialExtras;
  final Future<String> Function({String? newEmail, String? currentPassword})?
      requestEmailOtpFn;
  final Future<User?> Function(String code)? verifyEmailOtpFn;

  const EditProfileScreen({
    super.key,
    required this.initialUser,
    required this.initialExtras,
    this.requestEmailOtpFn,
    this.verifyEmailOtpFn,
  });

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  late String _name;
  late String _email;
  late String _phone;
  late bool _isEmailVerified;
  String? _avatarUrl;
  bool _isUploadingAvatar = false;
  late UserProfileExtras _extras;

  @override
  void initState() {
    super.initState();
    _name = widget.initialUser?.fullName ?? '';
    _email = widget.initialUser?.email ?? '';
    _phone = widget.initialUser?.phone ?? '';
    _isEmailVerified = widget.initialUser?.emailVerified ?? false;
    _avatarUrl = widget.initialUser?.avatarUrl;
    _extras = widget.initialExtras;
  }

  /// Sensor nomor HP ala Shopee: **********52
  String _maskPhone(String raw) {
    final clean = raw.trim();
    if (clean.length <= 2) return clean;
    final lastTwo = clean.substring(clean.length - 2);
    return '**********$lastTwo';
  }

  /// Sensor email ala Shopee: a**************m@gmail.com
  String _maskEmail(String raw) {
    final clean = raw.trim();
    final parts = clean.split('@');
    if (parts.length != 2) return clean;
    final local = parts[0];
    final domain = parts[1];
    if (local.length <= 2) {
      return '${local[0]}***@$domain';
    }
    final first = local[0];
    final last = local[local.length - 1];
    return '$first************$last@$domain';
  }

  Future<void> _saveExtrasOnly() async {
    if (_email.trim().isNotEmpty) {
      await UserProfileExtras.save(_email, _extras);
    }
  }

  Future<void> _persistNameChange(String newName) async {
    const repo = AuthRepository();
    if (_email.trim().isNotEmpty) {
      final updated = await repo.updateProfile(
        oldEmail: _email,
        fullName: newName,
        phone: _phone,
        newEmail: _email,
      );
      if (mounted) {
        setState(() {
          _name = updated?.fullName.isNotEmpty == true ? updated!.fullName : newName;
        });
      }
      await UserProfileExtras.save(_email, _extras);
    } else if (mounted) {
      setState(() => _name = newName);
    }
  }

  void _showSuccessToast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.check_circle_rounded,
                color: Colors.white, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style:
                    const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        backgroundColor: AppColors.primary,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  void _showErrorToast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.error_outline_rounded,
                color: Colors.white, size: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style:
                    const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        backgroundColor: AppColors.danger,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  // ---------------- MODAL EDIT TIAP FIELD ----------------

  String _contentTypeFromPath(String path) {
    final lower = path.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }

  Future<void> _pickAndSaveImage(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final pickedFile = await picker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 800,
        maxHeight: 800,
      );
      if (pickedFile == null) return;

      final bytes = await pickedFile.readAsBytes();
      final contentType = _contentTypeFromPath(pickedFile.path);

      if (!mounted) return;
      setState(() => _isUploadingAvatar = true);

      final updated = await AuthRepository.uploadProfileAvatar(
        bytes: bytes,
        contentType: contentType,
      );

      if (!mounted) return;
      setState(() {
        _avatarUrl = updated?.avatarUrl;
        _extras = _extras.copyWith(avatarPath: '');
      });
      await _saveExtrasOnly();
      _showSuccessToast('Foto profil berhasil diunggah & diperbarui!');
    } on ApiException catch (e) {
      _showErrorToast(e.message);
    } catch (e) {
      _showErrorToast(
        'Gagal mengunggah foto profil. Pastikan kamera/galeri dan internet tersedia.',
      );
    } finally {
      if (mounted) {
        setState(() => _isUploadingAvatar = false);
      }
    }
  }

  void _showAvatarPickerSheet() {
    final hasRemotePhoto = _avatarUrl != null && _avatarUrl!.isNotEmpty;
    final hasLocalPhoto = _extras.avatarPath.isNotEmpty &&
        (_extras.avatarPath.startsWith('data:image/') ||
            (!kIsWeb && File(_extras.avatarPath).existsSync()));
    final hasCustomPhoto = hasRemotePhoto || hasLocalPhoto;

    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Ubah Foto Profil',
                      style: AppTextStyles.h3.copyWith(
                        fontSize: 17,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: AppColors.textSecondary,
                      ),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                // Opsi 1: Upload dari Galeri HP
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: CircleAvatar(
                    backgroundColor: AppColors.primarySoft,
                    child: const Icon(
                      Icons.photo_library_rounded,
                      color: AppColors.primary,
                      size: 20,
                    ),
                  ),
                  title: Text(
                    'Pilih Foto dari Galeri',
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    'Unggah foto profil dari penyimpanan HP kamu',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textSecondary,
                      fontSize: 11.5,
                    ),
                  ),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.textMuted,
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _pickAndSaveImage(ImageSource.gallery);
                  },
                ),
                Divider(height: 1, color: AppColors.divider),
                // Opsi 2: Ambil Foto dari Kamera
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: CircleAvatar(
                    backgroundColor: AppColors.blueLight,
                    child: const Icon(
                      Icons.camera_alt_rounded,
                      color: AppColors.blue,
                      size: 20,
                    ),
                  ),
                  title: Text(
                    'Ambil Foto dari Kamera',
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    'Gunakan kamera langsung untuk foto profil baru',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textSecondary,
                      fontSize: 11.5,
                    ),
                  ),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.textMuted,
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _pickAndSaveImage(ImageSource.camera);
                  },
                ),
                Divider(height: 1, color: AppColors.divider),
                // Opsi 3: Gunakan Avatar Inisial Nama (Default)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: CircleAvatar(
                    backgroundColor: AppColors.secondaryBg,
                    child: Icon(
                      Icons.text_fields_rounded,
                      color: AppColors.textSecondary,
                      size: 20,
                    ),
                  ),
                  title: Text(
                    'Gunakan Avatar Inisial Nama',
                    style: AppTextStyles.bodyMedium.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  trailing: !hasCustomPhoto
                      ? const Icon(
                          Icons.check_circle_rounded,
                          color: AppColors.primary,
                        )
                      : null,
                  onTap: () async {
                    Navigator.pop(ctx);
                    if (!hasCustomPhoto) return;
                    try {
                      if (hasRemotePhoto) {
                        setState(() => _isUploadingAvatar = true);
                        await AuthRepository.clearProfileAvatar();
                      }
                      if (!mounted) return;
                      setState(() {
                        _avatarUrl = null;
                        _extras = _extras.copyWith(avatarPath: '');
                      });
                      await _saveExtrasOnly();
                      _showSuccessToast('Avatar diubah ke inisial nama');
                    } on ApiException catch (e) {
                      _showErrorToast(e.message);
                    } finally {
                      if (mounted) {
                        setState(() => _isUploadingAvatar = false);
                      }
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showEditTextSheet({
    required String title,
    required String label,
    required String initialValue,
    required String hint,
    int maxLines = 1,
    bool allowEmpty = false,
    required Future<void> Function(String newValue) onSave,
  }) async {
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _EditTextSheet(
        title: title,
        label: label,
        initialValue: initialValue,
        hint: hint,
        maxLines: maxLines,
        allowEmpty: allowEmpty,
      ),
    );
    if (result == null || (!allowEmpty && result.isEmpty) || !mounted) return;
    await onSave(result);
  }

  void _showGenderPickerSheet() {
    final genders = ['Pria', 'Wanita'];
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Pilih Jenis Kelamin',
                      style: AppTextStyles.h3.copyWith(fontSize: 17),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ...genders.map((g) {
                  final selected = _extras.gender == g;
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    title: Text(
                      g,
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color:
                            selected ? AppColors.primary : AppColors.textPrimary,
                      ),
                    ),
                    trailing: selected
                        ? const Icon(Icons.check_circle_rounded,
                            color: AppColors.primary)
                        : null,
                    onTap: () async {
                      setState(() {
                        _extras = _extras.copyWith(gender: g);
                      });
                      Navigator.pop(ctx);
                      await _saveExtrasOnly();
                      _showSuccessToast('Jenis kelamin diperbarui ke $g');
                    },
                  );
                }),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(2005, 5, 15),
      firstDate: DateTime(1970),
      lastDate: DateTime(now.year - 10, 12, 31),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.fromSeed(
              seedColor: AppColors.primary,
              primary: AppColors.primary,
              brightness: Theme.of(context).brightness == Brightness.dark
                  ? Brightness.dark
                  : Brightness.light,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      const months = [
        'Januari',
        'Februari',
        'Maret',
        'April',
        'Mei',
        'Juni',
        'Juli',
        'Agustus',
        'September',
        'Oktober',
        'November',
        'Desember'
      ];
      final formatted =
          '${picked.day.toString().padLeft(2, '0')} ${months[picked.month - 1]} ${picked.year}';
      setState(() {
        _extras = _extras.copyWith(birthDate: formatted);
      });
      await _saveExtrasOnly();
      _showSuccessToast('Tanggal lahir disimpan: $formatted');
    }
  }

  /// Sheet Verifikasi / Ubah Email menggunakan kode OTP 6 digit asli dari backend SMTP
  Future<void> _showEmailVerificationSheet() async {
    final verifiedUser = await showModalBottomSheet<User>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _EmailVerificationSheet(
        initialEmail: _email,
        initialVerified: _isEmailVerified,
        onRequestOtp: widget.requestEmailOtpFn,
        onVerifyOtp: widget.verifyEmailOtpFn,
      ),
    );

    if (verifiedUser == null || !mounted) return;
    final prevEmail = _email;
    final nextEmail =
        verifiedUser.email.isNotEmpty ? verifiedUser.email : prevEmail;
    setState(() {
      _email = nextEmail;
      _isEmailVerified = verifiedUser.emailVerified;
      if (verifiedUser.avatarUrl != null) {
        _avatarUrl = verifiedUser.avatarUrl;
      }
    });
    if (nextEmail != prevEmail) {
      await UserProfileExtras.save(nextEmail, _extras);
    } else {
      await _saveExtrasOnly();
    }
    if (!mounted) return;
    _showSuccessToast('Alamat email berhasil diverifikasi!');
  }

  /// Sheet Ubah No. Handphone / WhatsApp Login langsung ke PATCH /me (tanpa OTP palsu)
  Future<void> _showPhoneEditSheet() async {
    final updatedPhone = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _PhoneEditSheet(
        initialPhone: _phone,
        currentEmail: _email,
        currentName: _name,
      ),
    );

    if (updatedPhone == null || updatedPhone.isEmpty || !mounted) return;
    setState(() => _phone = updatedPhone);
    _showSuccessToast('No. Handphone berhasil diperbarui!');
  }

  // ---------------- BUILD UI ALA SHOPEE (DENGAN TEMA KATERINGKITA) ----------------

  @override
  Widget build(BuildContext context) {
    final isDark = context.watch<ThemeProvider>().isDarkMode;
    AppColors.isDarkMode = isDark;
    final cleanBioSingleLine = _extras.bio.replaceAll('\n', ' • ').trim();

    return Scaffold(
      backgroundColor: isDark ? AppColors.darkBackground : AppColors.background,
      appBar: AppBar(
        backgroundColor: isDark ? AppColors.darkSurface : AppColors.surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_rounded,
            color: AppColors.primary,
            size: 24,
          ),
          onPressed: () => Navigator.pop(context, true),
        ),
        title: Text(
          'Ubah Profil',
          style: AppTextStyles.h3.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(
            height: 1,
            color: (isDark ? AppColors.darkCardBorder : AppColors.cardBorder)
                .withValues(alpha: 0.6),
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          child: Column(
            children: [
              // 1. Kartu Avatar Atas (Persis Referensi Shopee)
              GestureDetector(
                onTap: _showAvatarPickerSheet,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 22),
                  decoration: BoxDecoration(
                    color: isDark ? AppColors.darkSurface : AppColors.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: (isDark
                              ? AppColors.darkCardBorder
                              : AppColors.cardBorder)
                          .withValues(alpha: 0.65),
                    ),
                  ),
                  child: Column(
                    children: [
                      _buildAvatarCircle(),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.edit_square,
                            size: 16,
                            color: isDark
                                ? AppColors.darkTextSecondary
                                : AppColors.textSecondary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Ubah',
                            style: AppTextStyles.bodyMedium.copyWith(
                              color: isDark
                                  ? AppColors.darkTextSecondary
                                  : AppColors.textSecondary,
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // 2. Kartu Grup: Nama & Bio
              _buildGroupCard([
                _buildShopeeRow(
                  label: 'Nama',
                  value: _name,
                  onTap: () => _showEditTextSheet(
                    title: 'Ubah Nama',
                    label: 'Nama Lengkap',
                    initialValue: _name,
                    hint: 'Masukkan nama lengkapmu',
                    onSave: (val) async {
                      try {
                        await _persistNameChange(val);
                        _showSuccessToast('Nama berhasil diperbarui');
                      } on ApiException catch (e) {
                        _showErrorToast(e.message);
                      }
                    },
                  ),
                ),
                _buildDivider(),
                _buildShopeeRow(
                  label: 'Bio',
                  value: cleanBioSingleLine.isEmpty
                      ? 'Atur Sekarang'
                      : cleanBioSingleLine,
                  isPlaceholder: cleanBioSingleLine.isEmpty,
                  isAccentAction: cleanBioSingleLine.isEmpty,
                  onTap: () => _showEditTextSheet(
                    title: 'Ubah Bio Profil',
                    label: 'Bio / Status Kampus',
                    initialValue: _extras.bio,
                    hint: 'Cth: Mahasiswa\nUniversitas Brawijaya',
                    maxLines: 2,
                    allowEmpty: true,
                    onSave: (val) async {
                      setState(() => _extras = _extras.copyWith(bio: val));
                      await _saveExtrasOnly();
                      _showSuccessToast(
                        val.isEmpty ? 'Bio dikosongkan' : 'Bio berhasil diperbarui',
                      );
                    },
                  ),
                ),
              ]),
              const SizedBox(height: 14),

              // 3. Kartu Grup: Jenis Kelamin & Tanggal Lahir
              _buildGroupCard([
                _buildShopeeRow(
                  label: 'Jenis Kelamin',
                  value: _extras.gender.isEmpty
                      ? 'Atur Sekarang'
                      : _extras.gender,
                  isPlaceholder: _extras.gender.isEmpty,
                  onTap: _showGenderPickerSheet,
                ),
                _buildDivider(),
                _buildShopeeRow(
                  label: 'Tanggal Lahir',
                  value: _extras.birthDate.isEmpty
                      ? 'Atur Sekarang'
                      : _extras.birthDate,
                  isAccentAction: _extras.birthDate.isEmpty,
                  onTap: _pickBirthDate,
                ),
              ]),
              const SizedBox(height: 14),

              // 4. Kartu Grup: No. Handphone (WhatsApp) & Email (verifikasi asli ke backend)
              _buildGroupCard([
                _buildShopeeRow(
                  label: 'No. Handphone',
                  value: _phone.trim().isEmpty
                      ? 'Atur Sekarang'
                      : _maskPhone(_phone),
                  isPlaceholder: _phone.trim().isEmpty,
                  isAccentAction: _phone.trim().isEmpty,
                  onTap: _showPhoneEditSheet,
                ),
                _buildDivider(),
                _buildShopeeRow(
                  label: 'Email',
                  value: _email.trim().isEmpty
                      ? 'Atur Sekarang'
                      : _maskEmail(_email),
                  isPlaceholder: _email.trim().isEmpty,
                  isAccentAction: _email.trim().isEmpty,
                  badgeText: _isEmailVerified ? 'Terverifikasi' : 'Verifikasi',
                  badgeVerified: _isEmailVerified,
                  onTap: _showEmailVerificationSheet,
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInitialAvatar({double size = 82, double fontSize = 30}) {
    final initial =
        _name.trim().isNotEmpty ? _name.trim()[0].toUpperCase() : 'U';
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.primarySoft,
        shape: BoxShape.circle,
        border: Border.all(
          color: AppColors.primary.withValues(alpha: 0.3),
          width: 1.5,
        ),
      ),
      child: Center(
        child: Text(
          initial,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w800,
            color: AppColors.primary,
          ),
        ),
      ),
    );
  }

  Widget _buildAvatarCircle() {
    Widget avatarWidget = _buildInitialAvatar();

    if (_avatarUrl != null && _avatarUrl!.isNotEmpty) {
      avatarWidget = Container(
        width: 82,
        height: 82,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: AppColors.primary, width: 2),
        ),
        child: ClipOval(
          child: Image.network(
            _avatarUrl!,
            width: 82,
            height: 82,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) =>
                _buildInitialAvatar(),
          ),
        ),
      );
    } else if (_extras.avatarPath.startsWith('data:image/')) {
      try {
        final bytes = base64Decode(_extras.avatarPath.split(',').last);
        avatarWidget = Container(
          width: 82,
          height: 82,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.primary, width: 2),
          ),
          child: ClipOval(
            child: Image.memory(
              bytes,
              width: 82,
              height: 82,
              fit: BoxFit.cover,
            ),
          ),
        );
      } catch (_) {}
    } else if (!kIsWeb && _extras.avatarPath.isNotEmpty) {
      final file = File(_extras.avatarPath);
      if (file.existsSync()) {
        avatarWidget = Container(
          width: 82,
          height: 82,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.primary, width: 2),
          ),
          child: ClipOval(
            child: Image.file(
              file,
              width: 82,
              height: 82,
              fit: BoxFit.cover,
            ),
          ),
        );
      }
    }

    if (!_isUploadingAvatar) return avatarWidget;

    return Stack(
      alignment: Alignment.center,
      children: [
        avatarWidget,
        Container(
          width: 82,
          height: 82,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.black.withValues(alpha: 0.45),
          ),
          child: const Center(
            child: SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildGroupCard(List<Widget> children) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: (isDark ? AppColors.darkCardBorder : AppColors.cardBorder)
              .withValues(alpha: 0.65),
        ),
      ),
      child: Column(children: children),
    );
  }

  Widget _buildDivider() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Divider(
      height: 1,
      thickness: 1,
      indent: 16,
      endIndent: 16,
      color: (isDark ? AppColors.darkDivider : AppColors.cardBorder)
          .withValues(alpha: 0.5),
    );
  }

  Widget _buildShopeeRow({
    required String label,
    required String value,
    bool isPlaceholder = false,
    bool isAccentAction = false,
    String? badgeText,
    bool badgeVerified = false,
    required VoidCallback onTap,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        child: Row(
          children: [
            Text(
              label,
              style: AppTextStyles.bodyMedium.copyWith(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color:
                    isDark ? AppColors.darkTextPrimary : AppColors.textPrimary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Flexible(
                    child: Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: AppTextStyles.bodyMedium.copyWith(
                        fontSize: 13.5,
                        fontWeight: isAccentAction
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: isAccentAction
                            ? AppColors.primary
                            : (isPlaceholder
                                ? (isDark
                                    ? AppColors.darkTextMuted
                                    : AppColors.textMuted)
                                : (isDark
                                    ? AppColors.darkTextPrimary
                                    : AppColors.textPrimary)),
                      ),
                    ),
                  ),
                  if (badgeText != null) ...[
                    const SizedBox(width: 8),
                    if (badgeVerified)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF143823)
                              : const Color(0xFFDCFCE7),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          badgeText,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? const Color(0xFF4ADE80)
                                : const Color(0xFF16A34A),
                          ),
                        ),
                      )
                    else
                      Text(
                        badgeText,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primary,
                        ),
                      ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: isDark ? AppColors.darkTextMuted : AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

class _EditTextSheet extends StatefulWidget {
  final String title;
  final String label;
  final String initialValue;
  final String hint;
  final int maxLines;
  final bool allowEmpty;

  const _EditTextSheet({
    required this.title,
    required this.label,
    required this.initialValue,
    required this.hint,
    required this.maxLines,
    this.allowEmpty = false,
  });

  @override
  State<_EditTextSheet> createState() => _EditTextSheetState();
}

class _EditTextSheetState extends State<_EditTextSheet> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(widget.title, style: AppTextStyles.h3.copyWith(fontSize: 17)),
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 20),
                onPressed: () {
                  FocusScope.of(context).unfocus();
                  Navigator.pop(context);
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ctrl,
            autofocus: true,
            maxLines: widget.maxLines,
            decoration: InputDecoration(
              labelText: widget.label,
              hintText: widget.hint,
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () {
                final val = _ctrl.text.trim();
                if (!widget.allowEmpty && val.isEmpty) return;
                FocusScope.of(context).unfocus();
                Navigator.pop(context, val);
              },
              child: const Text(
                'Simpan',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmailVerificationSheet extends StatefulWidget {
  final String initialEmail;
  final bool initialVerified;
  final Future<String> Function({String? newEmail, String? currentPassword})?
      onRequestOtp;
  final Future<User?> Function(String code)? onVerifyOtp;

  const _EmailVerificationSheet({
    required this.initialEmail,
    required this.initialVerified,
    this.onRequestOtp,
    this.onVerifyOtp,
  });

  @override
  State<_EmailVerificationSheet> createState() =>
      _EmailVerificationSheetState();
}

class _EmailVerificationSheetState extends State<_EmailVerificationSheet> {
  late final TextEditingController _emailCtrl;
  late final TextEditingController _passwordCtrl;
  late final TextEditingController _otpCtrl;
  bool _otpSent = false;
  bool _isSending = false;
  bool _isVerifying = false;
  bool _requirePasswordField = false;
  bool _obscurePwd = true;
  String? _errorMsg;
  String? _infoMsg;

  @override
  void initState() {
    super.initState();
    _emailCtrl = TextEditingController(text: widget.initialEmail);
    _passwordCtrl = TextEditingController();
    _otpCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
  }

  bool get _isChangingEmail {
    final currentLower = widget.initialEmail.trim().toLowerCase();
    final typedLower = _emailCtrl.text.trim().toLowerCase();
    return typedLower.isNotEmpty && typedLower != currentLower;
  }

  Future<void> _handleSendOtp() async {
    final target = _emailCtrl.text.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(target)) {
      setState(() {
        _errorMsg = 'Masukkan alamat email yang valid.';
      });
      return;
    }
    if (_requirePasswordField && _passwordCtrl.text.isEmpty) {
      setState(() {
        _errorMsg = 'Masukkan kata sandi saat ini terlebih dahulu.';
      });
      return;
    }

    setState(() {
      _isSending = true;
      _errorMsg = null;
    });

    try {
      final requestFn =
          widget.onRequestOtp ?? AuthRepository.requestEmailVerificationOtp;
      final sentTo = await requestFn(
        newEmail: _isChangingEmail ? target : null,
        currentPassword:
            _passwordCtrl.text.isNotEmpty ? _passwordCtrl.text : null,
      );
      if (!mounted) return;
      setState(() {
        _otpSent = true;
        _isSending = false;
        _errorMsg = null;
        _infoMsg =
            'Kode OTP 6 digit telah dikirim ke $sentTo. Periksa kotak masuk atau folder spam (berlaku 10 menit).';
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      final lowerMsg = e.message.toLowerCase();
      setState(() {
        _isSending = false;
        _errorMsg = e.message;
        if (lowerMsg.contains('sandi') || lowerMsg.contains('password')) {
          _requirePasswordField = true;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSending = false;
        _errorMsg =
            'Gagal mengirim kode OTP. Periksa koneksi internet dan coba lagi.';
      });
    }
  }

  Future<void> _handleVerifyOtp() async {
    final code = _otpCtrl.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() {
        _errorMsg = 'Masukkan 6 digit angka kode OTP dari email.';
      });
      return;
    }

    setState(() {
      _isVerifying = true;
      _errorMsg = null;
    });

    try {
      final verifyFn =
          widget.onVerifyOtp ?? AuthRepository.verifyEmailVerificationOtp;
      final updated = await verifyFn(code);
      if (!mounted) return;
      final fallbackEmail = _emailCtrl.text.trim().toLowerCase();
      final resultUser = updated ??
          User(
            id: 0,
            fullName: '',
            email: fallbackEmail,
            phone: '',
            emailVerified: true,
          );
      FocusScope.of(context).unfocus();
      Navigator.pop(context, resultUser);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isVerifying = false;
        _errorMsg = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isVerifying = false;
        _errorMsg = 'Gagal memverifikasi kode OTP. Silakan coba lagi.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final showVerifiedBadge = widget.initialVerified && !_isChangingEmail;

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Alamat Email & Verifikasi',
                    style: AppTextStyles.h3.copyWith(fontSize: 17),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () {
                    FocusScope.of(context).unfocus();
                    Navigator.pop(context);
                  },
                ),
              ],
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 4,
              ),
              decoration: BoxDecoration(
                color: showVerifiedBadge
                    ? const Color(0xFFDCFCE7)
                    : const Color(0xFFFFF1E8),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    showVerifiedBadge
                        ? Icons.verified_rounded
                        : Icons.info_outline_rounded,
                    size: 14,
                    color: showVerifiedBadge
                        ? const Color(0xFF16A34A)
                        : AppColors.primary,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    showVerifiedBadge
                        ? 'Status: Terverifikasi'
                        : 'Status: Belum Diverifikasi',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: showVerifiedBadge
                          ? const Color(0xFF16A34A)
                          : AppColors.primary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _emailCtrl,
              keyboardType: TextInputType.emailAddress,
              onChanged: (_) => setState(() {
                _errorMsg = null;
              }),
              decoration: const InputDecoration(
                labelText: 'Alamat Email',
                hintText: 'Cth: nama@student.ub.ac.id',
              ),
            ),
            if (_isChangingEmail || _requirePasswordField) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _passwordCtrl,
                obscureText: _obscurePwd,
                onChanged: (_) => setState(() {
                  _errorMsg = null;
                }),
                decoration: InputDecoration(
                  labelText: 'Kata Sandi Saat Ini',
                  hintText: 'Diperlukan untuk mengganti email akun',
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePwd
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                      size: 18,
                    ),
                    onPressed: () => setState(() {
                      _obscurePwd = !_obscurePwd;
                    }),
                  ),
                ),
              ),
            ],
            if (_infoMsg != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFBFDBFE)),
                ),
                child: Text(
                  _infoMsg!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF1E40AF),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            if (_errorMsg != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.dangerLight,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _errorMsg!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            if (_otpSent) ...[
              const SizedBox(height: 14),
              TextField(
                controller: _otpCtrl,
                keyboardType: TextInputType.number,
                maxLength: 6,
                onChanged: (_) => setState(() {
                  _errorMsg = null;
                }),
                decoration: const InputDecoration(
                  labelText: 'Kode Verifikasi OTP (6 Digit)',
                  hintText: 'Masukkan 6 digit kode dari email',
                  counterText: '',
                ),
              ),
            ],
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(color: AppColors.primary),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed:
                        (_isSending || _isVerifying) ? null : _handleSendOtp,
                    child: _isSending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.primary,
                            ),
                          )
                        : Text(
                            _otpSent
                                ? 'Kirim Ulang Kode'
                                : 'Kirim Kode OTP ke Email',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                  ),
                ),
                if (_otpSent) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: (_isSending || _isVerifying)
                          ? null
                          : _handleVerifyOtp,
                      child: _isVerifying
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text(
                              'Verifikasi Kode',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PhoneEditSheet extends StatefulWidget {
  final String initialPhone;
  final String currentEmail;
  final String currentName;

  const _PhoneEditSheet({
    required this.initialPhone,
    required this.currentEmail,
    required this.currentName,
  });

  @override
  State<_PhoneEditSheet> createState() => _PhoneEditSheetState();
}

class _PhoneEditSheetState extends State<_PhoneEditSheet> {
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _passwordCtrl;
  bool _isSaving = false;
  bool _requirePasswordField = false;
  bool _obscurePwd = true;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _phoneCtrl = TextEditingController(text: widget.initialPhone);
    _passwordCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleSavePhone() async {
    final normalized =
        OrderService.normalizePhoneForBackend(_phoneCtrl.text.trim());
    if (normalized == null) {
      setState(() {
        _errorMsg =
            'Nomor handphone harus diawali 08 dan terdiri dari 10–13 digit angka.';
      });
      return;
    }
    if (normalized == widget.initialPhone.trim()) {
      FocusScope.of(context).unfocus();
      Navigator.pop(context);
      return;
    }
    if (_requirePasswordField && _passwordCtrl.text.isEmpty) {
      setState(() {
        _errorMsg =
            'Masukkan kata sandi saat ini untuk mengubah nomor handphone.';
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _errorMsg = null;
    });

    try {
      final updated = await const AuthRepository().updateProfile(
        oldEmail: widget.currentEmail,
        fullName: widget.currentName,
        phone: normalized,
        newEmail: widget.currentEmail,
        currentPassword:
            _passwordCtrl.text.isNotEmpty ? _passwordCtrl.text : null,
      );
      if (!mounted) return;
      final nextPhone =
          (updated?.phone.isNotEmpty == true) ? updated!.phone : normalized;
      FocusScope.of(context).unfocus();
      Navigator.pop(context, nextPhone);
    } on ApiException catch (e) {
      if (!mounted) return;
      final lowerMsg = e.message.toLowerCase();
      setState(() {
        _isSaving = false;
        _errorMsg = e.message;
        if (lowerMsg.contains('sandi') || lowerMsg.contains('password')) {
          _requirePasswordField = true;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMsg = 'Gagal memperbarui nomor handphone. Coba lagi sebentar.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Ubah No. Handphone',
                    style: AppTextStyles.h3.copyWith(fontSize: 17),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () {
                    FocusScope.of(context).unfocus();
                    Navigator.pop(context);
                  },
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Digunakan sebagai nomor WhatsApp login & kontak pesanan. Diawali 08 (10–13 digit).',
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textSecondary,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _phoneCtrl,
              keyboardType: TextInputType.phone,
              onChanged: (_) => setState(() {
                _errorMsg = null;
              }),
              decoration: const InputDecoration(
                labelText: 'Nomor WhatsApp Aktif',
                hintText: 'Cth: 081234567890',
              ),
            ),
            if (_requirePasswordField) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _passwordCtrl,
                obscureText: _obscurePwd,
                onChanged: (_) => setState(() {
                  _errorMsg = null;
                }),
                decoration: InputDecoration(
                  labelText: 'Kata Sandi Saat Ini',
                  hintText: 'Diperlukan untuk mengubah nomor akun',
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePwd
                          ? Icons.visibility_off_rounded
                          : Icons.visibility_rounded,
                      size: 18,
                    ),
                    onPressed: () => setState(() {
                      _obscurePwd = !_obscurePwd;
                    }),
                  ),
                ),
              ),
            ],
            if (_errorMsg != null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.dangerLight,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _errorMsg!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _isSaving ? null : _handleSavePhone,
                child: _isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text(
                        'Simpan Nomor',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

