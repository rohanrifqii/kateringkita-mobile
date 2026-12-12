import 'package:flutter_test/flutter_test.dart';
import 'package:kateringkita_pbl/models/product_model.dart';
import 'package:kateringkita_pbl/services/catalog_service.dart';

void main() {
  group('Category & ProductModel backend parsing', () {
    test('ProductModel preserves exact categorySlug and categoryName from backend', () {
      final product = ProductModel.fromBackendJson({
        'id': 12,
        'name': 'Martabak Telor Spesial',
        'price': 18000,
        'available': 10,
        'rating_avg': 0,
        'rating_count': 0,
        'category': {
          'id': 3,
          'name': 'Martabak',
          'slug': 'martabak',
        },
        'merchant': {
          'id': 2,
          'slug': 'dapur-vokasi',
          'business_name': 'Dapur Vokasi',
        },
      });

      expect(product.categorySlug, 'martabak');
      expect(product.categoryName, 'Martabak');
      expect(product.category, 'manis');

      final copied = product.copyWith(categorySlug: 'nasi-box');
      expect(copied.categorySlug, 'nasi-box');
    });

    test('CategoryDto parses all 7 live web/MySQL categories cleanly', () {
      final rawCategories = [
        {'id': 1, 'name': 'Nasi Box', 'slug': 'nasi-box', 'icon': 'bowl'},
        {'id': 2, 'name': 'Ayam', 'slug': 'ayam', 'icon': 'drumstick'},
        {'id': 3, 'name': 'Martabak', 'slug': 'martabak', 'icon': 'martabak'},
        {'id': 4, 'name': 'Snack & Kue', 'slug': 'snack', 'icon': 'cookie'},
        {'id': 5, 'name': 'Minuman', 'slug': 'minuman', 'icon': 'cup'},
        {'id': 6, 'name': 'Paket Acara', 'slug': 'paket-acara', 'icon': 'package'},
        {'id': 7, 'name': 'Danusan', 'slug': 'danusan', 'icon': 'heart'},
      ];

      final parsed = rawCategories.map(CategoryDto.fromJson).toList();
      expect(parsed.length, 7);
      expect(parsed.map((c) => c.name).toList(), [
        'Nasi Box',
        'Ayam',
        'Martabak',
        'Snack & Kue',
        'Minuman',
        'Paket Acara',
        'Danusan',
      ]);
      expect(parsed[2].slug, 'martabak');
      expect(parsed[3].slug, 'snack');
    });
  });
}
