import 'package:flutter_test/flutter_test.dart';
import 'package:kateringkita_pbl/models/order_model.dart';

void main() {
  group('OrderModel.fromBackendJson', () {
    test('parses Midtrans QRIS payload and service fee accurately', () {
      final order = OrderModel.fromBackendJson({
        'code': 'KK-20261209-9XYZ',
        'status': 'holding',
        'payment_method': 'online',
        'payment_status': 'pending',
        'seconds_left': 285,
        'subtotal': 8000,
        'discount': 0,
        'service_fee': 250,
        'total': 8250,
        'note': null,
        'can_cancel': true,
        'can_complete': false,
        'pickup_point': {'id': 1, 'name': 'Gazebo Vokasi UB'},
        'merchant': {
          'id': 2,
          'business_name': 'PT. Diego Gula Aressto',
          'wa_number': '081234567890',
        },
        'items': [
          {
            'menu_id': 15,
            'menu_name': 'Es Teh Kampul Jeruk Nipis',
            'qty': 1,
            'unit_price': 8000,
            'options': [],
            'line_total': 8000,
          },
        ],
        'timeline': {
          'confirmed_at': null,
          'cooking_at': null,
          'ready_at': null,
          'completed_at': null,
          'cancelled_at': null,
        },
        'payment': {
          'method': 'online',
          'status': 'pending',
          'amount': 8250,
          'payment_url': null,
          'qris': {
            'qr_string': '00020101021226590014ID.CO.GOPAY.WWW011893600914...',
            'qr_url': 'https://api.midtrans.com/v2/qris/example/qr-code',
            'expires_at': '2026-12-09T02:00:00.000Z',
          },
        },
      });

      expect(order.orderCode, 'KK-20261209-9XYZ');
      expect(order.status, 'active');
      expect(order.backendStatus, 'holding');
      expect(order.paymentMethod, 'online');
      expect(order.paymentStatus, 'pending');
      expect(order.serviceFee, 250);
      expect(order.totalPrice, 8250);
      expect(order.secondsLeft, 285);
      expect(order.needsOnlinePayment, isTrue);
      expect(order.isPaid, isFalse);
      expect(order.note, isNull);
      expect(order.qris, isNotNull);
      expect(order.qris!.qrString, startsWith('000201'));
      expect(
        order.qris!.qrUrl,
        'https://api.midtrans.com/v2/qris/example/qr-code',
      );
    });

    test('parses Virtual Account payload cleanly', () {
      final order = OrderModel.fromBackendJson({
        'code': 'KK-20261209-VA01',
        'status': 'holding',
        'payment_method': 'va',
        'payment_status': 'pending',
        'seconds_left': 240,
        'subtotal': 15000,
        'service_fee': 250,
        'total': 15250,
        'items': [],
        'merchant': {'business_name': 'Dapur Vokasi'},
        'pickup_point': {'name': 'Gedung Layanan Bersama'},
        'payment': {
          'method': 'va',
          'status': 'pending',
          'amount': 15250,
          'va': {
            'bank': 'bca',
            'va_number': '88081234567890',
            'expires_at': '2026-12-09T02:00:00.000Z',
          },
        },
      });

      expect(order.paymentMethod, 'va');
      expect(order.needsOnlinePayment, isTrue);
      expect(order.va, isNotNull);
      expect(order.va!.bank, 'bca');
      expect(order.va!.vaNumber, '88081234567890');
    });

    test('marks Midtrans settled order as paid and confirmed', () {
      final order = OrderModel.fromBackendJson({
        'code': 'KK-20261209-PAID',
        'status': 'confirmed',
        'payment_method': 'online',
        'payment_status': 'paid',
        'seconds_left': null,
        'subtotal': 8000,
        'service_fee': 250,
        'total': 8250,
        'can_cancel': false,
        'can_complete': false,
        'items': [],
        'merchant': {'business_name': 'Dapur Vokasi'},
        'pickup_point': {'name': 'Gazebo Vokasi'},
        'timeline': {
          'confirmed_at': '2026-12-09T01:30:00.000Z',
        },
      });

      expect(order.isPaid, isTrue);
      expect(order.needsOnlinePayment, isFalse);
      expect(order.status, 'active');
      expect(order.timeline.confirmedAt, isNotNull);
    });

    test('maps cancelled order to cancelled tab immediately', () {
      final order = OrderModel.fromBackendJson({
        'code': 'KK-20261209-CANC',
        'status': 'cancelled',
        'payment_method': 'online',
        'payment_status': 'unpaid',
        'subtotal': 8000,
        'service_fee': 250,
        'total': 8250,
        'can_cancel': false,
        'items': [],
        'merchant': {'business_name': 'Dapur Vokasi'},
        'pickup_point': {'name': 'Gazebo Vokasi'},
      });

      expect(order.status, 'cancelled');
      expect(order.backendStatus, 'cancelled');
      expect(order.needsOnlinePayment, isFalse);
    });

    test('parses merchantId and canReview on completed order', () {
      final order = OrderModel.fromBackendJson({
        'code': 'KK-20261209-REV1',
        'status': 'completed',
        'payment_method': 'online',
        'payment_status': 'paid',
        'subtotal': 13000,
        'service_fee': 250,
        'total': 13250,
        'can_review': true,
        'items': [
          {
            'menu_id': 21,
            'menu_name': 'Ayam Goreng Spesial',
            'qty': 1,
            'unit_price': 13000,
            'line_total': 13000,
          },
        ],
        'merchant': {
          'id': 7,
          'business_name': 'PT. Diego Gula Aressto',
        },
        'pickup_point': {'name': 'Gazebo FILKOM'},
      });

      expect(order.status, 'completed');
      expect(order.merchantId, 7);
      expect(order.canReview, isTrue);
      expect(order.copyWith(canReview: false).canReview, isFalse);
    });
  });
}
