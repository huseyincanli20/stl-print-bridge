import 'dart:typed_data';

export 'file_bridge_stub.dart'
    if (dart.library.io) 'file_bridge_native.dart'
    if (dart.library.js_interop) 'file_bridge_web.dart';

abstract class PlatformFileBridge {
  Future<void> saveModelBytes(String modelId, Uint8List bytes);
  Future<Uint8List?> readModelBytes(String modelId);
  Future<void> deleteModelBytes(String modelId);

  /// Saves or downloads file for user / OS handoff; returns saved file path on Native or null on Web.
  Future<String?> exportOrDownloadFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  });

  /// Writes a temporary file on native platforms so OS Share Sheet / Intent receives a real file path.
  Future<String?> writeTempShareFile({
    required String fileName,
    required Uint8List bytes,
  });

  /// Directly launches an installed desktop slicer (e.g. Bambu Studio, Flash Studio)
  /// with the generated `.3mf`/`.stl` file, either natively on Desktop OS or via
  /// the localhost companion bridge on Web. Returns launched app description or null.
  Future<String?> openDirectlyInDesktopSlicer({
    required String targetId,
    required String fileName,
    required Uint8List bytes,
  });
}
