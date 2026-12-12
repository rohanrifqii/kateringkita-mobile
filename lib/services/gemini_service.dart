// Service AI Asisten KateringKita:
// 1. Utama: memanggil endpoint RAG server `POST /api/v1/assistant/recommendations` (100% menu & toko nyata di MySQL).
// 2. Cadangan: kalkulasi & chat lokal yang tetap membaca `CatalogService` live (TIDAK memakai toko/menu dummy hardcoded).
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/gemini_config.dart';
import '../models/ai_recommendation_model.dart';
import '../models/product_model.dart';
import 'api_client.dart';
import 'catalog_service.dart';

class GeminiService {
  static final SharedPreferencesAsync _prefs = SharedPreferencesAsync();

  // Bump key ke v3 agar riwayat sesi sample dummy lama (v2) di HP user tidak ikut termuat.
  static const String _historyStorageKey = 'kateringkita_ai_chat_sessions_v3';

  static String _buildDynamicKnowledgeBase(List<ProductModel> catalog) {
    final buffer = StringBuffer()
      ..writeln('IDENTITAS & PERAN:')
      ..writeln(
        'Kamu adalah "KateringKita Smart AI Assistant", asisten virtual resmi aplikasi mobile KateringKita.',
      )
      ..writeln(
        'KateringKita adalah platform pre-order katering, snack box acara kampus, dan paket danusan.',
      )
      ..writeln('')
      ..writeln('KATALOG MENU AKTIF DI SERVER SAAT INI (HANYA BOLEH PILIH DARI SINI):');

    if (catalog.isEmpty) {
      buffer.writeln('- Saat ini belum ada menu aktif yang tersedia di katalog server.');
    } else {
      for (final m in catalog.take(40)) {
        final stockLabel = m.availableQuota != null
            ? '${m.availableQuota} ${m.unitLabel ?? 'porsi'}'
            : 'tersedia';
        buffer.writeln(
          '- [id:${m.backendMenuId ?? m.id}] ${m.name} | Toko: ${m.vendor} | Kategori: ${m.categoryName.isNotEmpty ? m.categoryName : m.categorySlug} | Harga: Rp ${m.price.round()}/${m.unitLabel ?? 'porsi'} | Stok: $stockLabel',
        );
      }
    }

    buffer
      ..writeln('')
      ..writeln('ATURAN KETAT:')
      ..writeln(
        '- DILARANG KERAS mengarang nama menu, harga, atau nama toko yang tidak ada di daftar KATALOG MENU AKTIF DI SERVER di atas.',
      )
      ..writeln(
        '- Hanya bahas seputar KateringKita, menu yang tersedia, simulasi modal & profit, dan pemesanan.',
      );

    return buffer.toString();
  }

  // ==================== RIWAYAT CHAT (SIDEBAR) ====================

