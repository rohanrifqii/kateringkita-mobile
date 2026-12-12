import '../models/vendor_model.dart';
import 'api_client.dart';

/// Service voucher pembeli: klaim voucher dapur/platform & ambil "Voucher Saya" dari MySQL.
class VoucherService {
  VoucherService._();

  static Future<VendorPromo> claimVoucher(int voucherId) async {
    if (!await ApiClient.hasBackendToken()) {
      throw const ApiException(
        statusCode: 401,
        message: 'Silakan login terlebih dahulu untuk mengklaim voucher.',
      );
    }
    final res = await ApiClient.post(
      '/me/vouchers/$voucherId/claim',
      body: const <String, dynamic>{},
    );
    final data = res['data'];
    if (data is Map<String, dynamic>) {
      return VendorPromo.fromBackendJson(data);
    }
    throw const ApiException(
      statusCode: 500,
      message: 'Respons klaim voucher dari server tidak valid.',
    );
  }

  static Future<List<VendorPromo>> fetchMyVouchers({
    int? merchantId,
    int? subtotal,
    String? paymentMethod,
  }) async {
    if (!await ApiClient.hasBackendToken()) return const [];
    final query = <String, String>{};
    if (merchantId != null && merchantId > 0) {
      query['merchant_id'] = '$merchantId';
    }
    if (subtotal != null && subtotal >= 0) {
      query['subtotal'] = '$subtotal';
    }
    if (paymentMethod != null && paymentMethod.isNotEmpty) {
      query['payment_method'] = paymentMethod;
    }

    final res = await ApiClient.get(
      '/me/vouchers',
      query: query.isEmpty ? null : query,
      redirectOnError: false,
    );
    final list = res['data'];
    if (list is List) {
      return list
          .whereType<Map<String, dynamic>>()
          .map(VendorPromo.fromBackendJson)
          .toList();
    }
    return const [];
  }

  static Future<List<VendorPromo>> fetchPlatformVouchers() async {
    final res = await ApiClient.get('/vouchers/platform', redirectOnError: false);
    final list = res['data'];
    if (list is List) {
      return list
          .whereType<Map<String, dynamic>>()
          .map(VendorPromo.fromBackendJson)
          .toList();
    }
    return const [];
  }
}
