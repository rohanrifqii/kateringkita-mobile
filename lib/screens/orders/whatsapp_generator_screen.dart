// Halaman generator pesan WhatsApp otomatis setelah checkout pesanan
// Ngerakit format chat berisi kode order, menu, total, dan titik temu biar tinggal salin/kirim
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/app_colors.dart';
import '../../core/app_currency.dart';
import '../../core/app_routes.dart';
import '../../core/app_text_styles.dart';
import '../../models/cart_item.dart';
import '../../models/product_model.dart';
import '../../services/catalog_service.dart';
import '../../services/order_service.dart';
import '../../widgets/app_modal_dialog.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/primary_button.dart';

// Widget stateful halaman generator pesan WA; detail pesanan bisa dikirim lewat constructor atau route arguments
class WhatsAppGeneratorScreen extends StatefulWidget {
  // data detail order opsional kalo dilempar langsung lewat constructor
  final Map<String, dynamic>? orderDetails;

  const WhatsAppGeneratorScreen({super.key, this.orderDetails});

  @override
  State<WhatsAppGeneratorScreen> createState() => _WhatsAppGeneratorScreenState();
}

// State buat nyimpen teks pesan WA, info produk utama, dan daftar item yang dipesan
class _WhatsAppGeneratorScreenState extends State<WhatsAppGeneratorScreen> {
  // controller buat nyimpen teks pesan WA yang udah dirakit
  late TextEditingController _messageController;
  // flag biar proses rakit pesan cuma jalan 1x aja dan gk keulang tiap rebuild
  bool _initialized = false;
  // produk utama buat ditampilin di kartu ringkasan atas
  ProductModel? _product;
  // daftar semua item pesanan (bisa 1 menu atau banyak dari keranjang)
  List<CartItem> _items = [];
  String _orderCode = '-';
  String _merchantWa = '';

  // jalan otomatis 1x pas halaman dibuat, siapin controller kosong dulu
  @override
  void initState() {
    super.initState();
    _messageController = TextEditingController();
  }

  // jalan setelah context udah siap; dipake buat baca arguments dari Navigator (gk bisa di initState)
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // pastiin rakit pesan WA cuma dieksekusi sekali aja
    if (!_initialized) {
      // ambil data order dari route arguments dulu, kalo kosong baru fallback ke constructor
      final args = ModalRoute.of(context)?.settings.arguments;
      final map = (args is Map<String, dynamic>)
          ? args
          : (widget.orderDetails ?? <String, dynamic>{});

      // bongkar tiap field pesanan; kalo ada yang null kasih nilai kosong aman
      final prod = map['product'] as ProductModel? ?? ProductModel.empty;
      final qty = map['quantity'] as int? ?? 1;
      final tot = (map['total'] as num?)?.toDouble() ?? prod.price;
      final code = map['orderCode'] as String? ?? '-';
      final name = map['name'] as String? ?? 'Pembeli';
      final phone = map['phone'] as String? ?? '-';
      final location = map['location'] as String? ?? '-';
      final note = map['note'] as String? ?? '-';
      _orderCode = code;
      _merchantWa = (map['merchantWa'] ?? '').toString();

      // kalo ada list items pake itu, kalo cuma 1 produk bungkus jadi 1 CartItem
      _product = prod;
      _items = (map['items'] is List<CartItem> && (map['items'] as List).isNotEmpty)
          ? map['items'] as List<CartItem>
          : [CartItem(product: prod, quantity: qty)];
      // format daftar menu: kalo cuma 1 item taruh sebaris, kalo banyak bikin bullet list ke bawah
      final menuText = _items.length == 1
          ? '${prod.name} ($qty Porsi)'
          : '\n${_items
                  .map((i) => '   - ${i.product.name} (${i.quantity} Porsi)')
                  .join('\n')}';

      final vendorGreeting = prod.vendor.trim().isNotEmpty
          ? prod.vendor.trim()
          : 'Penjual KateringKita';

      // rakit teks pesan WA otomatis dari semua detail pesanan
      _messageController.text =
          'Halo $vendorGreeting! 👋\n\n'
          'Saya ingin konfirmasi pesanan:\n'
          '• Kode Pesanan: $code\n'
          '• Menu: $menuText\n'
          '• Total: ${AppCurrency.format(tot)}\n'
          '• Pemesan: $name ($phone)\n'
          '• Titik Temu: $location\n'
          '• Catatan: $note\n\n'
          'Mohon segera diproses ya kak, terima kasih! 🙏';

