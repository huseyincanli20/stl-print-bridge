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

  @override
  Future<String?> openDirectlyInDesktopSlicer({
    required String targetId,
    required String fileName,
    required Uint8List bytes,
  }) async {
    if (!Platform.isWindows && !Platform.isMacOS && !Platform.isLinux) {
      return null;
    }

    const desktopIds = {
      'bambu_studio',
      'flash_studio',
      'creality_print',
      'orca_slicer',
      'prusa_cura',
    };
    if (!desktopIds.contains(targetId)) {
      return null;
    }

    final filePath = await writeTempShareFile(
      fileName: fileName,
      bytes: bytes,
    );
    if (filePath == null) return null;

    if (Platform.isWindows) {
      final exe = _findWindowsSlicerExe(targetId);
      if (exe == null) return null;
      final psExe = exe.replaceAll("'", "''");
      final psFile = filePath.replaceAll("'", "''");
      final cmd =
          "Start-Process -FilePath '$psExe' -ArgumentList '\"$psFile\"' -WindowStyle Normal";
      await Process.run(
        'powershell',
        ['-NoProfile', '-NonInteractive', '-Command', cmd],
      );
      return exe;
    } else if (Platform.isMacOS) {
      await Process.run('open', [filePath]);
      return 'macOS Open';
    } else {
      await Process.start('xdg-open', [filePath]);
      return 'Linux xdg-open';
    }
  }

  String? _findWindowsSlicerExe(String targetId) {
    final localApp = Platform.environment['LOCALAPPDATA'] ?? '';
    final map = <String, List<String>>{
      'bambu_studio': [
        r'C:\Program Files\Bambu Studio\bambu-studio.exe',
        r'C:\Program Files (x86)\Bambu Studio\bambu-studio.exe',
        if (localApp.isNotEmpty)
          p.join(localApp, 'Programs', 'Bambu Studio', 'bambu-studio.exe'),
      ],
      'flash_studio': [
        r'C:\Program Files\Flashforge\Flash Studio Desktop\flash studio.exe',
        r'C:\Program Files\Orca-Flashforge\orca-flashforge.exe',
        r'C:\Program Files\FlashForge\FlashPrint 5\FlashPrint.exe',
      ],
      'creality_print': [
        r'C:\Program Files\Creality\Creality Print 5.1\CrealityPrint.exe',
        r'C:\Program Files\Creality\Creality Print\CrealityPrint.exe',
      ],
      'orca_slicer': [
        r'C:\Program Files\OrcaSlicer\orca-slicer.exe',
        if (localApp.isNotEmpty)
          p.join(localApp, 'Programs', 'OrcaSlicer', 'orca-slicer.exe'),
      ],
      'prusa_cura': [
        r'C:\Program Files\Prusa3D\PrusaSlicer\prusa-slicer.exe',
        r'C:\Program Files\UltiMaker Cura\UltiMaker-Cura.exe',
      ],
    };

    for (final path in map[targetId] ?? const <String>[]) {
      if (File(path).existsSync()) return path;
    }
    return null;
  }
}
