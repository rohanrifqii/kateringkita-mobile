import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kateringkita_pbl/core/app_colors.dart';
import 'package:kateringkita_pbl/core/app_theme.dart';
import 'package:kateringkita_pbl/models/cart_item.dart';
import 'package:kateringkita_pbl/models/order_model.dart';
import 'package:kateringkita_pbl/models/product_model.dart';
import 'package:kateringkita_pbl/screens/home/product_detail_screen.dart';
import 'package:kateringkita_pbl/widgets/order_whatsapp_launcher.dart';

void main() {
  tearDown(() {
    AppColors.isDarkMode = false;
  });

  group('v1.1.0 Dark Mode & Theme Fixes', () {
    testWidgets('ProductDetailScreen floating back & favorite buttons use dark surface in dark mode',
        (tester) async {
      AppColors.isDarkMode = true;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const product = ProductModel(
        id: 'menu-test-1',
        name: 'Donat Surgawi',
        price: 6000,
        rating: 5.0,
        reviewCount: 1,
        image: '',
        vendor: 'Lieem Food',
        description: 'Donat kentang empuk.',
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: ThemeMode.dark,
          home: const ProductDetailScreen(product: product),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      final backFinder = find.byIcon(Icons.arrow_back_ios_new_rounded);
      final favFinder = find.byIcon(Icons.favorite_border_rounded);
      expect(backFinder, findsOneWidget);
      expect(favFinder, findsOneWidget);

      final backContainer = tester.widget<Container>(
        find.ancestor(of: backFinder, matching: find.byType(Container)).first,
      );
      final backDeco = backContainer.decoration as BoxDecoration;
      expect(backDeco.color!.toARGB32(), isNot(equals(Colors.white.withValues(alpha: 0.9).toARGB32())));
      expect(
        backDeco.color!.toARGB32(),
        equals(AppColors.darkSurface.withValues(alpha: 0.92).toARGB32()),
      );

      final favContainer = tester.widget<Container>(
        find.ancestor(of: favFinder, matching: find.byType(Container)).first,
      );
      final favDeco = favContainer.decoration as BoxDecoration;
      expect(
        favDeco.color!.toARGB32(),
        equals(AppColors.darkSurface.withValues(alpha: 0.92).toARGB32()),
      );
    });

    test('Unread Notification & SnackBarTheme adapt to dark mode', () {
      AppColors.isDarkMode = true;
      expect(AppColors.primarySoft, equals(const Color(0xFF382319)));

      final lightSnack = AppTheme.lightTheme.snackBarTheme;
      final darkSnack = AppTheme.darkTheme.snackBarTheme;
      expect(lightSnack.behavior, SnackBarBehavior.floating);
      expect(darkSnack.behavior, SnackBarBehavior.floating);
      expect(darkSnack.backgroundColor, equals(const Color(0xFF2B2B35)));
    });
  });

  group('v1.1.0 Menu Options & Extra Price Calculation', () {
    test('ProductModel & CartItem parse menu_options and compute unitPrice + optionIds', () {
      final product = ProductModel.fromBackendJson({
        'id': 13,
        'name': 'Donat Surgawi',
        'price': 6000,
        'unit_label': 'box (isi 6)',
        'available': 999,
        'rating_avg': 5,
        'rating_count': 1,
        'category': {'id': 4, 'name': 'Snack & Kue', 'slug': 'snack'},
        'merchant': {'id': 30001, 'slug': 'lieem-food-08a9', 'business_name': 'Lieem Food', 'is_open': true},
        'options': [
          {'id': 1, 'name': 'Gula Halus', 'extra_price': 0},
          {'id': 2, 'name': 'Coklat', 'extra_price': 1000},
          {'id': 6, 'name': 'Keju + Tiramisu', 'extra_price': 2500},
        ],
      });

      expect(product.menuOptions.length, 3);
      expect(product.menuOptions[0].priceLabel, 'Gratis');
      expect(product.menuOptions[2].id, 6);
      expect(product.menuOptions[2].extraPrice, 2500);
      expect(product.menuOptions[2].priceLabel, '+Rp 2.500');

      final lineKeju = CartItem(
        product: product,
        quantity: 2,
        selectedOptions: [product.menuOptions[2]],
      );
      final lineCoklat = CartItem(
        product: product,
        quantity: 1,
        selectedOptions: [product.menuOptions[1]],
      );

      expect(lineKeju.unitPrice, 8500);
      expect(lineKeju.subtotal, 17000);
      expect(lineKeju.optionIds, [6]);
      expect(lineKeju.id, isNot(equals(lineCoklat.id)));
      expect(lineKeju.copy().optionIds, [6]);
    });

    testWidgets('ProductDetailScreen updates live price when selecting variants & changing qty',
        (tester) async {
      AppColors.isDarkMode = false;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const product = ProductModel(
        id: 'menu-13',
        name: 'Donat Surgawi',
        price: 6000,
        unitLabel: 'box (isi 6)',
        rating: 5.0,
        reviewCount: 1,
        image: '',
        vendor: 'Lieem Food',
        description: 'Donat kentang empuk.',
        menuOptions: [
          MenuOptionModel(id: 1, name: 'Gula Halus', extraPrice: 0),
          MenuOptionModel(id: 2, name: 'Coklat', extraPrice: 1000),
          MenuOptionModel(id: 6, name: 'Keju + Tiramisu', extraPrice: 2500),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const ProductDetailScreen(product: product),
        ),
      );
      await tester.pump();

      expect(find.text('Rp 6.000'), findsOneWidget);

      await tester.ensureVisible(find.text('Keju + Tiramisu'));
      await tester.tap(find.text('Keju + Tiramisu'));
      await tester.pump();
      expect(find.text('Rp 8.500'), findsOneWidget);

      await tester.ensureVisible(find.text('Coklat'));
      await tester.tap(find.text('Coklat'));
      await tester.pump();
      expect(find.text('Rp 9.500'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pump();
      expect(find.text('Rp 19.000'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('v1.1.0 Strict Merchant WhatsApp Binding', () {
    test('targets exact merchant phone from order/backend and includes selected options', () {
      const orderLieem = OrderModel(
        orderCode: 'KK-20261217-1111',
        backendStatus: 'confirmed',
        status: 'active',
        productName: 'Donat Surgawi',
        quantity: 1,
        totalPrice: 8500,
        image: '',
        merchantName: 'Lieem Food',
        merchantWa: '08111111111',
        pickupPointName: 'Gazebo FILKOM',
        merchantId: 30001,
        items: [
          OrderItemModel(
            menuId: 13,
            menuName: 'Donat Surgawi',
            qty: 1,
            unitPrice: 8500,
            lineTotal: 8500,
            options: ['Keju + Tiramisu (+Rp 2.500)'],
          ),
        ],
      );

      const orderDiego = OrderModel(
        orderCode: 'KK-20261217-2222',
        backendStatus: 'confirmed',
        status: 'active',
        productName: 'Ayam Goreng Spesial',
        quantity: 2,
        totalPrice: 26000,
        image: '',
        merchantName: 'PT. Diego Gula Aressto',
        merchantWa: '08222222222',
        pickupPointName: 'Gedung Vokasi UB',
        merchantId: 6,
      );

      final payloadA = OrderWhatsAppLauncher.buildOrderWaPayload(
        order: orderLieem,
        backendWaNumber: '08111111111',
        backendMessage: 'Halo Lieem Food, pesanan KK-20261217-1111',
      );
      final payloadB = OrderWhatsAppLauncher.buildOrderWaPayload(
        order: orderDiego,
      );

      expect(payloadA, isNotNull);
      expect(payloadA!.normalizedWa, '628111111111');
      expect(payloadA.uri.toString(), startsWith('https://wa.me/628111111111?'));
      expect(payloadA.message, contains('Varian: Keju + Tiramisu (+Rp 2.500)'));

      expect(payloadB, isNotNull);
      expect(payloadB!.normalizedWa, '628222222222');
      expect(payloadB.uri.toString(), startsWith('https://wa.me/628222222222?'));
      expect(payloadB.normalizedWa, isNot(equals(payloadA.normalizedWa)));
    });
  });
}
