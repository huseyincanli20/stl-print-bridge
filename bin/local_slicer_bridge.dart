import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

/// Lightweight localhost companion bridge (127.0.0.1:17580) that allows the
/// Chrome web app to hand `.3mf` and `.stl` files directly to installed desktop
/// slicers (Bambu Studio, Flash Studio Desktop, Creality Print, OrcaSlicer, PrusaSlicer)
/// with visible foreground window activation (`SW_SHOWNORMAL`).
Future<void> main(List<String> args) async {
  const port = 17580;
  // Bind 0.0.0.0 so both local Chrome (127.0.0.1) AND iPhone/Android on same Wi-Fi LAN can send models directly to PC slicers!
  final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
  final lanIps = await _detectLanIps();
  stdout.writeln(
    'STL Print Bridge Yerel & Wi-Fi Slicer Servisi aktif: http://127.0.0.1:$port',
  );
  for (final ip in lanIps) {
    stdout.writeln('  -> Mobil Wi-Fi Köprü Adresi: http://$ip:$port');
  }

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
        final targetId = req.uri.queryParameters['target'] ?? '';
        final rawName = req.uri.queryParameters['filename'] ?? 'model.3mf';
        final safeName = rawName.replaceAll(RegExp(r'[^\w\.\-]'), '_');

        // Only desktop slicers should be launched on the desktop OS
        if (!_desktopTargetIds.contains(targetId)) {
          req.response
            ..statusCode = HttpStatus.notFound
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'ok': false,
                'error': 'Target $targetId is a mobile/cloud app, not a desktop slicer',
              }),
            );
          await req.response.close();
          continue;
        }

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
          await _launchVisibleGuiApp(exePath: exePath, filePath: savedFile.path);
          stdout.writeln('[Bridge] Launched $exePath -> ${savedFile.path}');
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
        } else {
          req.response
            ..statusCode = HttpStatus.notFound
            ..headers.contentType = ContentType.json
            ..write(
              jsonEncode({
                'ok': false,
                'error': 'Target desktop slicer ($targetId) is not installed on this PC',
              }),
            );
        }
      } catch (e) {
        stderr.writeln('[Bridge Error] $e');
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

/// IMPORTANT: Dart's `ProcessStartMode.detached` on Windows passes `SW_HIDE` in Win32
/// `STARTUPINFO`, causing wxWidgets apps (Bambu Studio, Flash Studio) to spawn invisible!
/// Using PowerShell `Start-Process -WindowStyle Normal` invokes `ShellExecuteExW` with
/// `SW_SHOWNORMAL`, opening the slicer visibly in the foreground.
Future<void> _launchVisibleGuiApp({
  required String exePath,
  required String filePath,
}) async {
  if (Platform.isWindows) {
    final psExe = exePath.replaceAll("'", "''");
    final psFile = filePath.replaceAll("'", "''");
    final script =
        "Start-Process -FilePath '$psExe' -ArgumentList '\"$psFile\"' -WindowStyle Normal";
    await Process.run(
      'powershell',
      ['-NoProfile', '-NonInteractive', '-Command', script],
    );
  } else if (Platform.isMacOS) {
    await Process.run('open', ['-a', exePath, filePath]);
  } else {
    await Process.start(exePath, [filePath]);
  }
}

void _addCorsHeaders(HttpResponse res) {
  res.headers.set('Access-Control-Allow-Origin', '*');
  res.headers.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.headers.set('Access-Control-Allow-Headers', '*');
  res.headers.set('Access-Control-Allow-Private-Network', 'true');
}

const Set<String> _desktopTargetIds = {
  'bambu_studio',
  'flash_studio',
  'creality_print',
  'orca_slicer',
  'prusa_cura',
};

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

Future<List<String>> _detectLanIps() async {
  final out = <String>[];
  try {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    for (final iface in interfaces) {
      for (final addr in iface.addresses) {
        if (!addr.address.startsWith('169.254.')) {
          out.add(addr.address);
        }
      }
    }
  } catch (_) {}
  return out;
}
