import '../core/app_currency.dart';
import 'product_model.dart';

/// Satu baris menu di keranjang / checkout (menu, varian/opsi terpilih, + jumlah porsi).
class CartItem {
  final ProductModel product;
  int quantity;
  final List<MenuOptionModel> selectedOptions;

  CartItem({
    required this.product,
    this.quantity = 1,
    this.selectedOptions = const [],
  });

  List<int> get optionIds =>
      selectedOptions.map((o) => o.id).where((id) => id > 0).toSet().toList()
        ..sort();

  String get id {
    if (selectedOptions.isEmpty) return product.id;
    final keys = selectedOptions
        .map((o) => o.id > 0 ? '${o.id}' : o.name)
        .toSet()
        .toList()
      ..sort();
    return '${product.id}__opt_${keys.join('_')}';
  }

  double get optionsExtraPerUnit =>
      selectedOptions.fold<double>(0, (sum, o) => sum + o.extraPrice);

  double get unitPrice => product.price + optionsExtraPerUnit;

  double get subtotal => unitPrice * quantity;

  String get optionsSummary => selectedOptions
      .map((o) => o.extraPrice > 0
          ? '${o.name} (+${AppCurrency.format(o.extraPrice)})'
          : o.name)
      .join(', ');

  CartItem copy() => CartItem(
        product: product,
        quantity: quantity,
        selectedOptions: List<MenuOptionModel>.from(selectedOptions),
      );
}

/// Argumen untuk membuka CheckoutScreen dengan banyak menu sekaligus.
///
/// [fromCart] = true berarti item berasal dari keranjang global, sehingga
/// perubahan jumlah di checkout ikut disinkronkan ke keranjang dan keranjang
/// dikosongkan setelah pembayaran dikonfirmasi.
class CheckoutRequest {
  final List<CartItem> items;
  final bool fromCart;

  const CheckoutRequest({required this.items, this.fromCart = false});
}
