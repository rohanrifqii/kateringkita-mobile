import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:kateringkita_pbl/core/app_routes.dart';
import 'package:kateringkita_pbl/models/ai_recommendation_model.dart';
import 'package:kateringkita_pbl/models/product_model.dart';
import 'package:kateringkita_pbl/providers/cart_provider.dart';
import 'package:kateringkita_pbl/screens/ai/ai_assistant_screen.dart';
import 'package:kateringkita_pbl/screens/home/product_detail_screen.dart';
import 'package:kateringkita_pbl/services/gemini_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final liveCatalog = <ProductModel>[
    const ProductModel(
      id: 'menu-1',
      backendMenuId: 1,
      merchantId: 10,
      merchantSlug: 'pt-diego-gula-aressto',
      name: 'Ayam Goreng Spesial Hj. Abdurahim',
      price: 13000,
      rating: 0.0,
      reviewCount: 0,
      image: 'https://cdn.example.com/ayam.jpg',
      vendor: 'PT. Diego Gula Aressto',
      description: 'Ayam goreng rempah spesial',
      category: 'katering',
      categorySlug: 'ayam',
      categoryName: 'Ayam',
      availableQuota: 21,
      unitLabel: 'porsi',
    ),
    const ProductModel(
      id: 'menu-2',
      backendMenuId: 2,
      merchantId: 10,
      merchantSlug: 'pt-diego-gula-aressto',
      name: 'Es Teh Kampul Jeruk Nipis',
      price: 8000,
      rating: 0.0,
      reviewCount: 0,
      image: 'https://cdn.example.com/esteh.jpg',
      vendor: 'PT. Diego Gula Aressto',
      description: 'Minuman segar es teh jeruk nipis',
      category: 'danusan',
      categorySlug: 'minuman',
      categoryName: 'Minuman',
      availableQuota: 21,
      unitLabel: 'porsi',
    ),
    const ProductModel(
      id: 'menu-3',
      backendMenuId: 3,
      merchantId: 10,
      merchantSlug: 'pt-diego-gula-aressto',
      name: 'Paket Nasi Box Ayam',
      price: 22000,
      rating: 0.0,
      reviewCount: 0,
      image: 'https://cdn.example.com/nasibox.jpg',
      vendor: 'PT. Diego Gula Aressto',
      description: 'Paket nasi box komplit',
      category: 'katering',
      categorySlug: 'nasi-box',
      categoryName: 'Nasi Box',
      availableQuota: 20,
      unitLabel: 'box',
    ),
  ];

  final multiStoreCatalog = <ProductModel>[
    ...liveCatalog,
    const ProductModel(
      id: 'menu-4',
      backendMenuId: 4,
      merchantId: 20,
      merchantSlug: 'lieem-food',
      name: 'Donat Surgawi',
      price: 6000,
      rating: 5.0,
      reviewCount: 1,
      image: 'assets/images/donat_surgawi.png',
      vendor: 'Lieem Food',
      description: 'Donat lembut',
      category: 'snack',
      categorySlug: 'snack',
      categoryName: 'Snack & Kue',
      isMerchantOpen: true,
      availableQuota: 50,
      unitLabel: 'pcs',
    ),
    const ProductModel(
      id: 'menu-5',
      backendMenuId: 5,
      merchantId: 30,
      merchantSlug: 'toko-c',
      name: 'Ayam Katsu Crisp',
      price: 15000,
      rating: 4.8,
      reviewCount: 4,
      image: 'assets/images/nasi_kuning.png',
      vendor: 'Toko C',
      description: 'Ayam katsu crispy',
      category: 'katering',
      categorySlug: 'ayam',
      categoryName: 'Ayam',
      isMerchantOpen: true,
      availableQuota: 30,
      unitLabel: 'porsi',
    ),
    const ProductModel(
      id: 'menu-6',
      backendMenuId: 6,
      merchantId: 40,
      merchantSlug: 'toko-d',
      name: 'Ayam Bakar Madu',
      price: 16000,
      rating: 4.9,
      reviewCount: 8,
      image: 'assets/images/nasi_kuning.png',
      vendor: 'Toko D',
      description: 'Ayam bakar manis gurih',
      category: 'katering',
      categorySlug: 'ayam',
      categoryName: 'Ayam',
      isMerchantOpen: true,
      availableQuota: 25,
      unitLabel: 'porsi',
    ),
    const ProductModel(
      id: 'menu-7',
      backendMenuId: 7,
      merchantId: 50,
      merchantSlug: 'toko-tutup',
      name: 'Ayam Penyet (Toko Tutup)',
      price: 5000,
      rating: 5.0,
      reviewCount: 2,
      image: 'assets/images/nasi_kuning.png',
      vendor: 'Toko Tutup',
      description: 'Sedang tutup',
      category: 'katering',
      categorySlug: 'ayam',
      categoryName: 'Ayam',
      isMerchantOpen: false,
      availableQuota: 40,
      unitLabel: 'porsi',
    ),
    const ProductModel(
      id: 'menu-8',
      backendMenuId: 8,
      merchantId: 60,
      merchantSlug: 'toko-habis',
      name: 'Ayam Geprek (Stok Habis)',
      price: 7000,
      rating: 4.7,
      reviewCount: 3,
      image: 'assets/images/nasi_kuning.png',
      vendor: 'Toko Habis',
      description: 'Habis stok',
      category: 'katering',
      categorySlug: 'ayam',
      categoryName: 'Ayam',
      isMerchantOpen: true,
      availableQuota: 0,
      unitLabel: 'porsi',
    ),
    const ProductModel(
      id: 'menu-9',
      backendMenuId: 9,
      merchantId: 70,
      merchantSlug: 'toko-e',
      name: 'Martabak Coklat',
      price: 12000,
      rating: 4.6,
      reviewCount: 5,
      image: 'assets/images/martabak.png',
      vendor: 'Toko E',
      description: 'Martabak manis',
      category: 'manis',
      categorySlug: 'martabak',
      categoryName: 'Martabak',
      isMerchantOpen: true,
      availableQuota: 20,
      unitLabel: 'box',
    ),
  ];

  group('AIRecommendationPackage & GeminiService live catalog grounding', () {
    test('AIRecommendationPackage.fromJson does not inject fake Risoles / Dapur Bu Tima', () {
      final pkg = AIRecommendationPackage.fromJson({});
      expect(pkg.items, isEmpty);
      expect(pkg.modalTerpakai, 'Rp 0');
    });

    test('generateRecommendation uses only live catalog items and real merchant', () async {
      final pkg = await GeminiService.generateRecommendation(
        modal: 500000,
        targetPorsi: 15,
        productType: 'Semua Kategori',
        priority: 1,
        catalog: liveCatalog,
        tryBackend: false,
      );

      expect(pkg.items, isNotEmpty);
      for (final item in pkg.items) {
        expect(item.vendor, 'PT. Diego Gula Aressto');
        expect(item.vendor.toLowerCase(), isNot(contains('bu tima')));
        expect(item.title.toLowerCase(), isNot(contains('risoles')));
        expect(item.menuId, isNotNull);
        expect(item.product, isNotNull);
        expect(item.merchantSlug, 'pt-diego-gula-aressto');
      }
    });

    test('Variasi Menu picks up to 5 diverse menus across open stores and excludes closed/sold-out', () async {
      final pkg = await GeminiService.generateRecommendation(
        modal: 500000,
        targetPorsi: 50,
        productType: 'Semua Kategori',
        priority: 1,
        catalog: multiStoreCatalog,
        tryBackend: false,
      );

      expect(pkg.items.length, 5);
      final vendors = pkg.items.map((e) => e.vendor).toSet();
      expect(vendors.length, greaterThanOrEqualTo(3));
      expect(pkg.items.any((e) => e.vendor == 'Toko Tutup'), isFalse);
      expect(pkg.items.any((e) => e.vendor == 'Toko Habis'), isFalse);
    });

    test('Variasi Menu with categorySlug filters strictly to active menus in that category', () async {
      final pkg = await GeminiService.generateRecommendation(
        modal: 500000,
        targetPorsi: 20,
        productType: 'Ayam',
        categorySlug: 'ayam',
        priority: 1,
        catalog: multiStoreCatalog,
        tryBackend: false,
      );

      expect(pkg.items.length, 3);
      for (final item in pkg.items) {
        expect(item.product?.categorySlug, 'ayam');
        expect(item.product?.isMerchantOpen, isTrue);
        expect(item.product?.availableQuota, greaterThan(0));
      }

      final emptyCat = await GeminiService.generateRecommendation(
        modal: 500000,
        targetPorsi: 20,
        productType: 'Paket Acara',
        categorySlug: 'paket-acara',
        priority: 1,
        catalog: multiStoreCatalog,
        tryBackend: false,
      );
      expect(emptyCat.items, isEmpty);
      expect(emptyCat.explanation, contains('Paket Acara'));
    });

    test('Profit Maksimal returns strictly 1 active menu matching chosen category', () async {
      final pkg = await GeminiService.generateRecommendation(
        modal: 500000,
        targetPorsi: 30,
        productType: 'Ayam',
        categorySlug: 'ayam',
        priority: 0,
        catalog: multiStoreCatalog,
        tryBackend: false,
      );

      expect(pkg.items.length, 1);
      expect(pkg.items.first.product?.categorySlug, 'ayam');
      expect(pkg.items.first.product?.isMerchantOpen, isTrue);
    });

    test('generateRecommendation on empty catalog returns empty items without fake stores', () async {
      final pkg = await GeminiService.generateRecommendation(
        modal: 500000,
        targetPorsi: 50,
        productType: 'Semua Kategori',
        priority: 0,
        catalog: const [],
        tryBackend: false,
      );

      expect(pkg.items, isEmpty);
      expect(pkg.totalModalValue, 0);
      expect(pkg.explanation, contains('Belum ada menu aktif'));
    });

    test('chatWithAssistant matches live catalog menu and never hallucinates fake vendors', () async {
      final initial = await GeminiService.generateRecommendation(
        modal: 500000,
        targetPorsi: 10,
        productType: 'Semua Kategori',
        priority: 0,
        catalog: liveCatalog,
        tryBackend: false,
      );

      final res = await GeminiService.chatWithAssistant(
        userMessage: 'carikan menu es teh',
        history: const [],
        currentPackage: initial,
        userName: 'Abdurrahim',
        currentModal: 200000,
        currentPorsi: 10,
        catalog: liveCatalog,
        tryBackend: false,
      );

      expect(res.updatedPackage, isNotNull);
      expect(res.updatedPackage!.items.first.title, contains('Es Teh Kampul Jeruk Nipis'));
      expect(res.updatedPackage!.items.first.vendor, 'PT. Diego Gula Aressto');
      expect(res.replyText.toLowerCase(), isNot(contains('bu tima')));
      expect(res.replyText.toLowerCase(), isNot(contains('pecenongan')));
    });

    testWidgets('ProductDetailScreen pre-fills initialQuantity from AI recommendation args', (tester) async {
      const sampleProduct = ProductModel(
        id: 'local-es-teh',
        name: 'Es Teh Kampul Jeruk Nipis',
        price: 8000,
        rating: 4.9,
        reviewCount: 10,
        image: 'assets/images/nasi_kuning.png',
        vendor: 'PT. Diego Gula Aressto',
        description: 'Es teh segar',
        categorySlug: 'minuman',
        availableQuota: 21,
        unitLabel: 'porsi',
      );

      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => CartProvider(),
          child: MaterialApp(
            onGenerateRoute: (settings) {
              if (settings.name == AppRoutes.productDetail) {
                return MaterialPageRoute(
                  settings: settings,
                  builder: (_) => const ProductDetailScreen(),
                );
              }
              return MaterialPageRoute(builder: (_) => const SizedBox.shrink());
            },
            onGenerateInitialRoutes: (_) => [
              MaterialPageRoute(
                settings: const RouteSettings(
                  name: AppRoutes.productDetail,
                  arguments: {
                    'product': sampleProduct,
                    'initialQuantity': 21,
                  },
                ),
                builder: (_) => const ProductDetailScreen(),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('21'), findsOneWidget);
      expect(find.text('Rp 168.000'), findsOneWidget);
    });

    test('Variasi Menu assigns realistic per-item selling price > cost and exact omzet sum', () async {
      final mixedCatalog = <ProductModel>[
        ...liveCatalog,
        const ProductModel(
          id: 'menu-high',
          backendMenuId: 10,
          merchantId: 10,
          merchantSlug: 'pt-diego-gula-aressto',
          name: 'Paket Sultan 1TB',
          price: 100000,
          rating: 5.0,
          reviewCount: 2,
          image: 'assets/images/nasi_kuning.png',
          vendor: 'PT. Diego Gula Aressto',
          description: 'Paket besar',
          category: 'katering',
          categorySlug: 'nasi-box',
          categoryName: 'Nasi Box',
          availableQuota: 11,
          unitLabel: 'porsi',
        ),
        const ProductModel(
          id: 'menu-donat',
          backendMenuId: 11,
          merchantId: 20,
          merchantSlug: 'lieem-food',
          name: 'Donat Surgawi',
          price: 6000,
          rating: 5.0,
          reviewCount: 1,
          image: 'assets/images/donat_surgawi.png',
          vendor: 'Lieem Food',
          description: 'Donat box',
          category: 'snack',
          categorySlug: 'snack',
          categoryName: 'Snack & Kue',
          availableQuota: 999,
          unitLabel: 'box',
        ),
      ];

      final pkg = await GeminiService.generateRecommendation(
        modal: 500000,
        targetPorsi: 50,
        productType: 'Semua Kategori',
        priority: 1,
        catalog: mixedCatalog,
        tryBackend: false,
      );

      expect(pkg.items.length, 5);
      for (final item in pkg.items) {
        expect(item.suggestedSellPrice, isNotNull);
        expect(item.suggestedSellValue, greaterThan(item.unitPrice));
      }
      final highItem = pkg.items.firstWhere((e) => e.unitPrice == 100000);
      expect(highItem.suggestedSellValue, greaterThanOrEqualTo(125000));
      expect(pkg.saranHargaJual, 'Sesuai Item');
      expect(pkg.estimasiOmzet, isNotNull);
      expect(pkg.totalModalValue, greaterThanOrEqualTo(450000));
    });

    test('Modal utilization fills budget cleanly when stock allows instead of stopping at Rp 54.000', () async {
      final donatOnly = <ProductModel>[
        const ProductModel(
          id: 'menu-donat-only',
          backendMenuId: 13,
          merchantId: 20,
          merchantSlug: 'lieem-food',
          name: 'Donat Surgawi',
          price: 6000,
          rating: 5.0,
          reviewCount: 1,
          image: 'assets/images/donat_surgawi.png',
          vendor: 'Lieem Food',
          description: 'Donat lembut',
          category: 'snack',
          categorySlug: 'snack',
          categoryName: 'Snack & Kue',
          availableQuota: 999,
          unitLabel: 'box',
        ),
      ];

      for (final priority in [0, 1]) {
        for (final targetPorsi in [0, 50]) {
          final pkg = await GeminiService.generateRecommendation(
            modal: 500000,
            targetPorsi: targetPorsi,
            productType: 'Snack & Kue',
            categorySlug: 'snack',
            priority: priority,
            catalog: donatOnly,
            tryBackend: false,
          );

          expect(pkg.items.length, 1);
          expect(pkg.items.first.qty, 83);
          expect(pkg.totalModalValue, 498000);
          expect(pkg.modalTerpakai, 'Rp 498.000');
          expect(pkg.sisaModal, 'Rp 2.000');
          expect(pkg.saranHargaJual, 'Rp 7.500');
        }
      }
    });

    testWidgets('AIAssistantScreen starts with empty Total Modal and Target Penjualan inputs', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: AIAssistantScreen(),
        ),
      );
      await tester.pump();

      expect(find.text('Contoh: 500.000'), findsOneWidget);
      expect(find.text('Contoh: 50'), findsOneWidget);
      expect(find.text('50 Porsi'), findsNothing);
    });
  });
}