      // tandain udah selesai init biar blok ini gk jalan dua kali
      _initialized = true;
    }
  }

  // bersih-bersih controller pas halaman ditutup biar RAM gk bocor
  @override
  void dispose() {
    _messageController.dispose();
    super.dispose();
  }

  // salin teks pesan WA ke clipboard HP lalu kasih notif AppToast hijau
  void _copyMessage() {
    Clipboard.setData(ClipboardData(text: _messageController.text));
    AppToast.showSuccess(context, 'Pesan berhasil disalin ke clipboard!');
  }

  // buka aplikasi WhatsApp nyata ke nomor WA penjual dari database (tidak membuka nomor asal)
  Future<void> _openWhatsApp() async {
    var wa = CatalogService.normalizeWaNumber(_merchantWa);
    if (wa.isEmpty && _orderCode.isNotEmpty && _orderCode != '-') {
      try {
        final serverWa = await OrderService.getOrderWhatsapp(_orderCode);
        wa = CatalogService.normalizeWaNumber(serverWa.waNumber);
      } catch (_) {}
    }

    if (!mounted) return;
    if (wa.isEmpty) {
      await AppModalDialog.show<void>(
        context: context,
        type: AppModalType.question,
        title: 'Nomor WhatsApp Belum Tersedia',
        message:
            'Nomor WhatsApp langsung pemilik dapur ${_product?.vendor.isNotEmpty == true ? _product!.vendor : 'ini'} belum diatur di database.',
        primaryButtonText: 'Lihat Pesanan',
        secondaryButtonText: 'Tutup',
        onPrimaryPressed: () {
          Navigator.pop(context);
          Navigator.pushNamed(context, AppRoutes.activeOrders);
        },
        onSecondaryPressed: () => Navigator.pop(context),
      );
      return;
    }

    final uri = Uri.parse(
      'https://wa.me/$wa?text=${Uri.encodeComponent(_messageController.text)}',
    );
    var launched = false;
    try {
      launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      launched = false;
    }

    if (!mounted) return;
    if (!launched) {
      final displayWa = wa.startsWith('62') ? '0${wa.substring(2)}' : wa;
      await Clipboard.setData(ClipboardData(text: displayWa));
      if (!mounted) return;
      AppToast.showInfo(
        context,
        'Tidak bisa membuka WhatsApp. Nomor penjual ($displayWa) sudah disalin.',
      );
    }
  }

  // bangun tampilan utama halaman WhatsApp Generator
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
          // balik ke halaman sebelumnya
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'WhatsApp Generator',
          style: AppTextStyles.h3.copyWith(fontSize: 18),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 100),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // banner hijau konfirmasi kalo kuota pesanan berhasil diamankan
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.successLight,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFA7F3D0)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: const BoxDecoration(
                        color: AppColors.success,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.check_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Kuota Berhasil Diamankan!',
                            style: AppTextStyles.h4.copyWith(
                              color: AppColors.isDarkMode
                                  ? AppColors.success
                                  : const Color(0xFF065F46),
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Pesanan siap dikirim langsung via WhatsApp penjual.',
                            style: AppTextStyles.bodySmall.copyWith(
                              color: AppColors.isDarkMode
                                  ? AppColors.textSecondary
                                  : const Color(0xFF047857),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // kartu ringkasan singkat menu & nama penjual (tampil cuma kalo _product gk null)
              if (_product != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppColors.cardBorder),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: _product!.image.startsWith('http')
                            ? Image.network(
                                _product!.image,
                                width: 48,
                                height: 48,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) =>
                                    Container(
                                  width: 48,
                                  height: 48,
                                  color: AppColors.secondaryBg,
                                  child: Icon(Icons.fastfood,
                                      size: 24, color: AppColors.textMuted),
                                ),
                              )
                            : Image.asset(
                                _product!.image,
                                width: 48,
                                height: 48,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) =>
                                    Container(
                                  width: 48,
                                  height: 48,
                                  color: AppColors.secondaryBg,
                                  child: Icon(Icons.fastfood,
                                      size: 24, color: AppColors.textMuted),
                                ),
                              ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // kalo item lebih dari 1 tampilin jumlah menu, kalo cuma 1 tampilin nama menunya
                            Text(
                              _items.length > 1
                                  ? '${_items.length} menu pesanan'
                                  : _product!.name,
                              style: AppTextStyles.h4.copyWith(fontSize: 14),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Penjual: ${_product!.vendor}',
                              style: AppTextStyles.bodySmall.copyWith(
                                color: AppColors.textSecondary,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // kotak pratinjau format pesan WhatsApp yang udah dirakit otomatis
              Text(
                'Pratinjau Pesan Otomatis (wa.me)',
                style: AppTextStyles.h4.copyWith(fontSize: 15),
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.cardBorder.withValues(alpha: 0.8)),
                ),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _messageController.text,
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: AppColors.textPrimary,
                      height: 1.5,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // dua tombol aksi sejajar: Salin Pesan ke clipboard & Edit Pesan
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: Icon(Icons.copy_rounded, size: 16, color: AppColors.textPrimary),
                      label: Text(
                        'Salin Pesan',
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: AppColors.surface,
                        side: BorderSide(color: AppColors.cardBorder),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: _copyMessage,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: Icon(Icons.edit_note_rounded, size: 18, color: AppColors.textPrimary),
                      label: Text(
                        'Edit Pesan',
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: AppColors.surface,
                        side: BorderSide(color: AppColors.cardBorder),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      // kasih notif AppToast kalo pesan siap dikustomisasi
                      onPressed: () {
                        AppToast.showInfo(
                          context,
                          'Pesan siap dikustomisasi.',
                        );
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // teks petunjuk singkat sebelum user klik tombol kirim di bawah
              Center(
                child: Text(
                  '⏱ Tekan tombol di bawah untuk langsung membuka WhatsApp.',
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      // tombol utama 'Kirim via WhatsApp' yang nempel terus di bagian bawah layar
      bottomSheet: Container(
        color: AppColors.background,
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
        child: PrimaryButton(
          text: 'Kirim via WhatsApp',
          icon: Icons.chat_bubble_rounded,
          backgroundColor: const Color(0xFF10B981),
          gradient: null,
          onPressed: _openWhatsApp,
        ),
      ),
    );
  }
}