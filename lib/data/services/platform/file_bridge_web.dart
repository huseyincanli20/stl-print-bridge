import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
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

  @override
  Future<String?> openDirectlyInDesktopSlicer({
    required String targetId,
    required String fileName,
    required Uint8List bytes,
  }) async {
    try {
      final uri = Uri.parse(
        'http://127.0.0.1:17580/open-in-slicer'
        '?target=${Uri.encodeQueryComponent(targetId)}'
        '&filename=${Uri.encodeQueryComponent(fileName)}',
      );
      final response = await http
          .post(
            uri,
            headers: const {'Content-Type': 'application/octet-stream'},
            body: bytes,
          )
          .timeout(const Duration(milliseconds: 2200));

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        if (decoded['ok'] == true) {
          return decoded['exe'] as String? ?? 'Yerel Slicer Köprüsü';
        }
      }
    } catch (_) {
      // Local bridge helper is not running on this machine; caller will fall back gracefully.
    }
    return null;
  }
}
