import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/stl_mesh.dart';
import '../../domain/models/stl_model_entry.dart';
import '../../domain/services/stl_parser.dart';
import '../../domain/services/threemf_packager.dart';
import '../services/cloudflare_r2_service.dart';
import '../services/platform/file_bridge.dart';
import '../services/supabase_service.dart';

class StlCatalogRepository {
  StlCatalogRepository({
    required PlatformFileBridge fileBridge,
    SupabaseCloudService? supabaseService,
    CloudflareR2StorageService? r2StorageService,
    StlParser? stlParser,
    ThreeMfPackager? threeMfPackager,
  })  : _fileBridge = fileBridge,
        _supabase = supabaseService,
        _r2 = r2StorageService,
        _stlParser = stlParser ?? const StlParser(),
        _threeMfPackager = threeMfPackager ?? const ThreeMfPackager();

  static const String _catalogPrefsKey = 'stl_bridge_catalog_v2';

  final PlatformFileBridge _fileBridge;
  final SupabaseCloudService? _supabase;
  final CloudflareR2StorageService? _r2;
  final StlParser _stlParser;
  final ThreeMfPackager _threeMfPackager;

  final Map<String, StlMesh> _meshCache = {};
  List<StlModelEntry> _entries = [];

  bool get _isCloudActive => _supabase != null && _supabase.isCloudEnabled;

  Future<List<StlModelEntry>> loadCatalog() async {
    final prefs = await SharedPreferences.getInstance();
    final rawJson = prefs.getString(_catalogPrefsKey);

    List<StlModelEntry> localEntries;
    if (rawJson != null && rawJson.isNotEmpty) {
      final decoded = jsonDecode(rawJson) as List<dynamic>;
      localEntries = decoded
          .map((e) => StlModelEntry.fromJson(e as Map<String, dynamic>))
          .toList();
    } else {
      localEntries = await _seedInitialCatalog();
      await _persistCatalog(prefs, localEntries);
    }

    if (_isCloudActive) {
      try {
        final cloudEntries = await _supabase!.fetchCatalogModels();
        // Combine cloud entries (Supabase + R2) first, keeping starter procedural presets if not duplicated
        final cloudIds = cloudEntries.map((e) => e.id).toSet();
        final fallbackSeeds = localEntries
            .where((e) => !e.isCloudStored && !cloudIds.contains(e.id))
            .toList();
        _entries = [...cloudEntries, ...fallbackSeeds];
        return List.unmodifiable(_entries);
      } catch (_) {
        // Fallback smoothly to cached/local entries if offline
      }
    }

    _entries = localEntries;
    return List.unmodifiable(_entries);
  }

