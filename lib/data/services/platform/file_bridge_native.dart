import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'file_bridge.dart';

PlatformFileBridge createPlatformFileBridge() => _NativeFileBridge();

class _NativeFileBridge implements PlatformFileBridge {
  Future<Directory> _vaultDir() async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(appDir.path, 'stl_bridge_vault'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  @override
  Future<void> saveModelBytes(String modelId, Uint8List bytes) async {
    final dir = await _vaultDir();
    final file = File(p.join(dir.path, '$modelId.stl'));
    await file.writeAsBytes(bytes, flush: true);
  }

  @override
  Future<Uint8List?> readModelBytes(String modelId) async {
    final dir = await _vaultDir();
    final file = File(p.join(dir.path, '$modelId.stl'));
    if (await file.exists()) {
      return file.readAsBytes();
    }
    return null;
  }

  @override
  Future<void> deleteModelBytes(String modelId) async {
    final dir = await _vaultDir();
    final file = File(p.join(dir.path, '$modelId.stl'));
    if (await file.exists()) {
      await file.delete();
    }
  }

  @override
  Future<String?> exportOrDownloadFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    Directory baseDir;
    if (Platform.isIOS || Platform.isAndroid) {
      baseDir = await getApplicationDocumentsDirectory();
    } else {
      try {
        baseDir = await getDownloadsDirectory() ??
            await getApplicationDocumentsDirectory();
      } catch (_) {
        baseDir = await getApplicationDocumentsDirectory();
      }
    }
    final exportDir = Directory(p.join(baseDir.path, 'STL_Print_Bridge'));
    if (!await exportDir.exists()) {
      await exportDir.create(recursive: true);
    }
    final target = File(p.join(exportDir.path, fileName));
    await target.writeAsBytes(bytes, flush: true);
    return target.path;
  }

  @override
  Future<String?> writeTempShareFile({
    required String fileName,
    required Uint8List bytes,
  }) async {
    final tempDir = await getTemporaryDirectory();
    final sanitized = fileName.replaceAll(RegExp(r'[^\w\.\-]'), '_');
    final file = File(p.join(tempDir.path, sanitized));
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }
}
