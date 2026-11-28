import 'package:flutter/foundation.dart';

import 'package:stl_print_bridge/data/repositories/stl_catalog_repository.dart';
import 'package:stl_print_bridge/data/services/slicer_bridge_service.dart';
import 'package:stl_print_bridge/domain/models/stl_mesh.dart';
import 'package:stl_print_bridge/domain/models/stl_model_entry.dart';

class CatalogViewModel extends ChangeNotifier {
  CatalogViewModel({
    required StlCatalogRepository repository,
    required SlicerBridgeService bridgeService,
  })  : _repository = repository,
        _bridgeService = bridgeService;

  final StlCatalogRepository _repository;
  final SlicerBridgeService _bridgeService;

  List<StlModelEntry> _allEntries = const [];
  ModelCategory _selectedCategory = ModelCategory.all;
  String _searchQuery = '';
  bool _isLoading = true;
  String? _errorMessage;

  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  ModelCategory get selectedCategory => _selectedCategory;
  String get searchQuery => _searchQuery;
  SlicerBridgeService get bridgeService => _bridgeService;

  List<StlModelEntry> get communityEntries {
    return _filterList(_allEntries.where((e) => e.isPublic));
  }

  List<StlModelEntry> get personalLibraryEntries {
    return _filterList(
      _allEntries.where((e) => e.isOwnedByUser || e.isSavedToLibrary),
    );
  }

  List<StlModelEntry> _filterList(Iterable<StlModelEntry> source) {
    final q = _searchQuery.trim().toLowerCase();
    return source.where((entry) {
      if (_selectedCategory != ModelCategory.all &&
          entry.category != _selectedCategory) {
        return false;
      }
      if (q.isEmpty) return true;
      return entry.title.toLowerCase().contains(q) ||
          entry.description.toLowerCase().contains(q) ||
          entry.author.toLowerCase().contains(q) ||
          entry.recommendedMaterial.toLowerCase().contains(q);
    }).toList();
  }

  Future<void> initialize() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _allEntries = await _repository.loadCatalog();
    } catch (e) {
      _errorMessage = 'Katalog yüklenirken hata oluştu: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void setCategory(ModelCategory category) {
    if (_selectedCategory == category) return;
    _selectedCategory = category;
    notifyListeners();
  }

  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    notifyListeners();
  }

  StlModelEntry? findById(String id) {
    for (final entry in _allEntries) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  Future<StlMesh> loadMesh(StlModelEntry entry) {
    return _repository.getModelMesh(entry);
  }

  Future<Uint8List> loadStlBytes(StlModelEntry entry) {
    return _repository.getModelStlBytes(entry);
  }

  StlMesh parsePreview(Uint8List bytes) {
    return _repository.parsePreviewBytes(bytes);
  }

  Future<StlModelEntry> uploadNewStl({
    required String title,
    required String description,
    required String author,
    required ModelCategory category,
    required String recommendedMaterial,
    required bool isPublic,
    required String fileName,
    required Uint8List bytes,
  }) async {
    final created = await _repository.addUploadedModel(
      title: title,
      description: description,
      author: author,
      category: category,
      recommendedMaterial: recommendedMaterial,
      isPublic: isPublic,
      originalFileName: fileName,
      stlBytes: bytes,
    );
    _allEntries = await _repository.loadCatalog();
    notifyListeners();
    return created;
  }

  Future<void> toggleSaveToLibrary(String modelId) async {
    _allEntries = await _repository.toggleLibrarySave(modelId);
    notifyListeners();
  }

  Future<void> togglePublicShare(String modelId) async {
    _allEntries = await _repository.togglePublicVisibility(modelId);
    notifyListeners();
  }

  Future<void> likeModel(String modelId) async {
    _allEntries = await _repository.incrementLike(modelId);
    notifyListeners();
  }

  Future<void> recordDispatch(String modelId) async {
    _allEntries = await _repository.incrementDispatchCount(modelId);
    notifyListeners();
  }

  Future<void> deleteModel(String modelId) async {
    _allEntries = await _repository.deleteUserModel(modelId);
    notifyListeners();
  }
}
