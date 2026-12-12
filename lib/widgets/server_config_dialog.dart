import 'package:flutter/material.dart';

import '../core/app_colors.dart';
import '../core/app_text_styles.dart';
import '../services/api_client.dart';

/// Tombol kecil + dialog untuk mengecek status koneksi Backend API
/// dan mengubah IP server lokal bila Wi-Fi laptop berubah.
class ServerConfigButton extends StatelessWidget {
  const ServerConfigButton({super.key});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Pengaturan Server Backend',
      icon: Icon(
        Icons.dns_outlined,
        color: AppColors.textSecondary,
        size: 22,
      ),
      onPressed: () => showServerConfigDialog(context),
    );
  }
}

Future<void> showServerConfigDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => const _ServerConfigDialog(),
  );
}

class _ServerConfigDialog extends StatefulWidget {
  const _ServerConfigDialog();

  @override
  State<_ServerConfigDialog> createState() => _ServerConfigDialogState();
}

class _ServerConfigDialogState extends State<_ServerConfigDialog> {
  final TextEditingController _urlController = TextEditingController();
  bool _checking = true;
  bool _connected = false;
  String _activeUrl = '';

  @override
  void initState() {
    super.initState();
    _loadAndCheck();
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _loadAndCheck() async {
    setState(() => _checking = true);
    final custom = await ApiClient.getCustomBaseUrl();
    if (custom != null && _urlController.text.isEmpty) {
      _urlController.text = custom;
    }
    final status = await ApiClient.checkBackendStatus();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _connected = status.ok;
      _activeUrl = status.baseUrl;
    });
  }

  Future<void> _saveAndTest() async {
    final raw = _urlController.text.trim();
    await ApiClient.setCustomBaseUrl(raw.isEmpty ? null : raw);
    await _loadAndCheck();
  }

  Future<void> _resetAuto() async {
    _urlController.clear();
    await ApiClient.setCustomBaseUrl(null);
    await _loadAndCheck();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(
        children: [
          const Icon(Icons.dns_rounded, color: AppColors.primary, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Koneksi Server Backend',
              style: AppTextStyles.h3.copyWith(fontSize: 16),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _checking
                    ? AppColors.secondaryBg
                    : (_connected
                        ? AppColors.successLight
                        : AppColors.dangerLight),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  if (_checking)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    Icon(
                      _connected
                          ? Icons.check_circle_rounded
                          : Icons.error_outline_rounded,
                      size: 18,
                      color: _connected ? AppColors.success : AppColors.danger,
                    ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _checking
                              ? 'Memeriksa server...'
                              : (_connected
                                  ? 'Terhubung ke Backend MySQL'
                                  : 'Belum terhubung ke Backend'),
                          style: AppTextStyles.bodySmall.copyWith(
                            fontWeight: FontWeight.w800,
                            color: _checking
                                ? AppColors.textPrimary
                                : (_connected
                                    ? AppColors.success
                                    : AppColors.danger),
                          ),
                        ),
                        if (_activeUrl.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            _activeUrl,
                            style: AppTextStyles.bodySmall.copyWith(
                              fontSize: 11,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'Alamat Server Kustom (Opsional)',
              style: AppTextStyles.bodySmall.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _urlController,
              style: AppTextStyles.bodyMedium.copyWith(fontSize: 13),
              decoration: InputDecoration(
                hintText: 'Contoh: https://ketring-45f82aef1ca0.herokuapp.com',
                hintStyle: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.textMuted,
                  fontSize: 12,
                ),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Kosongkan untuk deteksi otomatis: default Production Heroku (Android/Desktop) atau backend lokal http://localhost:5000 (Web).',
              style: AppTextStyles.bodySmall.copyWith(
                fontSize: 11,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _checking ? null : _resetAuto,
          child: Text(
            'Otomatis',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          onPressed: _checking ? null : _saveAndTest,
          child: const Text(
            'Simpan & Tes',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

