import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

/// Lightweight localhost companion bridge (127.0.0.1:17580) that allows the
/// Chrome web app to hand `.3mf` and `.stl` files directly to installed desktop
/// slicers (Bambu Studio, Flash Studio Desktop, Creality Print, OrcaSlicer, PrusaSlicer)
/// bypassing Bambu Studio's MakerWorld-only URL domain restriction.
Future<void> main(List<String> args) async {
  const port = 17580;
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  stdout.writeln(
    'STL Print Bridge Yerel Slicer Servisi aktif: http://127.0.0.1:$port',
  );

  await for (final HttpRequest req in server) {
    _addCorsHeaders(req.response);

    if (req.method == 'OPTIONS') {
      req.response.statusCode = HttpStatus.noContent;
      await req.response.close();
      continue;
    }

    if (req.method == 'GET' && req.uri.path == '/health') {
      final detected = <String, String>{};
      for (final targetId in _candidatePaths.keys) {
        final exe = _findExecutable(targetId);
        if (exe != null) {
          detected[targetId] = exe;
        }
      }
      req.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'ok': true, 'detectedSlicers': detected}));
      await req.response.close();
      continue;
    }

    if (req.method == 'POST' && req.uri.path == '/open-in-slicer') {
      try {
        final targetId = req.uri.queryParameters['target'] ?? 'bambu_studio';
        final rawName = req.uri.queryParameters['filename'] ?? 'model.3mf';
        final safeName = rawName.replaceAll(RegExp(r'[^\w\.\-]'), '_');

        final builder = BytesBuilder(copy: false);
        await for (final chunk in req) {
          builder.add(chunk);
        }
        final bytes = builder.takeBytes();
        if (bytes.isEmpty) {
          req.response
            ..statusCode = HttpStatus.badRequest
            ..write(jsonEncode({'ok': false, 'error': 'Empty file payload'}));
          await req.response.close();
          continue;
        }

        final outDir = Directory(
          p.join(Directory.systemTemp.path, 'STL_Print_Bridge_Import'),
        );
        if (!await outDir.exists()) {
          await outDir.create(recursive: true);
        }
        final savedFile = File(p.join(outDir.path, safeName));
        await savedFile.writeAsBytes(bytes, flush: true);

        final exePath = _findExecutable(targetId);
        if (exePath != null) {
          await Process.start(
            exePath,
            [savedFile.path],
            mode: ProcessStartMode.detached,
          );
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'ok': true,
                'exe': exePath,
                'file': savedFile.path,
              }),
            );
        } else if (Platform.isWindows) {
          // Fallback to OS default file association for .3mf / .stl
          await Process.start(
            'cmd',
            ['/c', 'start', '', savedFile.path],
            mode: ProcessStartMode.detached,
          );
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'ok': true,
                'exe': 'Windows Varsayılan Slicer',
                'file': savedFile.path,
              }),
            );
        } else {
          req.response
            ..statusCode = HttpStatus.notFound
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({'ok': false, 'error': 'Slicer executable not found'}),
            );
        }
      } catch (e) {
        req.response
          ..statusCode = HttpStatus.internalServerError
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'ok': false, 'error': e.toString()}));
      }
      await req.response.close();
      continue;
    }

    req.response.statusCode = HttpStatus.notFound;
    await req.response.close();
  }
}

void _addCorsHeaders(HttpResponse res) {
  res.headers.set('Access-Control-Allow-Origin', '*');
  res.headers.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.headers.set('Access-Control-Allow-Headers', '*');
  res.headers.set('Access-Control-Allow-Private-Network', 'true');
}

Map<String, List<String>> get _candidatePaths {
  final localApp = Platform.environment['LOCALAPPDATA'] ?? '';
  return {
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
      if (localApp.isNotEmpty)
        p.join(localApp, 'Programs', 'Orca-Flashforge', 'orca-flashforge.exe'),
    ],
    'creality_print': [
      r'C:\Program Files\Creality\Creality Print 5.1\CrealityPrint.exe',
      r'C:\Program Files\Creality\Creality Print\CrealityPrint.exe',
      r'C:\Program Files (x86)\Creality\Creality Print\CrealityPrint.exe',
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
}

String? _findExecutable(String targetId) {
  final candidates = _candidatePaths[targetId] ?? const [];
  for (final candidate in candidates) {
    if (File(candidate).existsSync()) {
      return candidate;
    }
  }
  return null;
}
