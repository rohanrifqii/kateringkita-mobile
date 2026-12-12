// penyimpan daftar menu favorit dan dapur favorit 100% sinkron dengan MySQL
// (/me/favorites & /me/favorite-merchants); tanpa data hardcoded lokal.

import 'package:flutter/foundation.dart';

import '../models/product_model.dart';
import '../models/vendor_model.dart';
import '../services/api_client.dart';

class LikedStore {
  LikedStore._();

  // notifier daftar ID menu favorit ('menu-<id>') secara live di seluruh layar
  static final ValueNotifier<Set<String>> likedNotifier =
      ValueNotifier<Set<String>>(<String>{});

  // notifier daftar ID dapur favorit (<merchantId>) secara live di seluruh layar
  static final ValueNotifier<Set<int>> likedMerchantNotifier =
      ValueNotifier<Set<int>>(<int>{});

  static List<ProductModel> _favoriteMenus = const [];
  static List<ProductModel> get favoriteMenus => _favoriteMenus;

  static List<FavoriteMerchantDto> _favoriteMerchants = const [];
  static List<FavoriteMerchantDto> get favoriteMerchants => _favoriteMerchants;

  static void clear() {
    _favoriteMenus = const [];
    _favoriteMerchants = const [];
    likedNotifier.value = <String>{};
    likedMerchantNotifier.value = <int>{};
  }

  // sinkronkan status favorit menu dari daftar katalog yang baru ditarik dari backend
  static void syncFromCatalogMenus(List<ProductModel> menus) {
    final liked = <String>{};
    for (final m in menus) {
      if (m.isLiked) liked.add(m.id);
    }
    likedNotifier.value = liked;
  }

  // sinkronkan status favorit 1 dapur dari GET /merchants/:slug
  static void syncMerchantFavorite(int? merchantId, bool isFavorite) {
    if (merchantId == null || merchantId <= 0) return;
    final next = Set<int>.from(likedMerchantNotifier.value);
    if (isFavorite) {
      next.add(merchantId);
    } else {
      next.remove(merchantId);
    }
    likedMerchantNotifier.value = next;
  }

  // tarik daftar menu favorit asli milik user langsung dari server MySQL (GET /me/favorites)
  static Future<List<ProductModel>> fetchFavoritesFromBackend() async {
    if (!await ApiClient.hasBackendToken()) {
      clear();
      return const [];
    }
    final res = await ApiClient.get('/me/favorites');
    final rawList = res['data'];
    if (rawList is List) {
      final items = rawList
          .whereType<Map<String, dynamic>>()
          .map(ProductModel.fromBackendJson)
          .toList();
      _favoriteMenus = items;
      likedNotifier.value = items.map((e) => e.id).toSet();
      return items;
    }
    return const [];
  }

  // tarik daftar dapur favorit langsung dari GET /me/favorite-merchants
  static Future<List<FavoriteMerchantDto>> fetchFavoriteMerchantsFromBackend() async {
    if (!await ApiClient.hasBackendToken()) {
      _favoriteMerchants = const [];
      likedMerchantNotifier.value = <int>{};
      return const [];
    }
    final res = await ApiClient.get('/me/favorite-merchants');
    final rawList = res['data'];
    if (rawList is List) {
      final items = rawList
          .whereType<Map<String, dynamic>>()
          .map(FavoriteMerchantDto.fromBackendJson)
          .where((m) => m.id > 0)
          .toList();
      _favoriteMerchants = items;
      likedMerchantNotifier.value = items.map((e) => e.id).toSet();
      return items;
    }
    return const [];
  }

  static bool isLiked(String productId) {
    return likedNotifier.value.contains(productId);
  }

  static bool isMerchantLiked(int? merchantId) {
    if (merchantId == null || merchantId <= 0) return false;
    return likedMerchantNotifier.value.contains(merchantId);
  }

  // balik status love menu langsung ke server MySQL; jika gagal, rollback state UI
  static Future<bool> toggleLike(String productId) async {
    if (!await ApiClient.hasBackendToken()) {
      throw const ApiException(
        statusCode: 401,
        message: 'Silakan login akun terlebih dahulu untuk menyimpan favorit.',
      );
    }
    if (!productId.startsWith('menu-')) {
      throw const ApiException(
        statusCode: 400,
        message: 'Menu tidak valid di database server.',
      );
    }
    final menuId = int.tryParse(productId.substring(5));
    if (menuId == null || menuId <= 0) {
      throw const ApiException(
        statusCode: 400,
        message: 'ID menu tidak valid.',
      );
    }

    final previous = Set<String>.from(likedNotifier.value);
    final nowLiked = !previous.contains(productId);
    final next = Set<String>.from(previous);
    if (nowLiked) {
      next.add(productId);
    } else {
      next.remove(productId);
    }
    likedNotifier.value = next;

    try {
      if (nowLiked) {
        await ApiClient.put('/me/favorites/$menuId');
      } else {
        await ApiClient.delete('/me/favorites/$menuId');
        _favoriteMenus =
            _favoriteMenus.where((m) => m.id != productId).toList();
      }
      return nowLiked;
    } catch (_) {
      likedNotifier.value = previous;
      rethrow;
    }
  }

  // balik status love dapur langsung ke PUT/DELETE /me/favorite-merchants/:merchantId
  static Future<bool> toggleMerchantLike(
    int merchantId, {
    FavoriteMerchantDto? preview,
  }) async {
    if (!await ApiClient.hasBackendToken()) {
      throw const ApiException(
        statusCode: 401,
        message: 'Silakan login akun terlebih dahulu untuk menyimpan dapur favorit.',
      );
    }
    if (merchantId <= 0) {
      throw const ApiException(
        statusCode: 400,
        message: 'ID dapur tidak valid.',
      );
    }

    final previous = Set<int>.from(likedMerchantNotifier.value);
    final previousList = List<FavoriteMerchantDto>.from(_favoriteMerchants);
    final nowLiked = !previous.contains(merchantId);
    final next = Set<int>.from(previous);
    if (nowLiked) {
      next.add(merchantId);
      if (preview != null && _favoriteMerchants.every((m) => m.id != merchantId)) {
        _favoriteMerchants = [preview, ..._favoriteMerchants];
      }
    } else {
      next.remove(merchantId);
      _favoriteMerchants =
          _favoriteMerchants.where((m) => m.id != merchantId).toList();
    }
    likedMerchantNotifier.value = next;

    try {
      if (nowLiked) {
        await ApiClient.put('/me/favorite-merchants/$merchantId');
      } else {
        await ApiClient.delete('/me/favorite-merchants/$merchantId');
      }
      return nowLiked;
    } catch (_) {
      likedMerchantNotifier.value = previous;
      _favoriteMerchants = previousList;
      rethrow;
    }
  }
}