  Future<List<StlModelEntry>> _seedInitialCatalog() async {
    final presets = <({
      String id,
      String key,
      String title,
      String desc,
      String author,
      ModelCategory cat,
      String material,
      int likes,
      int downloads,
      bool owned,
      bool saved,
      String fileName,
    })>[
      (
        id: 'seed_calib_cube',
        key: 'calibration_cube',
        title: 'XYZ Hassas Kalibrasyon Küpü (20mm)',
        desc:
            'Bambu Lab, Creality K1 ve Flashforge Adventurer 5M serisi hızlı yazıcılar için akış ve boyutsal doğruluk test bloğu.',
        author: 'PrintLab_TR',
        cat: ModelCategory.calibration,
        material: 'PLA',
        likes: 342,
        downloads: 1280,
        owned: false,
        saved: true,
        fileName: 'xyz_calibration_cube_20mm.stl',
      ),
      (
        id: 'seed_phone_stand',
        key: 'phone_stand',
        title: 'Ergonomik Masaüstü Telefon Standı',
        desc:
            'Desteksiz (support-free) tek parça basılabilir masaüstü telefon ve mini tablet tutucu. Şarj kablosu geçişine uygundur.',
        author: 'MakerAtolye',
        cat: ModelCategory.accessories,
        material: 'PLA+',
        likes: 518,
        downloads: 2140,
        owned: false,
        saved: true,
        fileName: 'ergonomic_phone_stand.stl',
      ),
      (
        id: 'seed_cable_clip',
        key: 'cable_clip',
        title: 'Çift Kanallı Masa Kenarı Kablo Klipsi',
        desc:
            '22 mm masa tablasına sıkı geçme oturan USB-C ve şarj kablosu düzenleyici klips.',
        author: 'CuraMaster',
        cat: ModelCategory.organizer,
        material: 'PETG',
        likes: 194,
        downloads: 760,
        owned: true,
        saved: true,
        fileName: 'desk_cable_clip_dual.stl',
      ),
      (
        id: 'seed_spiral_vase',
        key: 'spiral_vase',
        title: 'Low-Poly Burgulu Geometrik Vazo',
        desc:
            'Vase Mode (Spiralize Outer Contour) ile 45 dakikada basılabilen modern masa üstü kalemlik ve kuru çiçek vazosu.',
        author: 'GeoDesign3D',
        cat: ModelCategory.art,
        material: 'Silk PLA',
        likes: 629,
        downloads: 3090,
        owned: false,
        saved: false,
        fileName: 'twisted_poly_vase.stl',
      ),
      (
        id: 'seed_stepper_bracket',
        key: 'stepper_bracket',
        title: 'Güçlendirilmiş NEMA17 Step Motor Braketi',
        desc:
            'Yan destek bayraklı (gusseted) rijit NEMA17 motor bağlantı aparatı. %40 doluluk ve 4 duvar ile basılması önerilir.',
        author: 'MekanikGaraj',
        cat: ModelCategory.mechanical,
        material: 'ABS / ASA',
        likes: 276,
        downloads: 890,
        owned: false,
        saved: false,
        fileName: 'nema17_gusset_bracket.stl',
      ),
    ];

    final seeded = <StlModelEntry>[];
    for (final item in presets) {
      final bytes = ProceduralStlGenerator.generatePresetBytes(item.key);
      await _fileBridge.saveModelBytes(item.id, bytes);
      final mesh = _stlParser.parse(bytes);
      _meshCache[item.id] = mesh;

      seeded.add(
        StlModelEntry(
          id: item.id,
          title: item.title,
          description: item.desc,
          author: item.author,
          category: item.cat,
          recommendedMaterial: item.material,
          isPublic: true,
          isOwnedByUser: item.owned,
          isSavedToLibrary: item.saved,
          likesCount: item.likes,
          downloadsCount: item.downloads,
          triangleCount: mesh.triangleCount,
          widthMm: mesh.widthMm,
          depthMm: mesh.depthMm,
          heightMm: mesh.heightMm,
          volumeCm3: mesh.volumeCm3,
          estimatedGrams: mesh.estimatedPlaGrams,
          fileSizeBytes: bytes.length,
          fileName: item.fileName,
          hostedFileUrl:
              'https://raw.githubusercontent.com/huseyincanli20/stl-print-bridge/main/public_models/${item.fileName}',
          createdAt: DateTime.now().subtract(Duration(hours: seeded.length * 9)),
          proceduralPresetKey: item.key,
        ),
      );
    }

    return seeded;
  }

  Future<Uint8List> getModelStlBytes(StlModelEntry entry) async {
    final stored = await _fileBridge.readModelBytes(entry.id);
    if (stored != null && stored.isNotEmpty) {
      return stored;
    }

    if (entry.isCloudStored && _r2 != null) {
      final downloaded = await _r2.downloadObjectBytes(
        fileUrl: entry.hostedFileUrl,
        r2Key: entry.r2StlKey,
      );
      await _fileBridge.saveModelBytes(entry.id, downloaded);
      return downloaded;
    }

    if (entry.proceduralPresetKey != null) {
      final generated =
          ProceduralStlGenerator.generatePresetBytes(entry.proceduralPresetKey!);
      await _fileBridge.saveModelBytes(entry.id, generated);
      return generated;
    }
    throw StateError('STL dosya verisi bulunamadı: ${entry.fileName}');
  }

