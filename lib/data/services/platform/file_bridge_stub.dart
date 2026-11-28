import 'dart:typed_data';
import 'file_bridge.dart';

PlatformFileBridge createPlatformFileBridge() => _StubFileBridge();

class _StubFileBridge implements PlatformFileBridge {
  final Map<String, Uint8List> _memory = {};

  @override
  Future<void> saveModelBytes(String modelId, Uint8List bytes) async {
    _memory[modelId] = bytes;
  }

  @override
  Future<Uint8List?> readModelBytes(String modelId) async => _memory[modelId];

  @override
  Future<void> deleteModelBytes(String modelId) async {
    _memory.remove(modelId);
  }

  @override
  Future<String?> exportOrDownloadFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  }) async =>
      null;

  @override
  Future<String?> writeTempShareFile({
    required String fileName,
    required Uint8List bytes,
  }) async =>
      null;

  @override
  Future<String?> openDirectlyInDesktopSlicer({
    required String targetId,
    required String fileName,
    required Uint8List bytes,
  }) async =>
      null;
}
