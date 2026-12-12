import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_colors.dart';
import '../core/app_text_styles.dart';

/// Layanan berbagi native Android/iOS melalui MethodChannel `kateringkita/share`
/// dengan fallback modal bottom sheet bersih untuk Web/Desktop.
class ShareService {
  ShareService._();

  static const MethodChannel _channel = MethodChannel('kateringkita/share');

  static Future<void> shareText(
    BuildContext context, {
    required String text,
    String? subject,
  }) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    final isMobilePlatform = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);

    if (isMobilePlatform) {
      try {
        await _channel.invokeMethod<bool>('shareText', {
          'text': trimmed,
          if (subject != null && subject.trim().isNotEmpty)
            'subject': subject.trim(),
        });
        return;
      } catch (_) {
        // Lanjut ke fallback sheet jika channel tidak tersedia (misalnya saat unit test/platform lain)
      }
    }

    if (!context.mounted) return;
    await _showFallbackShareSheet(context, text: trimmed, subject: subject);
  }

  static Future<void> _showFallbackShareSheet(
    BuildContext context, {
    required String text,
    String? subject,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  subject?.isNotEmpty == true ? 'Bagikan $subject' : 'Bagikan',
                  style: AppTextStyles.h3.copyWith(fontSize: 17),
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xFFDCFCE7),
                    child: const Icon(
                      Icons.chat_rounded,
                      color: Color(0xFF16A34A),
                    ),
                  ),
                  title: const Text('Bagikan via WhatsApp'),
                  subtitle: const Text('Kirim informasi dapur ke kontak WhatsApp'),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final encoded = Uri.encodeComponent(text);
                    await launchUrl(
                      Uri.parse('https://wa.me/?text=$encoded'),
                      mode: LaunchMode.externalApplication,
                    );
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor: AppColors.primarySoft,
                    child: const Icon(
                      Icons.copy_rounded,
                      color: AppColors.primary,
                    ),
                  ),
                  title: const Text('Salin Tautan'),
                  subtitle: const Text('Salin detail profil dapur ke clipboard'),
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: text));
                    if (!ctx.mounted) return;
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Tautan profil dapur berhasil disalin'),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