  Future<StlMesh> getModelMesh(StlModelEntry entry) async {
    final cached = _meshCache[entry.id];
    if (cached != null) return cached;

    final bytes = await getModelStlBytes(entry);
    final mesh = _stlParser.parse(bytes);
    _meshCache[entry.id] = mesh;
    return mesh;
  }

  StlMesh parsePreviewBytes(Uint8List bytes) {
    return _stlParser.parse(bytes);
  }

  Future<StlModelEntry> addUploadedModel({
    required String title,
    required String description,
    required String author,
    required ModelCategory category,
    required String recommendedMaterial,
    required bool isPublic,
    required String originalFileName,
    required Uint8List stlBytes,
  }) async {
    final mesh = _stlParser.parse(stlBytes);
    if (mesh.triangles.isEmpty) {
      throw const FormatException(
        'Seçilen STL dosyasında geçerli bir 3B üçgen yüzey (mesh) bulunamadı.',
      );
    }

    final cleanFileName = originalFileName.toLowerCase().endsWith('.stl')
        ? originalFileName.replaceAll(RegExp(r'[^\w\.\-]'), '_')
        : '${originalFileName.replaceAll(RegExp(r'[^\w\-]'), '_')}.stl';
    final effectiveCategory =
        category == ModelCategory.all ? ModelCategory.accessories : category;
    final cleanAuthor =
        author.trim().isEmpty ? 'Benim Atölyem' : author.trim();

    // Cloud Path: Upload binary .stl + auto-converted .3mf to Cloudflare R2 & metadata to Supabase PostgreSQL
    if (_isCloudActive && _r2 != null) {
      if (!_supabase!.isAuthenticated) {
        throw Exception(
          'Supabase + Cloudflare R2 bulutuna yükleme yapmak için önce "Bulut & Hesap" sekmesinden giriş yapın.',
        );
      }

      final threeMfBytes = _threeMfPackager.packMeshTo3mf(
        mesh: mesh,
        title: title.trim(),
        author: cleanAuthor,
      );

      final uploadedR2 = await _r2.uploadModelBundle(
        fileName: cleanFileName,
        isPublic: isPublic,
        stlBytes: stlBytes,
        threeMfBytes: threeMfBytes,
      );

      final cloudEntry = await _supabase.insertModelRow(
        title: title.trim(),
        description: description.trim(),
        author: cleanAuthor,
        category: effectiveCategory,
        recommendedMaterial: recommendedMaterial,
        isPublic: isPublic,
        triangleCount: mesh.triangleCount,
        widthMm: mesh.widthMm,
        depthMm: mesh.depthMm,
        heightMm: mesh.heightMm,
        volumeCm3: mesh.volumeCm3,
        estimatedGrams: mesh.estimatedPlaGrams,
        fileSizeBytes: stlBytes.length,
        fileName: cleanFileName,
        r2StlKey: uploadedR2.stlKey,
        r2ThreeMfKey: uploadedR2.threeMfKey,
        fileUrl: uploadedR2.stlUrl,
      );

      await _fileBridge.saveModelBytes(cloudEntry.id, stlBytes);
      _meshCache[cloudEntry.id] = mesh;
      _entries = [cloudEntry, ..._entries];
      return cloudEntry;
    }

    // Offline / Local Vault Fallback
    final id = 'usr_${DateTime.now().millisecondsSinceEpoch}';
    await _fileBridge.saveModelBytes(id, stlBytes);
    _meshCache[id] = mesh;

    final entry = StlModelEntry(
      id: id,
      title: title.trim(),
      description: description.trim(),
      author: cleanAuthor,
      category: effectiveCategory,
      recommendedMaterial: recommendedMaterial,
      isPublic: isPublic,
      isOwnedByUser: true,
      isSavedToLibrary: true,
      likesCount: isPublic ? 1 : 0,
      downloadsCount: 0,
      triangleCount: mesh.triangleCount,
      widthMm: mesh.widthMm,
      depthMm: mesh.depthMm,
      heightMm: mesh.heightMm,
      volumeCm3: mesh.volumeCm3,
      estimatedGrams: mesh.estimatedPlaGrams,
      fileSizeBytes: stlBytes.length,
      fileName: cleanFileName,
      hostedFileUrl: '',
      createdAt: DateTime.now(),
    );

    _entries = [entry, ..._entries];
    final prefs = await SharedPreferences.getInstance();
    await _persistLocalEntriesOnly(prefs);
    return entry;
  }

