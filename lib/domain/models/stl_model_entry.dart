enum ModelCategory {
  all('Tümü'),
  calibration('Kalibrasyon'),
  accessories('Aksesuar & Stand'),
  mechanical('Mekanik & Aparat'),
  organizer('Düzenleyici'),
  art('Dekor & Sanat');

  const ModelCategory(this.label);
  final String label;
}

class StlModelEntry {
  const StlModelEntry({
    required this.id,
    required this.title,
    required this.description,
    required this.author,
    required this.category,
    required this.recommendedMaterial,
    required this.isPublic,
    required this.isOwnedByUser,
    required this.isSavedToLibrary,
    required this.likesCount,
    required this.downloadsCount,
    required this.triangleCount,
    required this.widthMm,
    required this.depthMm,
    required this.heightMm,
    required this.volumeCm3,
    required this.estimatedGrams,
    required this.fileSizeBytes,
    required this.fileName,
    required this.hostedFileUrl,
    required this.createdAt,
    this.proceduralPresetKey,
    this.r2StlKey,
    this.r2ThreeMfKey,
  });

  final String id;
  final String title;
  final String description;
  final String author;
  final ModelCategory category;
  final String recommendedMaterial;
  final bool isPublic;
  final bool isOwnedByUser;
  final bool isSavedToLibrary;
  final int likesCount;
  final int downloadsCount;
  final int triangleCount;
  final double widthMm;
  final double depthMm;
  final double heightMm;
  final double volumeCm3;
  final double estimatedGrams;
  final int fileSizeBytes;
  final String fileName;
  final String hostedFileUrl;
  final DateTime createdAt;
  final String? proceduralPresetKey;
  final String? r2StlKey;
  final String? r2ThreeMfKey;

  bool get isCloudStored => r2StlKey != null && r2StlKey!.isNotEmpty;

  String get dimensionsText =>
      '${widthMm.toStringAsFixed(1)} × ${depthMm.toStringAsFixed(1)} × ${heightMm.toStringAsFixed(1)} mm';

  String get fileSizeText {
    if (fileSizeBytes >= 1024 * 1024) {
      return '${(fileSizeBytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(fileSizeBytes / 1024).toStringAsFixed(1)} KB';
  }

  StlModelEntry copyWith({
    String? title,
    String? description,
    ModelCategory? category,
    String? recommendedMaterial,
    bool? isPublic,
    bool? isSavedToLibrary,
    int? likesCount,
    int? downloadsCount,
    String? hostedFileUrl,
    String? r2StlKey,
    String? r2ThreeMfKey,
  }) {
    return StlModelEntry(
      id: id,
      title: title ?? this.title,
      description: description ?? this.description,
      author: author,
      category: category ?? this.category,
      recommendedMaterial: recommendedMaterial ?? this.recommendedMaterial,
      isPublic: isPublic ?? this.isPublic,
      isOwnedByUser: isOwnedByUser,
      isSavedToLibrary: isSavedToLibrary ?? this.isSavedToLibrary,
      likesCount: likesCount ?? this.likesCount,
      downloadsCount: downloadsCount ?? this.downloadsCount,
      triangleCount: triangleCount,
      widthMm: widthMm,
      depthMm: depthMm,
      heightMm: heightMm,
      volumeCm3: volumeCm3,
      estimatedGrams: estimatedGrams,
      fileSizeBytes: fileSizeBytes,
      fileName: fileName,
      hostedFileUrl: hostedFileUrl ?? this.hostedFileUrl,
      createdAt: createdAt,
      proceduralPresetKey: proceduralPresetKey,
      r2StlKey: r2StlKey ?? this.r2StlKey,
      r2ThreeMfKey: r2ThreeMfKey ?? this.r2ThreeMfKey,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'description': description,
      'author': author,
      'category': category.name,
      'recommendedMaterial': recommendedMaterial,
      'isPublic': isPublic,
      'isOwnedByUser': isOwnedByUser,
      'isSavedToLibrary': isSavedToLibrary,
      'likesCount': likesCount,
      'downloadsCount': downloadsCount,
      'triangleCount': triangleCount,
      'widthMm': widthMm,
      'depthMm': depthMm,
      'heightMm': heightMm,
      'volumeCm3': volumeCm3,
      'estimatedGrams': estimatedGrams,
      'fileSizeBytes': fileSizeBytes,
      'fileName': fileName,
      'hostedFileUrl': hostedFileUrl,
      'createdAt': createdAt.toIso8601String(),
      'proceduralPresetKey': proceduralPresetKey,
      'r2StlKey': r2StlKey,
      'r2ThreeMfKey': r2ThreeMfKey,
    };
  }

  factory StlModelEntry.fromJson(Map<String, dynamic> json) {
    final categoryName = json['category'] as String? ?? 'accessories';
    final matchedCategory = ModelCategory.values.firstWhere(
      (c) => c.name == categoryName,
      orElse: () => ModelCategory.accessories,
    );

    return StlModelEntry(
      id: json['id'] as String,
      title: json['title'] as String,
      description: json['description'] as String? ?? '',
      author: json['author'] as String? ?? 'Maker',
      category: matchedCategory,
      recommendedMaterial: json['recommendedMaterial'] as String? ?? 'PLA',
      isPublic: json['isPublic'] as bool? ?? false,
      isOwnedByUser: json['isOwnedByUser'] as bool? ?? false,
      isSavedToLibrary: json['isSavedToLibrary'] as bool? ?? false,
      likesCount: (json['likesCount'] as num?)?.toInt() ?? 0,
      downloadsCount: (json['downloadsCount'] as num?)?.toInt() ?? 0,
      triangleCount: (json['triangleCount'] as num?)?.toInt() ?? 0,
      widthMm: (json['widthMm'] as num?)?.toDouble() ?? 0,
      depthMm: (json['depthMm'] as num?)?.toDouble() ?? 0,
      heightMm: (json['heightMm'] as num?)?.toDouble() ?? 0,
      volumeCm3: (json['volumeCm3'] as num?)?.toDouble() ?? 0,
      estimatedGrams: (json['estimatedGrams'] as num?)?.toDouble() ?? 0,
      fileSizeBytes: (json['fileSizeBytes'] as num?)?.toInt() ?? 0,
      fileName: json['fileName'] as String? ?? 'model.stl',
      hostedFileUrl: json['hostedFileUrl'] as String? ?? '',
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      proceduralPresetKey: json['proceduralPresetKey'] as String?,
      r2StlKey: json['r2StlKey'] as String?,
      r2ThreeMfKey: json['r2ThreeMfKey'] as String?,
    );
  }
}