  static Future<List<AIChatSession>> loadSessions() async {
    try {
      final raw = await _prefs.getString(_historyStorageKey);
      if (raw == null || raw.isEmpty) {
        return const [];
      }
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => AIChatSession.fromJson(Map<String, dynamic>.from(e)))
            .toList();
      }
    } catch (e) {
      debugPrint('Load sessions error: $e');
    }
    return const [];
  }

  static Future<void> saveSessions(List<AIChatSession> sessions) async {
    try {
      final encoded = jsonEncode(sessions.map((e) => e.toJson()).toList());
      await _prefs.setString(_historyStorageKey, encoded);
    } catch (e) {
      debugPrint('Save sessions error: $e');
    }
  }

  // ==================== GENERATE REKOMENDASI ====================

  static const int _maxVarietyMenus = 5;

  static Future<AIRecommendationPackage> generateRecommendation({
    required double modal,
    required int targetPorsi,
    required String productType,
    required int priority, // 0: Profit Maksimal, 1: Variasi Menu
    required List<ProductModel> catalog,
    String? categorySlug,
    String? customNote,
    bool tryBackend = true,
  }) async {
    final workingCatalog = await _resolveWorkingCatalog(
      catalog,
      fetchIfEmpty: tryBackend,
    );

    final matchingCatalog = _filterCatalog(
      catalog: workingCatalog,
      categorySlug: categorySlug,
      productType: productType,
    );
    final bool hasCategoryFilter =
        (categorySlug != null && categorySlug.trim().isNotEmpty && categorySlug.trim().toLowerCase() != 'all') ||
            (productType.trim().isNotEmpty &&
                !const {'semua', 'semua menu', 'semua kategori'}
                    .contains(productType.trim().toLowerCase()));

    if (hasCategoryFilter && matchingCatalog.isEmpty && workingCatalog.isNotEmpty) {
      return AIRecommendationPackage(
        items: const [],
        modalTerpakai: 'Rp 0',
        sisaModal: 'Rp ${_fmtNum(modal.round())}',
        saranHargaJual: 'Rp 0',
        estimasiProfit: '+0%\n(Rp 0)',
        roiLabel: 'Belum Tersedia',
        totalModalValue: 0,
        explanation:
            'Belum ada menu aktif yang tersedia pada kategori "$productType" (toko mungkin sedang tutup atau stok habis). Coba pilih kategori lain atau "Semua Kategori".',
      );
    }

    final affordableMatchingCount =
        matchingCatalog.where((m) => m.price <= modal).length;

    if (tryBackend) {
      final backendPackage = await _tryBackendRecommendations(
        modal: modal,
        targetPorsi: targetPorsi,
        productType: productType,
        priority: priority,
        categorySlug: categorySlug,
        customNote: customNote,
      );
      if (backendPackage != null && backendPackage.items.isNotEmpty) {
        final minExpectedVariety = min(_maxVarietyMenus, affordableMatchingCount);
        final enoughVariety =
            priority == 0 || backendPackage.items.length >= minExpectedVariety;
        if (enoughVariety && !_canAbsorbMoreBudget(backendPackage, modal)) {
          return backendPackage;
        }
      }
    }

    final apiKey = await GeminiConfig.getApiKey();
    if (apiKey != null &&
        apiKey.isNotEmpty &&
        apiKey.startsWith('AIza') &&
        matchingCatalog.isNotEmpty) {
      final geminiPkg = await _tryClientGeminiRecommendation(
        apiKey: apiKey,
        modal: modal,
        targetPorsi: targetPorsi,
        productType: productType,
        priority: priority,
        catalog: matchingCatalog,
        categorySlug: categorySlug,
      );
      if (geminiPkg != null && geminiPkg.items.isNotEmpty) {
        final minExpectedVariety = min(_maxVarietyMenus, affordableMatchingCount);
        final enoughVariety =
            priority == 0 || geminiPkg.items.length >= minExpectedVariety;
        if (enoughVariety && !_canAbsorbMoreBudget(geminiPkg, modal)) {
          return geminiPkg;
        }
      }
    }

    return _smartCalculatePackage(
      modal: modal,
      targetPorsi: targetPorsi,
      productType: productType,
      priority: priority,
      catalog: workingCatalog,
      categorySlug: categorySlug,
    );
  }

  static bool _canAbsorbMoreBudget(AIRecommendationPackage pkg, double modal) {
    if (modal < 1000 || pkg.items.isEmpty) return false;
    final remaining = modal - pkg.totalModalValue;
    if (pkg.totalModalValue >= modal * 0.75) return false;
    for (final item in pkg.items) {
      final stockCap = item.product?.availableQuota ?? 1000;
      if (item.unitPrice > 0 &&
          item.unitPrice <= remaining &&
          item.qty < stockCap) {
        return true;
      }
    }
    return false;
  }

  static Future<List<ProductModel>> _resolveWorkingCatalog(
    List<ProductModel> catalog, {
    required bool fetchIfEmpty,
  }) async {
    var list = catalog;
    if (list.isEmpty && fetchIfEmpty) {
      try {
        list = await CatalogService.fetchMenus();
      } catch (e) {
        debugPrint('Fetch catalog for AI error: $e');
        list = CatalogService.cachedMenus;
      }
    }
    // Hanya izinkan menu aktif, tokonya buka, harga valid, dan stok masih tersedia.
    return list
        .where(
          (m) =>
              m.isMerchantOpen &&
              m.price > 0 &&
              (m.availableQuota == null || m.availableQuota! > 0),
        )
        .toList();
  }

  static Future<AIRecommendationPackage?> _tryBackendRecommendations({
    required double modal,
    required int targetPorsi,
    required String productType,
    required int priority,
    String? categorySlug,
    String? customNote,
  }) async {
    bool hasToken = false;
    try {
      hasToken = await ApiClient.hasBackendToken();
    } catch (_) {
      hasToken = false;
    }
    if (!hasToken) return null;

    final modeText = priority == 0
        ? 'Fokus pilih 1 menu yang paling cocok dengan margin optimal'
        : 'Pilih kombinasi variasi beberapa menu dari toko yang tersedia';
    final catText = (categorySlug != null && categorySlug.trim().isNotEmpty)
        ? 'kategori $productType '
        : '';
    final noteText = (customNote != null && customNote.trim().isNotEmpty)
        ? ' Catatan: ${customNote.trim()}.'
        : '';
    final rawQuestion =
        'Rekomendasi $catText${targetPorsi > 0 ? '$targetPorsi porsi ' : ''}anggaran Rp ${modal.round()}. $modeText.$noteText';
    final question = rawQuestion.length > 490
        ? rawQuestion.substring(0, 490)
        : rawQuestion;

    try {
      final body = <String, dynamic>{
        'question': question,
        if (modal >= 1000) 'budget': modal.round().clamp(1000, 100000000),
        if (targetPorsi >= 1) 'portions': targetPorsi.clamp(1, 1000),
        if (categorySlug != null && categorySlug.trim().isNotEmpty)
          'category': categorySlug.trim(),
      };

      final res = await ApiClient.post(
        '/assistant/recommendations',
        body: body,
      );
      final data = res['data'];
      if (data is! Map<String, dynamic>) return null;

      return _packageFromBackendData(
        data: data,
        modal: modal,
        priority: priority,
      );
    } catch (e) {
      debugPrint('Backend /assistant/recommendations fallback: $e');
      return null;
    }
  }

  static AIRecommendationPackage? _packageFromBackendData({
    required Map<String, dynamic> data,
    required double modal,
    required int priority,
  }) {
    final rawGroups = data['groups'];
    if (rawGroups is! List || rawGroups.isEmpty) return null;

    final selections = <_SelectedMenuQty>[];
    final seenMenuKeys = <String>{};

    for (final g in rawGroups.whereType<Map<String, dynamic>>()) {
      final rawItems = g['items'];
      if (rawItems is! List || rawItems.isEmpty) continue;
      final merchantMap = g['merchant'] is Map<String, dynamic>
          ? g['merchant'] as Map<String, dynamic>
          : const <String, dynamic>{};
      final groupMerchantName =
          (merchantMap['business_name'] ?? 'Mitra KateringKita').toString();
      final groupMerchantId = (merchantMap['id'] as num?)?.toInt();
      final groupMerchantSlug = merchantMap['slug']?.toString();

      for (final line in rawItems.whereType<Map<String, dynamic>>()) {
        final rawMenu = line['menu'];
        if (rawMenu is! Map<String, dynamic>) continue;
        final product = ProductModel.fromBackendJson(rawMenu);
        if (!product.isMerchantOpen ||
            product.price <= 0 ||
            (product.availableQuota != null && product.availableQuota! <= 0)) {
          continue;
        }
        final dedupeKey = product.backendMenuId != null
            ? 'id:${product.backendMenuId}'
            : product.name.trim().toLowerCase();
        if (!seenMenuKeys.add(dedupeKey)) continue;

        final qty = ((line['qty'] as num?)?.toInt() ?? 1).clamp(1, 1000);
        selections.add(
          _SelectedMenuQty(
            product: product,
            qty: qty,
            vendorName:
                product.vendor.isNotEmpty ? product.vendor : groupMerchantName,
            merchantId: product.merchantId ?? groupMerchantId,
            merchantSlug: product.merchantSlug ?? groupMerchantSlug,
            reason: line['reason']?.toString(),
          ),
        );
        if (priority == 0 || selections.length >= _maxVarietyMenus) break;
      }
      if (priority == 0 && selections.isNotEmpty) break;
      if (selections.length >= _maxVarietyMenus) break;
    }

    if (selections.isEmpty) return null;

    final summary = data['summary']?.toString().trim();
    return _buildPackageFromSelections(
      selections: selections,
      modal: modal,
      priority: priority,
      explanation: (summary != null && summary.isNotEmpty)
          ? summary
          : 'Rekomendasi disusun langsung dari menu aktif yang tersedia di server.',
    );
  }

  static Future<AIRecommendationPackage?> _tryClientGeminiRecommendation({
    required String apiKey,
    required double modal,
    required int targetPorsi,
    required String productType,
    required int priority,
    required List<ProductModel> catalog,
    String? categorySlug,
  }) async {
    final candidates = _filterCatalog(
      catalog: catalog,
      categorySlug: categorySlug,
      productType: productType,
    );
    if (candidates.isEmpty) return null;

    for (final modelName in GeminiConfig.candidateModels) {
      try {
        final model = GenerativeModel(
          model: modelName,
          apiKey: apiKey,
          systemInstruction: Content.system(
            _buildDynamicKnowledgeBase(candidates),
          ),
          generationConfig: GenerationConfig(
            responseMimeType: 'application/json',
            temperature: 0.3,
          ),
        );

        final priorityRule = priority == 0
            ? 'Pilih TEPAT 1 MENU unggulan dari katalog di atas yang paling optimal.'
            : 'Pilih maksimal $_maxVarietyMenus VARIASI MENU BERBEDA lintas toko aktif dari katalog di atas sesuai kategori ($productType).';

        final prompt = '''
Pilih menu HANYA dari KATALOG MENU AKTIF DI SERVER di system instruction.
Parameter pembeli:
- Anggaran maksimal: Rp ${modal.round()}
- Target porsi: $targetPorsi porsi
- Kategori diinginkan: $productType
- $priorityRule

Balas HANYA JSON valid:
{
  "items": [
    { "menuId": 1, "name": "Nama Persis", "qty": 10 }
  ],
  "explanation": "Alasan singkat rekomendasi"
}
''';

        final response = await model
            .generateContent([Content.text(prompt)])
            .timeout(const Duration(seconds: 12));
        final rawText = response.text;
        if (rawText == null || rawText.isEmpty) continue;

        final decoded = jsonDecode(_cleanJsonString(rawText));
        if (decoded is! Map<String, dynamic>) continue;
        final rawItems = decoded['items'];
        if (rawItems is! List || rawItems.isEmpty) continue;

        final selections = <_SelectedMenuQty>[];
        final seenIds = <String>{};
        double runningTotal = 0;

        for (final entry in rawItems.whereType<Map>()) {
          final parsedId = (entry['menuId'] as num?)?.toInt();
          final parsedName = (entry['name'] ?? '').toString().trim().toLowerCase();
          final matched = _findInCatalog(
            candidates,
            menuId: parsedId,
            nameLower: parsedName,
          );
          if (matched == null ||
              matched.price <= 0 ||
              !matched.isMerchantOpen) {
            continue;
          }

          final dedupeKey = matched.backendMenuId != null
              ? 'id:${matched.backendMenuId}'
              : matched.name.trim().toLowerCase();
          if (!seenIds.add(dedupeKey)) continue;

          final stockCap = matched.availableQuota ?? 1000;
          if (stockCap <= 0) continue;

          final budgetLeft = modal - runningTotal;
          final maxByBudget = (budgetLeft / matched.price).floor();
          if (maxByBudget < 1) continue;

          final desiredQty = ((entry['qty'] as num?)?.toInt() ?? 1).clamp(1, 1000);
          final safeQty = min(desiredQty, min(stockCap, maxByBudget));
          if (safeQty < 1) continue;

          runningTotal += matched.price * safeQty;
          selections.add(
            _SelectedMenuQty(
              product: matched,
              qty: safeQty,
              vendorName: matched.vendor,
              merchantId: matched.merchantId,
              merchantSlug: matched.merchantSlug,
            ),
          );
          if (priority == 0 || selections.length >= _maxVarietyMenus) break;
        }

        if (selections.isEmpty) continue;
        return _buildPackageFromSelections(
          selections: selections,
          modal: modal,
          priority: priority,
          explanation: decoded['explanation']?.toString(),
        );
      } catch (e) {
        debugPrint('Gemini ($modelName) recommendation fallback: $e');
      }
    }
    return null;
  }

  // ==================== INTERACTIVE CHAT AI ====================

  static Future<AIChatResponse> chatWithAssistant({
    required String userMessage,
    required List<AIChatEntry> history,
    required AIRecommendationPackage currentPackage,
    required String userName,
    required double currentModal,
    required int currentPorsi,
    List<ProductModel> catalog = const [],
    String? categorySlug,
    bool tryBackend = true,
  }) async {
    final query = userMessage.trim();
    if (query.isEmpty) {
      return AIChatResponse(
        replyText: 'Silakan tulis pertanyaan atau kebutuhan kateringmu ya!',
      );
    }

    if (_isOutOfScope(query)) {
      return AIChatResponse(
        replyText:
            'Halo $userName! Sebagai **Asisten Virtual KateringKita**, saya hanya dapat membantu seputar **rekomendasi menu dari katalog aktif, simulasi modal & keuntungan, info toko mitra, serta pemesanan di KateringKita**.\n\nAda menu atau paket acara yang ingin kamu cari?',
      );
    }

    final workingCatalog = await _resolveWorkingCatalog(
      catalog,
      fetchIfEmpty: tryBackend,
    );

    final effectiveModal = currentModal >= 1000 ? currentModal : 100000.0;

    if (tryBackend && _looksLikeRecommendationQuery(query)) {
      final serverChatPkg = await _tryBackendChatRecommendation(
        query: query,
        modal: effectiveModal,
        portions: currentPorsi,
        categorySlug: categorySlug,
      );
      if (serverChatPkg != null) {
        return serverChatPkg;
      }
    }

    final apiKey = await GeminiConfig.getApiKey();
    if (apiKey != null &&
        apiKey.isNotEmpty &&
        apiKey.startsWith('AIza') &&
        workingCatalog.isNotEmpty) {
      for (final modelName in GeminiConfig.candidateModels) {
        try {
          final model = GenerativeModel(
            model: modelName,
            apiKey: apiKey,
            systemInstruction: Content.system(
              _buildDynamicKnowledgeBase(workingCatalog),
            ),
            generationConfig: GenerationConfig(
              responseMimeType: 'application/json',
              temperature: 0.4,
            ),
          );

          final activeItemsStr = currentPackage.items.isEmpty
              ? 'Belum ada paket aktif'
              : currentPackage.items
                  .map((e) => '${e.title} (Rp ${e.pricePerPcs}) - ${e.vendor}')
                  .join(', ');

          final prompt = '''
User: $userName
Budget saat ini: Rp ${currentModal.round()}
Target porsi: $currentPorsi porsi
Paket aktif: $activeItemsStr
Pesan user: "$query"

Jawab HANYA memakai menu dan toko dari KATALOG MENU AKTIF DI SERVER. Jangan pernah menyebut toko atau menu di luar katalog server.
Balas HANYA JSON:
{
  "replyText": "Jawaban ramah Bahasa Indonesia",
  "shouldUpdatePackage": false
}
''';

          final response = await model
              .generateContent([Content.text(prompt)])
              .timeout(const Duration(seconds: 10));
          final rawText = response.text;
          if (rawText != null && rawText.isNotEmpty) {
            final data = jsonDecode(_cleanJsonString(rawText));
            if (data is Map<String, dynamic>) {
              final replyText = (data['replyText'] ?? '').toString().trim();
              if (replyText.isNotEmpty) {
                return AIChatResponse(replyText: replyText);
              }
            }
          }
        } catch (e) {
          debugPrint('Gemini ($modelName) chat fallback: $e');
        }
      }
    }

    await Future.delayed(const Duration(milliseconds: 250));
    return _smartChatEngine(
      userMessage: query,
      currentPackage: currentPackage,
      userName: userName,
      currentModal: currentModal,
      currentPorsi: currentPorsi,
      catalog: workingCatalog,
      categorySlug: categorySlug,
    );
  }

  static Future<AIChatResponse?> _tryBackendChatRecommendation({
    required String query,
    required double modal,
    required int portions,
    String? categorySlug,
  }) async {
    bool hasToken = false;
    try {
      hasToken = await ApiClient.hasBackendToken();
    } catch (_) {
      hasToken = false;
    }
    if (!hasToken || query.trim().length < 3) return null;

    try {
      final safeQuestion =
          query.trim().length > 490 ? query.trim().substring(0, 490) : query.trim();
      final body = <String, dynamic>{
        'question': safeQuestion,
        if (modal >= 1000) 'budget': modal.round().clamp(1000, 100000000),
        if (portions >= 1) 'portions': portions.clamp(1, 1000),
        if (categorySlug != null && categorySlug.trim().isNotEmpty)
          'category': categorySlug.trim(),
      };
      final res = await ApiClient.post('/assistant/recommendations', body: body);
      final data = res['data'];
      if (data is! Map<String, dynamic>) return null;

      final summary = (data['summary'] ?? '').toString().trim();
      final pkg = _packageFromBackendData(
        data: data,
        modal: modal,
        priority: 1,
      );

      if (pkg != null && pkg.items.isNotEmpty) {
        final itemSummary = pkg.items
            .map((e) => '• **${e.title}** — Rp ${e.pricePerPcs}/pcs (${e.vendor})')
            .join('\n');
        return AIChatResponse(
          replyText:
              '${summary.isNotEmpty ? '$summary\n\n' : ''}Paket di atas sudah diperbarui sesuai menu aktif di server:\n$itemSummary\n\nTotal modal terpakai: **${pkg.modalTerpakai}**.',
          updatedPackage: pkg,
        );
      }

      if (summary.isNotEmpty) {
        return AIChatResponse(replyText: summary);
      }
      return null;
    } catch (e) {
      debugPrint('Backend chat recommendation fallback: $e');
      return null;
    }
  }

  // ==================== KALKULATOR KATALOG LIVE (NO MOCK) ====================

  static AIRecommendationPackage _smartCalculatePackage({
    required double modal,
    required int targetPorsi,
    required String productType,
    required int priority,
    required List<ProductModel> catalog,
    String? categorySlug,
  }) {
    if (catalog.isEmpty) {
      return AIRecommendationPackage(
        items: const [],
        modalTerpakai: 'Rp 0',
        sisaModal: 'Rp ${_fmtNum(modal.round())}',
        saranHargaJual: 'Rp 0',
        estimasiProfit: '+0%\n(Rp 0)',
        roiLabel: 'Belum Tersedia',
        totalModalValue: 0,
        explanation:
            'Belum ada menu aktif di server saat ini. Pastikan toko mitra buka dan memiliki stok menu tersedia.',
      );
    }

    final pool = _filterCatalog(
      catalog: catalog,
      categorySlug: categorySlug,
      productType: productType,
    ).where((m) => m.price > 0 && m.isMerchantOpen).toList();

    if (pool.isEmpty) {
      return AIRecommendationPackage(
        items: const [],
        modalTerpakai: 'Rp 0',
        sisaModal: 'Rp ${_fmtNum(modal.round())}',
        saranHargaJual: 'Rp 0',
        estimasiProfit: '+0%\n(Rp 0)',
        roiLabel: 'Belum Tersedia',
        totalModalValue: 0,
        explanation:
            'Belum ada menu aktif yang tersedia pada kategori "$productType" saat ini (toko sedang tutup atau stok habis).',
      );
    }

    final selections = <_SelectedMenuQty>[];

    if (priority == 0) {
      // Profit Maksimal: strictly 1 active menu from any open store maximizing budget utilization
      final sorted = List<ProductModel>.from(pool)
        ..sort((a, b) {
          final aFit = a.price <= modal ? 1 : 0;
          final bFit = b.price <= modal ? 1 : 0;
          if (bFit != aFit) return bFit.compareTo(aFit);
          final aCap = a.availableQuota ?? 1000;
          final bCap = b.availableQuota ?? 1000;
          final aSpend = min(aCap, (modal / a.price).floor()) * a.price;
          final bSpend = min(bCap, (modal / b.price).floor()) * b.price;
          if (bSpend != aSpend) return bSpend.compareTo(aSpend);
          return a.price.compareTo(b.price);
        });

      final best = sorted.first;
      final stockCap = best.availableQuota ?? 1000;
      final maxAffordable = (modal / best.price).floor();
      if (maxAffordable < 1) {
        return AIRecommendationPackage(
          items: const [],
          modalTerpakai: 'Rp 0',
          sisaModal: 'Rp ${_fmtNum(modal.round())}',
          saranHargaJual: 'Rp 0',
          estimasiProfit: '+0%\n(Rp 0)',
          roiLabel: 'Modal Kurang',
          totalModalValue: 0,
          explanation:
              'Anggaran Rp ${_fmtNum(modal.round())} belum cukup untuk menu termurah yang tersedia (${best.name} — Rp ${_fmtNum(best.price.round())}).',
        );
      }

      final qty = min(stockCap, maxAffordable).clamp(1, 1000);

      selections.add(
        _SelectedMenuQty(
          product: best,
          qty: qty,
          vendorName: best.vendor,
          merchantId: best.merchantId,
          merchantSlug: best.merchantSlug,
        ),
      );
    } else {
      // Variasi Menu: pilih maksimal 5 menu beragam LINTAS TOKO aktif dalam kategori
      final affordable = pool.where((m) => m.price <= modal).toList()
        ..sort((a, b) => a.price.compareTo(b.price));

      if (affordable.isEmpty) {
        final cheapest = (List<ProductModel>.from(pool)
              ..sort((a, b) => a.price.compareTo(b.price)))
            .first;
        return AIRecommendationPackage(
          items: const [],
          modalTerpakai: 'Rp 0',
          sisaModal: 'Rp ${_fmtNum(modal.round())}',
          saranHargaJual: 'Rp 0',
          estimasiProfit: '+0%\n(Rp 0)',
          roiLabel: 'Modal Kurang',
          totalModalValue: 0,
          explanation:
              'Anggaran Rp ${_fmtNum(modal.round())} belum cukup untuk menu termurah yang tersedia (${cheapest.name} — Rp ${_fmtNum(cheapest.price.round())}).',
        );
      }

      // Kelompokkan per toko buka, urutkan per harga termurah dalam masing-masing toko
      final byMerchant = <String, List<ProductModel>>{};
      for (final m in affordable) {
        final key = m.merchantId != null
            ? 'id:${m.merchantId}'
            : 'name:${m.vendor.trim().toLowerCase()}';
        byMerchant.putIfAbsent(key, () => []).add(m);
      }
      final merchantQueues = byMerchant.values.toList()
        ..sort((a, b) => a.first.price.compareTo(b.first.price));

      // Round-robin lintas toko: utamakan kategori yang belum terpilih dahulu, maks 5 menu
      final targetVarietyCount = min(_maxVarietyMenus, affordable.length);
      final candidates = <ProductModel>[];
      final pickedIds = <String>{};
      final pickedCategories = <String>{};

      String menuKey(ProductModel m) =>
          m.backendMenuId != null ? 'id:${m.backendMenuId}' : m.id;

      // Pass A: round-robin lintas toko dengan variasi kategori berbeda
      bool added = true;
      while (candidates.length < targetVarietyCount && added) {
        added = false;
        for (final queue in merchantQueues) {
          if (candidates.length >= targetVarietyCount) break;
          ProductModel? pick;
          for (final m in queue) {
            if (pickedIds.contains(menuKey(m))) continue;
            final cat = m.categorySlug.trim().toLowerCase();
            if (cat.isNotEmpty && !pickedCategories.contains(cat)) {
              pick = m;
              break;
            }
          }
          pick ??= queue.where((m) => !pickedIds.contains(menuKey(m))).firstOrNull;
          if (pick != null) {
            pickedIds.add(menuKey(pick));
            final cat = pick.categorySlug.trim().toLowerCase();
            if (cat.isNotEmpty) pickedCategories.add(cat);
            candidates.add(pick);
            added = true;
          }
        }
      }

      double budgetLeft = modal;

      // Pass 1: pastikan tiap variasi menu mendapat minimal 1 porsi selama budget cukup
      final pickedQtys = <int, int>{};
      for (int i = 0; i < candidates.length; i++) {
        final m = candidates[i];
        final stock = m.availableQuota ?? 1000;
        if (stock <= 0 || budgetLeft < m.price) continue;
        pickedQtys[i] = 1;
        budgetLeft -= m.price;
      }

      // Pass 2: maksimalkan pemanfaatan modal secara merata lintas variasi menu hingga sisa budget / stok habis
      bool progress = true;
      while (progress) {
        progress = false;
        for (int i = 0; i < candidates.length; i++) {
          if (!pickedQtys.containsKey(i)) continue;
          final m = candidates[i];
          final currentQty = pickedQtys[i]!;
          final stock = m.availableQuota ?? 1000;
          if (currentQty >= stock || budgetLeft < m.price) continue;
          pickedQtys[i] = currentQty + 1;
          budgetLeft -= m.price;
          progress = true;
        }
      }

      for (final entry in pickedQtys.entries) {
        final m = candidates[entry.key];
        selections.add(
          _SelectedMenuQty(
            product: m,
            qty: entry.value,
            vendorName: m.vendor,
            merchantId: m.merchantId,
            merchantSlug: m.merchantSlug,
          ),
        );
      }
    }

    if (selections.isEmpty) {
      return AIRecommendationPackage(
        items: const [],
        modalTerpakai: 'Rp 0',
        sisaModal: 'Rp ${_fmtNum(modal.round())}',
        saranHargaJual: 'Rp 0',
        estimasiProfit: '+0%\n(Rp 0)',
        roiLabel: 'Belum Tersedia',
        totalModalValue: 0,
        explanation: 'Belum ada kombinasi menu aktif yang sesuai anggaran.',
      );
    }

    final storeCount =
        selections.map((s) => s.vendorName.toLowerCase()).toSet().length;
    final reason = priority == 0
        ? 'Fokus 1 menu terbaik dari ${selections.first.vendorName} (${selections.first.product.name}) sesuai kategori & stok aktif.'
        : 'Menampilkan ${selections.length} variasi menu aktif dari $storeCount toko (maks. $_maxVarietyMenus variasi agar tetap ringkas).';

    return _buildPackageFromSelections(
      selections: selections,
      modal: modal,
      priority: priority,
      explanation: reason,
    );
  }

  static int _suggestSellPrice(int unitCost) {
    if (unitCost <= 0) return 0;
    return max(unitCost + 1000, ((unitCost * 1.25) / 500).ceil() * 500);
  }

  static AIRecommendationPackage _buildPackageFromSelections({
    required List<_SelectedMenuQty> selections,
    required double modal,
    required int priority,
    String? explanation,
  }) {
    int totalUsed = 0;
    int totalRevenue = 0;
    final items = <RecommendationItem>[];

    for (final s in selections) {
      final priceInt = s.product.price.round();
      final suggestedSell = _suggestSellPrice(priceInt);
      totalUsed += priceInt * s.qty;
      totalRevenue += suggestedSell * s.qty;
      final unit = (s.product.unitLabel ?? 'Porsi').trim();
      final displayUnit =
          unit.isEmpty ? 'Porsi' : unit[0].toUpperCase() + unit.substring(1);

      items.add(
        RecommendationItem(
          title: '${s.product.name} (${s.qty} $displayUnit)',
          pricePerPcs: _fmtNum(priceInt),
          vendor: s.vendorName,
          imagePath: s.product.image,
          qty: s.qty,
          unitPrice: s.product.price,
          menuId: s.product.backendMenuId,
          merchantId: s.merchantId,
          merchantSlug: s.merchantSlug,
          suggestedSellPrice: _fmtNum(suggestedSell),
          suggestedSellValue: suggestedSell.toDouble(),
          product: s.product,
        ),
      );
    }

    final estProfit = max(0, totalRevenue - totalUsed);
    final profitPct = totalUsed > 0 ? ((estProfit / totalUsed) * 100).round() : 0;
    final sisa = max(0, modal.round() - totalUsed);
    final singleSellLabel = items.length == 1
        ? 'Rp ${_fmtNum(items.first.suggestedSellValue.round())}'
        : 'Sesuai Item';

    return AIRecommendationPackage(
      items: items,
      modalTerpakai: 'Rp ${_fmtNum(totalUsed)}',
      sisaModal: 'Rp ${_fmtNum(sisa)}',
      saranHargaJual: singleSellLabel,
      estimasiOmzet: 'Rp ${_fmtNum(totalRevenue)}',
      estimasiProfit: '+$profitPct%\n(Rp ${_fmtNum(estProfit)})',
      roiLabel: priority == 0 ? 'Profit Optimal' : 'Variasi Seimbang',
      totalModalValue: totalUsed.toDouble(),
      explanation: explanation,
    );
  }

  static AIChatResponse _smartChatEngine({
    required String userMessage,
    required AIRecommendationPackage currentPackage,
    required String userName,
    required double currentModal,
    required int currentPorsi,
    required List<ProductModel> catalog,
    String? categorySlug,
  }) {
    final lower = userMessage.toLowerCase().trim();

    if (catalog.isEmpty) {
      return AIChatResponse(
        replyText:
            'Maaf $userName, saat ini belum ada menu aktif yang tersedia di server KateringKita. Coba muat ulang halaman Beranda atau tunggu toko mitra membuka menu.',
      );
    }

    // 1. Cek apakah user meminta menu atau kata kunci spesifik yang ADA di katalog server
    final keywordMatches = catalog.where((m) {
      final hay =
          '${m.name} ${m.description} ${m.vendor} ${m.categoryName} ${m.categorySlug}'
              .toLowerCase();
      final words = lower
          .split(RegExp(r'\s+'))
          .where((w) => w.length >= 3 && !_chatStopWords.contains(w));
      return words.any(hay.contains);
    }).toList();

    if (keywordMatches.isNotEmpty) {
      final pkg = _smartCalculatePackage(
        modal: currentModal,
        targetPorsi: currentPorsi,
        productType: 'Semua Kategori',
        priority: keywordMatches.length > 1 ? 1 : 0,
        catalog: keywordMatches,
      );
      final listText = pkg.items
          .map((e) => '• **${e.title}** — Rp ${e.pricePerPcs}/pcs (${e.vendor})')
          .join('\n');
      return AIChatResponse(
        replyText:
            'Siap $userName! Dari katalog aktif di server, ini pilihan yang paling sesuai permintaanmu:\n\n$listText\n\nTotal modal terpakai: **${pkg.modalTerpakai}** (sisa ${pkg.sisaModal}). Paket di atas sudah diperbarui dan siap langsung di-checkout!',
        updatedPackage: pkg,
      );
    }

    // 2. Ubah mode variasi vs fokus profit
    if (lower.contains('variasi') ||
        lower.contains('banyak') ||
        lower.contains('macam') ||
        lower.contains('kombinasi')) {
      final pkg = _smartCalculatePackage(
        modal: currentModal,
        targetPorsi: currentPorsi,
        productType: 'Semua Kategori',
        priority: 1,
        catalog: catalog,
        categorySlug: categorySlug,
      );
      final listText = pkg.items
          .map((e) => '• **${e.title}** — Rp ${e.pricePerPcs}/pcs (${e.vendor})')
          .join('\n');
      return AIChatResponse(
        replyText:
            'Siap $userName! Paket di atas sudah diubah ke mode **Variasi Menu** menggunakan menu nyata dari server:\n\n$listText\n\nTotal terpakai **${pkg.modalTerpakai}**.',
        updatedPackage: pkg,
      );
    }

    if (lower.contains('profit') ||
        lower.contains('untung') ||
        lower.contains('hemat') ||
        lower.contains('murah')) {
      final pkg = _smartCalculatePackage(
        modal: currentModal,
        targetPorsi: currentPorsi,
        productType: 'Semua Kategori',
        priority: 0,
        catalog: catalog,
        categorySlug: categorySlug,
      );
      final listText = pkg.items
          .map((e) => '• **${e.title}** — Rp ${e.pricePerPcs}/pcs (${e.vendor})')
          .join('\n');
      return AIChatResponse(
        replyText:
            'Oke $userName! Ini pilihan **Profit Optimal** dari menu server aktif saat ini:\n\n$listText\n\nModal terpakai **${pkg.modalTerpakai}** dengan estimasi profit **${pkg.estimasiProfit.replaceAll("\n", " ")}**.',
        updatedPackage: pkg,
      );
    }

    // 3. Cek permintaan ubah budget (contoh "budget 300rb", "modal 200000")
    final budgetMatch = RegExp(r'(?:budget|modal|anggaran)\s*(?:rp)?\s*(\d[\d.,]*)\s*(rb|ribu|k|jt|juta)?')
        .firstMatch(lower);
    if (budgetMatch != null) {
      final parsed = _parseIndonesianMoney(
        budgetMatch.group(1) ?? '',
        budgetMatch.group(2),
      );
      if (parsed != null && parsed >= 1000) {
        final pkg = _smartCalculatePackage(
          modal: parsed,
          targetPorsi: currentPorsi,
          productType: 'Semua Kategori',
          priority: 1,
          catalog: catalog,
          categorySlug: categorySlug,
        );
        return AIChatResponse(
          replyText:
              'Baik $userName, paket sudah dihitung ulang untuk anggaran **Rp ${_fmtNum(parsed.round())}** menggunakan katalog server aktif.\nTotal terpakai: **${pkg.modalTerpakai}** (${pkg.items.length} menu).',
          updatedPackage: pkg,
        );
      }
    }

    // 4. Tampilkan daftar menu & toko yang benar-benar ada di server saat ini
    final preview = catalog
        .take(5)
        .map(
          (m) =>
              '• **${m.name}** — Rp ${_fmtNum(m.price.round())}/${m.unitLabel ?? 'porsi'} (${m.vendor})',
        )
        .join('\n');

    final activeVendorCount =
        catalog.map((e) => e.vendor.trim()).where((e) => e.isNotEmpty).toSet().length;

    return AIChatResponse(
      replyText:
          'Halo $userName! Saat ini ada **${catalog.length} menu aktif** dari **$activeVendorCount toko** di server KateringKita:\n\n$preview\n\nKetik nama menu di atas, sebutkan **budget baru** (misal *"budget 300rb"*), atau ketik **"variasi menu"** / **"profit maksimal"** untuk memperbarui paketmu.',
    );
  }

  // ==================== HELPERS ====================

  static List<ProductModel> _filterCatalog({
    required List<ProductModel> catalog,
    String? categorySlug,
    required String productType,
  }) {
    final slug = categorySlug?.trim().toLowerCase() ?? '';
    if (slug.isNotEmpty && slug != 'all') {
      return catalog
          .where((m) => m.categorySlug.trim().toLowerCase() == slug)
          .toList();
    }

    final typeLower = productType.trim().toLowerCase();
    if (typeLower.isEmpty ||
        typeLower == 'semua' ||
        typeLower == 'semua menu' ||
        typeLower == 'semua kategori') {
      return catalog;
    }

    final words =
        typeLower.split(RegExp(r'\s+')).where((w) => w.length >= 3).toList();
    if (words.isEmpty) return catalog;

    return catalog.where((m) {
      final hay = '${m.categoryName} ${m.categorySlug}'.toLowerCase();
      return words.any(hay.contains);
    }).toList();
  }

  static ProductModel? _findInCatalog(
    List<ProductModel> catalog, {
    int? menuId,
    required String nameLower,
  }) {
    if (menuId != null) {
      for (final m in catalog) {
        if (m.backendMenuId == menuId) return m;
      }
    }
    if (nameLower.isNotEmpty) {
      for (final m in catalog) {
        if (m.name.trim().toLowerCase() == nameLower) return m;
      }
      for (final m in catalog) {
        final cName = m.name.trim().toLowerCase();
        if (cName.contains(nameLower) || nameLower.contains(cName)) return m;
      }
    }
    return null;
  }

  static bool _looksLikeRecommendationQuery(String query) {
    final lower = query.toLowerCase();
    const keywords = [
      'cari',
      'carikan',
      'rekomendasi',
      'menu',
      'paket',
      'ganti',
      'ubah',
      'variasi',
      'profit',
      'budget',
      'modal',
      'anggaran',
      'porsi',
      'murah',
      'hemat',
      'nasi',
      'ayam',
      'minum',
      'es',
      'teh',
      'kopi',
      'snack',
      'martabak',
      'danus',
    ];
    return keywords.any(lower.contains);
  }

  static bool _isOutOfScope(String query) {
    final lower = query.toLowerCase();
    const outOfScopeKeywords = [
      'coding',
      'koding',
      'python',
      'javascript',
      'flutter',
      'dart',
      'html',
      'css',
      'sql',
      'presiden',
      'politik',
      'pemilu',
      'skripsi',
      'kalkulus',
      'integral',
      'turunan',
      'fisika',
      'kimia',
      'sepakbola',
      'mobile legends',
      'valorant',
      'pacar',
      'anime',
    ];
    return outOfScopeKeywords.any(lower.contains);
  }

  static double? _parseIndonesianMoney(String numPart, String? unit) {
    final clean = numPart.replaceAll('.', '').replaceAll(',', '');
    final base = double.tryParse(clean);
    if (base == null) return null;
    if (unit == 'rb' || unit == 'ribu' || unit == 'k') return base * 1000;
    if (unit == 'jt' || unit == 'juta') return base * 1000000;
    return base;
  }

  static const Set<String> _chatStopWords = {
    'yang',
    'dan',
    'untuk',
    'buat',
    'mau',
    'minta',
    'tolong',
    'cari',
    'carikan',
    'menu',
    'apa',
    'ada',
    'dong',
    'aja',
    'saja',
    'dengan',
    'dari',
    'rekomendasi',
    'paket',
  };

  static String _fmtNum(int value) {
    final str = value.toString();
    final buffer = StringBuffer();
    for (int i = 0; i < str.length; i++) {
      if (i > 0 && (str.length - i) % 3 == 0) {
        buffer.write('.');
      }
      buffer.write(str[i]);
    }
    return buffer.toString();
  }

  static String _cleanJsonString(String raw) {
    String clean = raw.trim();
    if (clean.startsWith('```json')) {
      clean = clean.substring(7);
    } else if (clean.startsWith('```')) {
      clean = clean.substring(3);
    }
    if (clean.endsWith('```')) {
      clean = clean.substring(0, clean.length - 3);
    }
    return clean.trim();
  }
}

class _SelectedMenuQty {
  final ProductModel product;
  final int qty;
  final String vendorName;
  final int? merchantId;
  final String? merchantSlug;
  final String? reason;

  const _SelectedMenuQty({
    required this.product,
    required this.qty,
    required this.vendorName,
    this.merchantId,
    this.merchantSlug,
    this.reason,
  });
}