  Future<List<StlModelEntry>> toggleLibrarySave(String modelId) async {
    StlModelEntry? target;
    _entries = _entries.map((item) {
      if (item.id != modelId) return item;
      target = item.copyWith(isSavedToLibrary: !item.isSavedToLibrary);
      return target!;
    }).toList();

    if (target != null && target!.isCloudStored && _isCloudActive) {
      await _supabase!.setSavedToLibrary(modelId, target!.isSavedToLibrary);
    } else {
      final prefs = await SharedPreferences.getInstance();
      await _persistLocalEntriesOnly(prefs);
    }
    return List.unmodifiable(_entries);
  }

  Future<List<StlModelEntry>> togglePublicVisibility(String modelId) async {
    StlModelEntry? target;
    _entries = _entries.map((item) {
      if (item.id != modelId) return item;
      target = item.copyWith(isPublic: !item.isPublic);
      return target!;
    }).toList();

    if (target != null && target!.isCloudStored && _isCloudActive) {
      await _supabase!.updateModelVisibility(modelId, target!.isPublic);
    } else {
      final prefs = await SharedPreferences.getInstance();
      await _persistLocalEntriesOnly(prefs);
    }
    return List.unmodifiable(_entries);
  }

  Future<List<StlModelEntry>> incrementLike(String modelId) async {
    StlModelEntry? target;
    _entries = _entries.map((item) {
      if (item.id != modelId) return item;
      target = item.copyWith(likesCount: item.likesCount + 1);
      return target!;
    }).toList();

    if (target != null && target!.isCloudStored && _isCloudActive) {
      await _supabase!.callCounterRpc('increment_model_likes', modelId);
    } else {
      final prefs = await SharedPreferences.getInstance();
      await _persistLocalEntriesOnly(prefs);
    }
    return List.unmodifiable(_entries);
  }

  Future<List<StlModelEntry>> incrementDispatchCount(String modelId) async {
    StlModelEntry? target;
    _entries = _entries.map((item) {
      if (item.id != modelId) return item;
      target = item.copyWith(downloadsCount: item.downloadsCount + 1);
      return target!;
    }).toList();

    if (target != null && target!.isCloudStored && _isCloudActive) {
      await _supabase!.callCounterRpc('increment_model_downloads', modelId);
    } else {
      final prefs = await SharedPreferences.getInstance();
      await _persistLocalEntriesOnly(prefs);
    }
    return List.unmodifiable(_entries);
  }

  Future<List<StlModelEntry>> deleteUserModel(String modelId) async {
    final removed = _entries.where((e) => e.id == modelId).firstOrNull;
    _entries = _entries.where((e) => e.id != modelId).toList();
    _meshCache.remove(modelId);
    await _fileBridge.deleteModelBytes(modelId);

    if (removed != null && removed.isCloudStored && _isCloudActive) {
      await _r2?.deleteModelBundle(
        stlKey: removed.r2StlKey,
        threeMfKey: removed.r2ThreeMfKey,
      );
      await _supabase!.deleteModelRow(modelId);
    } else {
      final prefs = await SharedPreferences.getInstance();
      await _persistLocalEntriesOnly(prefs);
    }
    return List.unmodifiable(_entries);
  }

  Future<void> _persistLocalEntriesOnly(SharedPreferences prefs) async {
    final localOnly = _entries.where((e) => !e.isCloudStored).toList();
    await _persistCatalog(prefs, localOnly);
  }

  Future<void> _persistCatalog(
    SharedPreferences prefs,
    List<StlModelEntry> items,
  ) async {
    final encoded = jsonEncode(items.map((e) => e.toJson()).toList());
    await prefs.setString(_catalogPrefsKey, encoded);
  }
}
