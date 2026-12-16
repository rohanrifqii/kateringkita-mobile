// otak pengelolaan keranjang belanja user
// aturannya ketat: 1 keranjang cuma boleh isi menu dari 1 dapur aja (kayak GoFood/ShopeeFood)

import 'package:flutter/material.dart';

import '../models/cart_item.dart';
import '../models/product_model.dart';

// state keranjang belanja yang bisa kasih sinyal update ke UI lewat ChangeNotifier
class CartProvider with ChangeNotifier {
  // batas mentok porsi per menu biar angkanya gak ngawur
  static const int maxQuantityPerItem = 5000;

  // list asli isi keranjang, dibuat private biar halaman lain gak ngutak-ngatik langsung
  final List<CartItem> _items = [];

  // kasih versi read-only biar UI cuma bisa baca, ubahnya wajib lewat method di sini
  List<CartItem> get items => List.unmodifiable(_items);

  // cek keranjangnya lagi kosong melompong apa enggak
  bool get isEmpty => _items.isEmpty;

  // ambil nama dapur pemilik keranjang sekarang (null kalo keranjang kosong)
  String? get vendorName => _items.isEmpty ? null : _items.first.product.vendor;

  // hitung total semua porsi dari seluruh item di keranjang
  int get itemCount => _items.fold<int>(0, (sum, i) => sum + i.quantity);

  // jumlahin total harga semua menu yang ada di keranjang
  double get totalPrice => _items.fold<double>(0, (sum, i) => sum + i.subtotal);

  // cek jumlah porsi untuk satu produk tertentu (termasuk variasi opsinya), balikin 0 kalo belum masuk keranjang
  int quantityOf(String productId) {
    return _items
        .where((i) => i.id == productId || i.product.id == productId)
        .fold<int>(0, (sum, i) => sum + i.quantity);
  }

  // cek apakah keranjang sekarang lagi keisi menu dari dapur lain
  bool belongsToOtherVendor(String vendor) =>
      _items.isNotEmpty && vendorName != vendor;

  // tambahin menu ke keranjang; balikin false kalo beda dapur atau jumlahnya udah mentok
  bool add(
    ProductModel product, {
    int count = 1,
    List<MenuOptionModel> selectedOptions = const [],
  }) {
    // kalo menu ini dari vendor lain, tolak dulu biar nanti user ditanya mau ganti keranjang gak
    if (belongsToOtherVendor(product.vendor)) return false;
    final lineKey =
        CartItem(product: product, selectedOptions: selectedOptions).id;
    final index = _items.indexWhere((i) => i.id == lineKey);
    if (index >= 0) {
      // kalo udah mentok batas maksimal, stop jangan ditambah lagi
      if (_items[index].quantity >= maxQuantityPerItem) return false;
      // item udah ada, tinggal tambahin porsinya (dijepit biar gak lewat limit)
      _items[index].quantity =
          (_items[index].quantity + count).clamp(1, maxQuantityPerItem);
    } else {
      // item belum ada di keranjang, masukin sebagai entri baru
      _items.add(
        CartItem(
          product: product,
          quantity: count.clamp(1, maxQuantityPerItem),
          selectedOptions: List<MenuOptionModel>.from(selectedOptions),
        ),
      );
    }
    // teriak ke semua halaman biar tampilan keranjang ikut ke-update
    notifyListeners();
    return true;
  }

  // kosongin keranjang lama lalu isi menu baru (dipakai pas user setuju ganti dapur)
  void replaceWith(
    ProductModel product, {
    int quantity = 1,
    List<MenuOptionModel> selectedOptions = const [],
  }) {
    _items
      ..clear()
      ..add(
        CartItem(
          product: product,
          quantity: quantity.clamp(1, maxQuantityPerItem),
          selectedOptions: List<MenuOptionModel>.from(selectedOptions),
        ),
      );
    // kabarin semua UI kalau isi keranjang udah diganti total
    notifyListeners();
  }

  // kurangin 1 porsi; kalo tinggal 1 terus dikurangin, langsung buang dari keranjang
  void decrement(String productId) {
    final index = _items.indexWhere((i) => i.id == productId);
    // barangnya gak ketemu, gak usah ngapa-ngapain
    if (index < 0) return;
    if (_items[index].quantity <= 1) {
      // porsinya habis, hapus itemnya sekalian
      _items.removeAt(index);
    } else {
      // masih sisa, cukup kurangin 1
      _items[index].quantity -= 1;
    }
    // teriak ke UI biar angka & total harga ikut berubah
    notifyListeners();
  }

  // ubah langsung jumlah porsi item yang udah ada di keranjang
  void setQuantity(String productId, int quantity) {
    final index = _items.indexWhere((i) => i.id == productId);
    // item gak ada di keranjang, skip
    if (index < 0) return;
    if (quantity <= 0) {
      // kalo diset 0 atau minus, anggap user mau hapus item ini
      _items.removeAt(index);
    } else {
      // simpan jumlah baru tapi tetap dijepit di batas aman
      _items[index].quantity = quantity.clamp(1, maxQuantityPerItem);
    }
    // update tampilan keranjang di semua halaman
    notifyListeners();
  }

  // atur jumlah porsi produk tertentu (otomatis nambahin item baru kalo belum ada)
  bool setProductQuantity(ProductModel product, int quantity) {
    // tolak kalo ternyata produknya dari dapur lain
    if (belongsToOtherVendor(product.vendor)) return false;
    final index = _items.indexWhere((i) => i.id == product.id);
    if (quantity <= 0) {
      // kalo diset 0 dan itemnya memang ada, langsung hapus terus update UI
      if (index >= 0) {
        _items.removeAt(index);
        notifyListeners();
      }
      return true;
    }
    // pastiin angkanya gak kurang dari 1 dan gak lewat batas maksimal
    final clamped = quantity.clamp(1, maxQuantityPerItem);
    if (index >= 0) {
      // udah ada di keranjang, langsung ganti angkanya
      _items[index].quantity = clamped;
    } else {
      // belum ada di keranjang, tambahin item baru
      _items.add(CartItem(product: product, quantity: clamped));
    }
    // kabarin UI buat render ulang
    notifyListeners();
    return true;
  }

  // hapus satu jenis menu dari keranjang berdasarkan ID-nya
  void remove(String productId) {
    _items.removeWhere((i) => i.id == productId);
    // update UI abis item dibuang
    notifyListeners();
  }

  // kosongin semua isi keranjang (biasanya dipanggil abis checkout kelar)
  void clear() {
    // kalo udah kosong gak usah repot-repot trigger rebuild
    if (_items.isEmpty) return;
    _items.clear();
    // kabarin UI keranjang udah bersih
    notifyListeners();
  }
}
