import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'file_bridge.dart';

PlatformFileBridge createPlatformFileBridge() => _WebFileBridge();

class _WebFileBridge implements PlatformFileBridge {
  final Map<String, Uint8List> _memoryVault = {};

  @override
  Future<void> saveModelBytes(String modelId, Uint8List bytes) async {
    _memoryVault[modelId] = bytes;
  }

  @override
  Future<Uint8List?> readModelBytes(String modelId) async {
    return _memoryVault[modelId];
  }

  @override
  Future<void> deleteModelBytes(String modelId) async {
    _memoryVault.remove(modelId);
  }

  @override
  Future<String?> exportOrDownloadFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    final jsBytes = bytes.toJS;
    final blobParts = <JSAny>[jsBytes].toJS;
    final blob = web.Blob(blobParts, web.BlobPropertyBag(type: mimeType));
    final objectUrl = web.URL.createObjectURL(blob);

    final anchor = web.document.createElement('a') as web.HTMLAnchorElement;
    anchor.href = objectUrl;
    anchor.download = fileName;
    web.document.body?.append(anchor);
    anchor.click();
    anchor.remove();

    web.URL.revokeObjectURL(objectUrl);
    return fileName;
  }

  @override
  Future<String?> writeTempShareFile({
    required String fileName,
    required Uint8List bytes,
  }) async {
    return null;
  }
}
