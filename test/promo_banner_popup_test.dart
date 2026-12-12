import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kateringkita_pbl/models/vendor_model.dart';
import 'package:kateringkita_pbl/services/catalog_service.dart';
import 'package:kateringkita_pbl/widgets/promo_popup_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('BannerDto & PopupDto parsing', () {
    test('BannerDto parses live promo banner format accurately', () {
      final banner = BannerDto.fromJson({
        'id': 1,
        'title': 'Diskon Spesial 12.12',
        'image_url': 'https://img.edufin.app/platform/banner/sample.webp',
        'target': 'promo',
        'promo': {
          'id': 30001,
          'code': 'KET112026',
          'description': 'Promo 11.11 2026',
          'type': 'free_service_fee',
          'value': 0,
          'max_discount': null,
          'min_subtotal': 10000,
          'slot': 'platform',
          'merchant': null,
          'sold_out': false,
          'claimed': false,
        },
        'merchant': null,
      });

      expect(banner.id, 1);
      expect(banner.target, 'promo');
      expect(banner.promoCode, 'KET112026');
      expect(banner.promo, isNotNull);
      expect(banner.promo!.voucherId, 30001);
      expect(banner.promo!.type, 'free_service_fee');
      expect(banner.promo!.minSubtotal, 10000);
      expect(banner.promo!.claimed, isFalse);

      final updated = banner.copyWith(
        promo: VendorPromo.fromBackendJson({
          'id': 30001,
          'code': 'KET112026',
          'description': 'Promo 11.11 2026',
          'type': 'free_service_fee',
          'value': 0,
          'min_subtotal': 10000,
          'slot': 'platform',
          'claimed': true,
        }),
      );
      expect(updated.promo!.claimed, isTrue);
      expect(updated.promoCode, 'KET112026');
    });

    test('PopupDto parses promo-less popup and popup with promo', () {
      final noPromo = PopupDto.fromJson({
        'id': 2,
        'title': 'Pesan Katering Praktis & Lezat dari Gula Aren Resto',
        'image_url': 'https://img.edufin.app/platform/popup/sample.webp',
        'promo': null,
      });
      expect(noPromo.id, 2);
      expect(noPromo.promo, isNull);

      final withPromo = PopupDto.fromJson({
        'id': 5,
        'title': 'Voucher Akhir Tahun',
        'image_url': 'https://img.edufin.app/platform/popup/promo.webp',
        'promo': {
          'id': 4001,
          'code': 'AKHIRTAHUN',
          'description': 'Diskon spesial akhir tahun',
          'type': 'percent',
          'value': 15,
          'max_discount': 10000,
          'min_subtotal': 25000,
          'slot': 'platform',
          'sold_out': false,
          'claimed': false,
        },
      });
      expect(withPromo.id, 5);
      expect(withPromo.promo, isNotNull);
      expect(withPromo.promo!.code, 'AKHIRTAHUN');
      expect(withPromo.promo!.benefitLabel, contains('Diskon 15%'));
    });
  });

  group('PromoPopupStore daily frequency & eligibility', () {
    test('shows once per day and respects claimed / soldOut flags', () async {
      final day1 = DateTime(2026, 12, 12, 9, 0);
      final day2 = DateTime(2026, 12, 13, 8, 30);

      final activePopup = PopupDto(
        id: 7,
        title: 'Promo Harian',
        imageUrl: 'https://img.edufin.app/platform/popup/harian.webp',
      );

      expect(
        await PromoPopupStore.shouldShowToday(activePopup, now: day1),
        isTrue,
      );

      await PromoPopupStore.markShownToday(activePopup.id, now: day1);
      expect(
        await PromoPopupStore.shouldShowToday(activePopup, now: day1),
        isFalse,
      );
      expect(
        await PromoPopupStore.shouldShowToday(activePopup, now: day2),
        isTrue,
      );

      final claimedPopup = PopupDto(
        id: 8,
        title: 'Sudah Diklaim',
        imageUrl: 'https://img.edufin.app/platform/popup/claimed.webp',
        promo: const VendorPromo(
          id: 'v-8',
          voucherId: 8,
          title: 'PROMO8',
          subtitle: 'Diskon',
          code: 'PROMO8',
          claimed: true,
        ),
      );
      expect(
        await PromoPopupStore.shouldShowToday(claimedPopup, now: day1),
        isFalse,
      );

      final soldOutPopup = PopupDto(
        id: 9,
        title: 'Habis',
        imageUrl: 'https://img.edufin.app/platform/popup/soldout.webp',
        promo: const VendorPromo(
          id: 'v-9',
          voucherId: 9,
          title: 'PROMO9',
          subtitle: 'Diskon',
          code: 'PROMO9',
          soldOut: true,
        ),
      );
      expect(
        await PromoPopupStore.shouldShowToday(soldOutPopup, now: day1),
        isFalse,
      );
    });
  });

  group('PromoPopupDialog widget', () {
    testWidgets('renders title, voucher benefit, claims & closes cleanly on 390x844',
        (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const promo = VendorPromo(
        id: 'v-30001',
        voucherId: 30001,
        title: 'KET112026',
        subtitle: 'Gratis Biaya Layanan',
        description: 'Promo spesial akhir tahun',
        code: 'KET112026',
        type: 'free_service_fee',
        minSubtotal: 10000,
        slot: 'platform',
      );
      const popup = PopupDto(
        id: 1,
        title: 'Promo Spesial 12.12',
        imageUrl: 'https://img.edufin.app/platform/popup/test.webp',
        promo: promo,
      );

      var claimedCalled = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () {
                    showDialog<void>(
                      context: context,
                      builder: (_) => PromoPopupDialog(
                        popup: popup,
                        claimVoucherFn: (id) async {
                          claimedCalled = true;
                          return const VendorPromo(
                            id: 'v-30001',
                            voucherId: 30001,
                            title: 'KET112026',
                            subtitle: 'Gratis Biaya Layanan',
                            code: 'KET112026',
                            type: 'free_service_fee',
                            claimed: true,
                          );
                        },
                      ),
                    );
                  },
                  child: const Text('Buka Popup'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Buka Popup'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Promo Spesial 12.12'), findsOneWidget);
      expect(find.text('KET112026'), findsOneWidget);
      expect(find.text('Gratis Biaya Layanan'), findsOneWidget);
      expect(find.text('Klaim Voucher'), findsOneWidget);

      await tester.tap(find.text('Klaim Voucher'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(claimedCalled, isTrue);
      expect(find.text('Promo Spesial 12.12'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
