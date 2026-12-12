import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kateringkita_pbl/data/onboarding_tour_store.dart';
import 'package:kateringkita_pbl/models/product_model.dart';
import 'package:kateringkita_pbl/providers/cart_provider.dart';
import 'package:kateringkita_pbl/providers/theme_provider.dart';
import 'package:kateringkita_pbl/screens/ai/ai_assistant_screen.dart';
import 'package:kateringkita_pbl/screens/orders/checkout_screen.dart';
import 'package:kateringkita_pbl/screens/profile/profile_screen.dart';
import 'package:kateringkita_pbl/widgets/app_onboarding_tour.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _wrapWithProviders(Widget child) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => ThemeProvider(initialDark: false)),
      ChangeNotifierProvider(create: (_) => CartProvider()),
    ],
    child: MaterialApp(home: child),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('OnboardingTourStore', () {
    test('defaults to false, enables main & checkout tour on register, and clears independently', () async {
      expect(await OnboardingTourStore.shouldStartTour(null), isFalse);
      expect(await OnboardingTourStore.shouldStartCheckoutTour(null), isFalse);
      expect(
        await OnboardingTourStore.shouldStartTour('existing@student.ub.ac.id'),
        isFalse,
      );

      await OnboardingTourStore.markPendingForNewUser('Baru@Student.UB.ac.id ');
      expect(
        await OnboardingTourStore.shouldStartTour('baru@student.ub.ac.id'),
        isTrue,
      );
      expect(
        await OnboardingTourStore.shouldStartCheckoutTour('baru@student.ub.ac.id'),
        isTrue,
      );

      await OnboardingTourStore.markCompleted('baru@student.ub.ac.id');
      expect(
        await OnboardingTourStore.shouldStartTour('baru@student.ub.ac.id'),
        isFalse,
      );
      expect(
        await OnboardingTourStore.shouldStartCheckoutTour('baru@student.ub.ac.id'),
        isTrue,
      );

      await OnboardingTourStore.markCheckoutTourCompleted('baru@student.ub.ac.id');
      expect(
        await OnboardingTourStore.shouldStartCheckoutTour('baru@student.ub.ac.id'),
        isFalse,
      );
    });
  });

  group('AppOnboardingTourOverlay widget flow', () {
    testWidgets(
      'navigates Welcome -> Langkah 1..8 with live tab switching and journeySteps strip on phone viewport',
      (WidgetTester tester) async {
        final tabNotifier = ValueNotifier<int>(0);
        addTearDown(tabNotifier.dispose);

        final homeLocKey = GlobalKey();
        final homeSearchKey = GlobalKey();
        final aiParamKey = GlobalKey();
        final aiFocusKey = GlobalKey();
        final ordersTabsKey = GlobalKey();
        final navOrdersKey = GlobalKey();
        final navLikedKey = GlobalKey();
        final navProfileKey = GlobalKey();

        bool finished = false;
        bool skipped = false;

        Future<void> switchTab(int idx) async {
          tabNotifier.value = idx;
        }

        final steps = [
          TourStepData(
            icon: Icons.explore_rounded,
            badge: 'PANDUAN SINGKAT',
            title: 'Selamat Datang di KateringKita!',
            description: 'Kenalan singkat dengan fitur utama aplikasi.',
            onBeforeShow: () => switchTab(0),
          ),
          TourStepData(
            targetKey: homeLocKey,
            icon: Icons.location_on_rounded,
            badge: 'Langkah 1 dari 8',
            title: 'Atur Titik Pengantaran',
            description: 'Pilih titik temu kampus.',
            onBeforeShow: () => switchTab(0),
          ),
          TourStepData(
            targetKey: homeSearchKey,
            icon: Icons.search_rounded,
            badge: 'Langkah 2 dari 8',
            title: 'Cari Menu & Kategori',
            description: 'Temukan menu dan kategori cepat.',
            onBeforeShow: () => switchTab(0),
          ),
          TourStepData(
            targetKey: aiParamKey,
            icon: Icons.tune_rounded,
            badge: 'Langkah 3 dari 8',
            title: 'Asisten AI: Atur Modal & Porsi',
            description: 'Masukkan modal dan target porsi.',
            onBeforeShow: () => switchTab(2),
          ),
          TourStepData(
            targetKey: aiFocusKey,
            icon: Icons.auto_awesome_rounded,
            badge: 'Langkah 4 dari 8',
            title: 'Profit Maksimal & Paket Lintas Dapur',
            description: 'Atur variasi hingga paket lintas dapur.',
            onBeforeShow: () => switchTab(2),
            journeySteps: const [
              'Atur Modal',
              'Lintas Dapur',
              'Atur Porsi',
              'Checkout per Dapur',
            ],
          ),
          TourStepData(
            targetKey: ordersTabsKey,
            icon: Icons.payments_rounded,
            badge: 'Langkah 5 dari 8',
            title: 'Alur Checkout, Bayar & Terima Barang',
            description: 'Pantau proses hingga terima barang.',
            onBeforeShow: () => switchTab(1),
            journeySteps: const [
              'Checkout & Voucher',
              'Bayar Otomatis',
              'Diproses Dapur',
              'Terima & Ulasan',
            ],
          ),
          TourStepData(
            targetKey: navOrdersKey,
            icon: Icons.receipt_long_rounded,
            badge: 'Langkah 6 dari 8',
            title: 'Lacak, Terima & Beri Ulasan',
            description: 'Konfirmasi saat pesanan tiba.',
            onBeforeShow: () => switchTab(1),
          ),
          TourStepData(
            targetKey: navLikedKey,
            icon: Icons.favorite_rounded,
            badge: 'Langkah 7 dari 8',
            title: 'Simpan Menu & Dapur Favorit',
            description: 'Simpan favoritmu.',
            onBeforeShow: () => switchTab(0),
          ),
          TourStepData(
            targetKey: navProfileKey,
            icon: Icons.account_circle_rounded,
            badge: 'Langkah 8 dari 8',
            title: 'Kelola Profil & Ulangi Panduan',
            description: 'Kelola akun dan panduan.',
            onBeforeShow: () => switchTab(0),
          ),
        ];

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          _wrapWithProviders(
            Scaffold(
              body: ValueListenableBuilder<int>(
                valueListenable: tabNotifier,
                builder: (context, tabIndex, _) {
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      IndexedStack(
                        index: tabIndex,
                        children: [
                          Column(
                            children: [
                              Container(key: homeLocKey, width: 180, height: 32, color: Colors.orange),
                              const SizedBox(height: 12),
                              Container(key: homeSearchKey, width: 260, height: 48, color: Colors.grey),
                            ],
                          ),
                          Column(
                            children: [
                              Container(key: ordersTabsKey, width: 320, height: 44, color: Colors.green),
                            ],
                          ),
                          Column(
                            children: [
                              Container(key: aiParamKey, width: 320, height: 48, color: Colors.blue),
                              const SizedBox(height: 16),
                              Container(key: aiFocusKey, width: 320, height: 42, color: Colors.purple),
                            ],
                          ),
                        ],
                      ),
                      Positioned(
                        left: 16,
                        right: 16,
                        bottom: 20,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            SizedBox(key: navOrdersKey, width: 44, height: 44),
                            SizedBox(key: navLikedKey, width: 44, height: 44),
                            SizedBox(key: navProfileKey, width: 44, height: 44),
                          ],
                        ),
                      ),
                      Positioned.fill(
                        child: AppOnboardingTourOverlay(
                          steps: steps,
                          onFinish: () => finished = true,
                          onSkip: () => skipped = true,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Selamat Datang di KateringKita!'), findsOneWidget);

        await tester.tap(find.text('Mulai Tur'));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 1 dari 8'), findsOneWidget);
        expect(tabNotifier.value, 0);

        await tester.tap(find.text('Lanjut'));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 2 dari 8'), findsOneWidget);

        // Step 3 & 4 switch live to AI tab
        await tester.tap(find.text('Lanjut'));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 3 dari 8'), findsOneWidget);
        expect(tabNotifier.value, 2);

        await tester.tap(find.text('Lanjut'));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 4 dari 8'), findsOneWidget);
        expect(find.text('Profit Maksimal & Paket Lintas Dapur'), findsOneWidget);
        expect(find.text('Lintas Dapur'), findsOneWidget);
        expect(tabNotifier.value, 2);

        // Step 5 & 6 switch live to Orders tab
        await tester.tap(find.text('Lanjut'));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 5 dari 8'), findsOneWidget);
        expect(find.text('Checkout & Voucher'), findsOneWidget);
        expect(find.text('Terima & Ulasan'), findsOneWidget);
        expect(tabNotifier.value, 1);

        await tester.tap(find.text('Lanjut'));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 6 dari 8'), findsOneWidget);

        // Step 7 & 8 switch back to Home tab
        await tester.tap(find.text('Lanjut'));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 7 dari 8'), findsOneWidget);
        expect(tabNotifier.value, 0);

        await tester.tap(find.text('Lanjut'));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 8 dari 8'), findsOneWidget);
        expect(find.text('Mulai Jelajah'), findsOneWidget);

        // Back button also switches back cleanly
        await tester.tap(find.text('Kembali'));
        await tester.pumpAndSettle();
        expect(find.text('Langkah 7 dari 8'), findsOneWidget);

        await tester.tap(find.text('Lanjut'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Mulai Jelajah'));
        await tester.pump();

        expect(finished, isTrue);
        expect(skipped, isFalse);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('Lewati button invokes onSkip cleanly', (WidgetTester tester) async {
      bool skipped = false;

      await tester.pumpWidget(
        _wrapWithProviders(
          Scaffold(
            body: AppOnboardingTourOverlay(
              steps: const [
                TourStepData(
                  icon: Icons.explore_rounded,
                  badge: 'PANDUAN SINGKAT',
                  title: 'Selamat Datang di KateringKita!',
                  description: 'Kenalan singkat dengan fitur aplikasi.',
                ),
              ],
              onFinish: () {},
              onSkip: () => skipped = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Lewati'));
      await tester.pump();
      expect(skipped, isTrue);
    });
  });

  group('Contextual Checkout & AI Guides', () {
    testWidgets(
      'AIAssistantScreen shows Panduan AI & Paket Lintas Dapur sheet on ? tap',
      (WidgetTester tester) async {
        await tester.pumpWidget(_wrapWithProviders(const AIAssistantScreen()));
        await tester.pumpAndSettle();

        final helpBtn = find.byIcon(Icons.help_outline_rounded);
        expect(helpBtn, findsOneWidget);
        await tester.tap(helpBtn);
        await tester.pumpAndSettle();

        expect(find.text('Panduan AI Assistant'), findsOneWidget);
        expect(find.text('3. Paket Lintas Dapur'), findsOneWidget);
        expect(find.text('Mengerti'), findsOneWidget);
      },
    );

    testWidgets(
      'CheckoutScreen forceShowTour walks through Langkah 1..4 including payment-to-delivery journey',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const product = ProductModel(
          id: 'menu-99',
          name: 'Ayam Bakar Madu',
          price: 18000,
          rating: 4.9,
          reviewCount: 12,
          image: 'assets/images/logo.png',
          vendor: 'Dapur Nusantara',
          description: 'Enak',
          backendMenuId: 99,
          merchantId: 5,
        );

        Future<void> pumpFrames() async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 280));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 380));
          await tester.pump();
        }

        await tester.pumpWidget(
          _wrapWithProviders(
            const CheckoutScreen(
              product: product,
              forceShowTour: true,
            ),
          ),
        );
        await pumpFrames();

        expect(find.text('Langkah 1 dari 4'), findsOneWidget);
        expect(find.text('Kunci Kuota 5 Menit & Cek Porsi'), findsOneWidget);

        await tester.tap(find.text('Lanjut'));
        await pumpFrames();
        expect(find.text('Langkah 2 dari 4'), findsOneWidget);
        expect(find.text('Data Pemesan & Titik Pengantaran'), findsOneWidget);

        await tester.tap(find.text('Lanjut'));
        await pumpFrames();
        expect(find.text('Langkah 3 dari 4'), findsOneWidget);
        expect(find.text('Metode Bayar & Pasang Voucher'), findsOneWidget);

        await tester.tap(find.text('Lanjut'));
        await pumpFrames();
        expect(find.text('Langkah 4 dari 4'), findsOneWidget);
        expect(find.text('Dari Pembayaran Hingga Terima Barang'), findsOneWidget);
        expect(find.text('Bayar QRIS / VA / COD'), findsOneWidget);
        expect(find.text('Terima & Ulasan'), findsOneWidget);
        expect(find.text('Siap Bayar!'), findsOneWidget);

        await tester.tap(find.text('Siap Bayar!'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Siap Bayar!'), findsNothing);
        expect(tester.takeException(), isNull);

        // Unmount CheckoutScreen cleanly so periodic timer & map controller dispose
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
      },
    );
  });

  group('ProfileScreen replay tour entry', () {
    testWidgets(
      'displays Panduan Aplikasi tile and triggers onReplayTour on tap',
      (WidgetTester tester) async {
        bool replayed = false;

        await tester.pumpWidget(
          _wrapWithProviders(
            ProfileScreen(onReplayTour: () => replayed = true),
          ),
        );
        await tester.pumpAndSettle();

        final tileTitle = find.text('Panduan Aplikasi');
        await tester.ensureVisible(tileTitle);
        expect(tileTitle, findsOneWidget);
        expect(
          find.text('Ulangi tur singkat fitur KateringKita'),
          findsOneWidget,
        );

        await tester.tap(tileTitle);
        await tester.pump();
        expect(replayed, isTrue);
      },
    );
  });
}
