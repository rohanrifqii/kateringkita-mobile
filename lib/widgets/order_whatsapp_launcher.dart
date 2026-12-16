import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/app_currency.dart';
import '../models/order_model.dart';
import '../services/catalog_service.dart';
import '../services/order_service.dart';
import 'app_modal_dialog.dart';
import 'app_toast.dart';

class OrderWaPayload {
  final String normalizedWa;
  final String displayWa;
  final String message;
  final Uri uri;

  const OrderWaPayload({
    required this.normalizedWa,
    required this.displayWa,
    required this.message,
    required this.uri,
  });
}

/// Peluncur WhatsApp pesanan yang mengikat tujuan ketat ke nomor WA toko pemilik pesanan dari database.
class OrderWhatsAppLauncher {
  OrderWhatsAppLauncher._();

  /// Susun payload WhatsApp hanya dari nomor toko milik [order] (never fall back to another shop).
  static OrderWaPayload? buildOrderWaPayload({
    required OrderModel order,
    String? backendWaNumber,
    String? backendMessage,
  }) {
    final fromBackend = CatalogService.normalizeWaNumber(backendWaNumber ?? '');
    final fromOrder = CatalogService.normalizeWaNumber(order.merchantWa);
    final normalizedWa = fromBackend.isNotEmpty ? fromBackend : fromOrder;
    if (normalizedWa.isEmpty) return null;

    final displayWa = normalizedWa.startsWith('62')
        ? '0${normalizedWa.substring(2)}'
        : normalizedWa;

    final optionLabels = order.items
        .expand((i) => i.options)
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();

    final trimmedBackendMsg = (backendMessage ?? '').trim();
    String msg;
    if (trimmedBackendMsg.isNotEmpty) {
      msg = trimmedBackendMsg;
      if (optionLabels.isNotEmpty &&
          !msg.toLowerCase().contains('varian:')) {
        msg = '$msg\nVarian: ${optionLabels.join(', ')}';
      }
    } else {
      final itemsDesc = order.items.isNotEmpty
          ? order.items.map((item) {
              final optText = item.options.isNotEmpty
                  ? ' (${item.options.join(', ')})'
                  : '';
              return '${item.qty}x ${item.menuName}$optText';
            }).join(', ')
          : '${order.quantity}x ${order.productName}';
      final sb = StringBuffer()
        ..writeln(
          'Halo ${order.merchantName}, saya ingin konfirmasi pesanan lewat KateringKita.',
        )
        ..writeln()
        ..writeln('Kode: ${order.orderCode}')
        ..writeln('Menu: $itemsDesc')
        ..writeln('Total: ${AppCurrency.format(order.totalPrice)}')
        ..writeln('Cara bayar: ${order.paymentMethodLabel}');
      if (order.pickupPointName.isNotEmpty) {
        sb.writeln('Ambil di: ${order.pickupPointName}');
      }
      if (order.note != null && order.note!.trim().isNotEmpty) {
        sb.writeln('Catatan: ${order.note!.trim()}');
      }
      msg = sb.toString().trim();
    }

    final uri = Uri.parse(
      'https://wa.me/$normalizedWa?text=${Uri.encodeComponent(msg)}',
    );
    return OrderWaPayload(
      normalizedWa: normalizedWa,
      displayWa: displayWa,
      message: msg,
      uri: uri,
    );
  }

  /// Ambil nomor WA toko resmi dari backend (`GET /orders/:code/whatsapp`), tampilkan konfirmasi nomor toko, lalu buka WhatsApp.
  static Future<void> openForOrder(
    BuildContext context,
    OrderModel order,
  ) async {
    String? backendWa;
    String? backendMsg;
    try {
      final wa = await OrderService.getOrderWhatsapp(order.orderCode);
      backendWa = wa.waNumber;
      backendMsg = wa.message;
    } catch (_) {}

    if (!context.mounted) return;
    final payload = buildOrderWaPayload(
      order: order,
      backendWaNumber: backendWa,
      backendMessage: backendMsg,
    );

    if (payload == null) {
      await AppModalDialog.show<void>(
        context: context,
        type: AppModalType.question,
        title: 'Nomor WhatsApp Belum Tersedia',
        message:
            'Nomor WhatsApp untuk dapur ${order.merchantName} belum diatur oleh penjual di dashboard.',
        primaryButtonText: 'Mengerti',
        onPrimaryPressed: () => Navigator.pop(context),
      );
      return;
    }

    await AppModalDialog.show<void>(
      context: context,
      type: AppModalType.question,
      title: 'Chat ${order.merchantName}',
      message:
          'Kamu akan membuka WhatsApp ke penjual:\n\nDapur: ${order.merchantName}\nNomor WA: +${payload.normalizedWa}\n\n(Nomor diambil langsung dari data toko ${order.merchantName} di database.)',
      primaryButtonText: 'Buka WhatsApp',
      secondaryButtonText: 'Salin Nomor',
      onPrimaryPressed: () async {
        Navigator.pop(context);
        var launched = false;
        try {
          launched = await launchUrl(
            payload.uri,
            mode: LaunchMode.externalApplication,
          );
        } catch (_) {
          launched = false;
        }
        if (!launched && context.mounted) {
          await Clipboard.setData(ClipboardData(text: payload.displayWa));
          if (!context.mounted) return;
          AppToast.showInfo(
            context,
            'Tidak bisa membuka WhatsApp. Nomor ${order.merchantName} (${payload.displayWa}) sudah disalin.',
          );
        }
      },
      onSecondaryPressed: () async {
        Navigator.pop(context);
        await Clipboard.setData(ClipboardData(text: payload.displayWa));
        if (!context.mounted) return;
        AppToast.showSuccess(
          context,
          'Nomor WA ${order.merchantName} (${payload.displayWa}) disalin.',
        );
      },
    );
  }
}
