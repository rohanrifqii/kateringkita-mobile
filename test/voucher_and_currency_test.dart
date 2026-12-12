import 'package:flutter_test/flutter_test.dart';
import 'package:kateringkita_pbl/core/app_currency.dart';
import 'package:kateringkita_pbl/models/vendor_model.dart';
import 'package:kateringkita_pbl/services/catalog_service.dart';

void main() {
  group('AppCurrency Rupiah formatting', () {
    test('formats amounts under 500 accurately without multiplying by 1000', () {
      expect(AppCurrency.format(0), 'Rp 0');
      expect(AppCurrency.format(250), 'Rp 250');
      expect(AppCurrency.format(6250), 'Rp 6.250');
      expect(AppCurrency.format(250000), 'Rp 250.000');
      expect(AppCurrency.format(-3000), '-Rp 3.000');
    });
  });

  group('VendorPromo backend parsing and benefit formatting', () {
    test('parses percent voucher DONATENAK11 with null description into clear benefit & condition', () {
      final promo = VendorPromo.fromBackendJson({
        'id': 30004,
        'code': 'DONATENAK11',
        'description': null,
        'type': 'percent',
        'value': 50,
        'max_discount': 10000,
        'min_subtotal': 5000,
        'slot': 'toko',
        'merchant': {
          'id': 30001,
          'slug': 'lieem-food-08a9',
          'business_name': 'Lieem Food',
        },
        'sold_out': false,
        'claimed': true,
      });

      expect(promo.voucherId, 30004);
      expect(promo.code, 'DONATENAK11');
      expect(promo.benefitLabel, 'Diskon 50% (maks. Rp 10.000)');
      expect(promo.conditionLabel, 'Min. belanja Rp 5.000');
      expect(promo.claimed, isTrue);
      expect(promo.estimateDiscount(6000, 250), 3000);
      expect(promo.estimateDiscount(30000, 250), 10000);
      expect(promo.estimateDiscount(4000, 250), 0);
    });

    test('parses free_service_fee platform voucher accurately', () {
      final promo = VendorPromo.fromBackendJson({
        'id': 5,
        'code': 'GRATISONGKIR',
        'description': 'Gratis biaya layanan pesan',
        'type': 'free_service_fee',
        'value': 0,
        'max_discount': null,
        'min_subtotal': 10000,
        'slot': 'platform',
        'merchant': null,
        'sold_out': false,
        'claimed': true,
        'usable': false,
        'reason': 'Minimal belanja Rp 10.000',
      });

      expect(promo.isFreeShipping, isTrue);
      expect(promo.slot, 'platform');
      expect(promo.benefitLabel, 'Gratis Biaya Layanan');
      expect(promo.usable, isFalse);
      expect(promo.reason, 'Minimal belanja Rp 10.000');
      expect(promo.estimateDiscount(12000, 250), 250);
    });
  });

  group('WhatsApp normalization & FavoriteMerchantDto parsing', () {
    test('normalizeWaNumber converts Indonesian numbers to 628 format safely', () {
      expect(CatalogService.normalizeWaNumber('0812-3456-7890'), '6281234567890');
      expect(CatalogService.normalizeWaNumber('+62 812 3456 7890'), '6281234567890');
      expect(CatalogService.normalizeWaNumber('81234567890'), '6281234567890');
      expect(CatalogService.normalizeWaNumber(''), '');
      expect(CatalogService.normalizeWaNumber('123'), '');
    });

    test('FavoriteMerchantDto parses /me/favorite-merchants payload cleanly', () {
      final merchant = FavoriteMerchantDto.fromBackendJson({
        'id': 30001,
        'slug': 'lieem-food-08a9',
        'business_name': 'Lieem Food',
        'description': 'Camilan manis',
        'logo_url': 'https://img.edufin.app/logo.webp',
        'cover_url': 'https://img.edufin.app/cover.webp',
        'merchant_type': {'id': 1, 'name': 'Katering Nasi Box & Harian'},
        'is_open': true,
        'open_time': '00:00',
        'close_time': '23:59',
        'rating_avg': 5,
        'rating_count': 1,
        'pickup_points': [
          {'id': 3, 'name': 'Gazebo Fakultas Ilmu Komputer'},
        ],
        'is_favorite': true,
      });

      expect(merchant.id, 30001);
      expect(merchant.slug, 'lieem-food-08a9');
      expect(merchant.businessName, 'Lieem Food');
      expect(merchant.area, 'Gazebo Fakultas Ilmu Komputer');
      expect(merchant.openHours, '00:00 - 23:59 WIB');
      expect(merchant.ratingAvg, 5.0);
      expect(merchant.ratingCount, 1);
    });
  });
}
