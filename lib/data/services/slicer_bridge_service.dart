import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../domain/models/slicer_target.dart';
import '../../domain/models/stl_mesh.dart';
import '../../domain/models/stl_model_entry.dart';
import '../../domain/services/threemf_packager.dart';
import 'platform/file_bridge.dart';

enum DispatchStatus {
  launchedDirectBridge,
  launchedProtocol,
  sharedViaOsSheet,
  exportedFile,
  fallbackUsed,
  failed,
}

class BridgeDispatchResult {
  const BridgeDispatchResult({
    required this.status,
    required this.message,
    this.protocolUri,
    this.savedPath,
  });

  final DispatchStatus status;
  final String message;
  final String? protocolUri;
  final String? savedPath;

  bool get isSuccess => status != DispatchStatus.failed;
}

class SlicerBridgeService {
  SlicerBridgeService({
    required PlatformFileBridge fileBridge,
    ThreeMfPackager? threeMfPackager,
  })  : _fileBridge = fileBridge,
        _threeMfPackager = threeMfPackager ?? const ThreeMfPackager();

  final PlatformFileBridge _fileBridge;
  final ThreeMfPackager _threeMfPackager;

  String buildTargetProtocolUri({
    required SlicerTarget target,
    required StlModelEntry entry,
    required ExportContainerFormat format,
  }) {
    var remoteUrl = entry.hostedFileUrl;
    if (format == ExportContainerFormat.threemf &&
        remoteUrl.toLowerCase().contains('.stl')) {
      remoteUrl = remoteUrl.replaceFirst(
        RegExp(r'\.stl', caseSensitive: false),
        '.3mf',
      );
    }
    return target.buildDeepLink(remoteUrl);
  }

  Uint8List preparePayloadBytes({
    required StlModelEntry entry,
    required Uint8List rawStlBytes,
    required StlMesh mesh,
    required ExportContainerFormat format,
  }) {
    if (format == ExportContainerFormat.stl) {
      return rawStlBytes;
    }
    return _threeMfPackager.packMeshTo3mf(
      mesh: mesh,
      title: entry.title,
      author: entry.author,
    );
  }

  String resolveExportFileName(
    StlModelEntry entry,
    ExportContainerFormat format,
  ) {
    final baseName = entry.fileName.replaceAll(
      RegExp(r'\.(stl|3mf)$', caseSensitive: false),
      '',
    );
    return '$baseName.${format.extension}';
  }

  /// Smart cross-platform opener:
  /// 1. Desktop Native or Web + Local Slicer Bridge (127.0.0.1:17580): opens `.3mf`/`.stl`
  ///    directly inside `bambu-studio.exe` / `flash studio.exe` with zero domain restrictions.
  /// 2. iOS / Android Native: opens OS Share Sheet with the real `.3mf`/`.stl` file for Bambu Handy / Creality Cloud.
  /// 3. Remote Web without Local Bridge: avoids Bambu Studio's MakerWorld-locked URL error by
  ///    downloading the ready `.3mf` file directly (or launching open URI schemes for Orca/Creality/Prusa).
  Future<BridgeDispatchResult> launchDirectProtocol({
    required SlicerTarget target,
    required StlModelEntry entry,
    required ExportContainerFormat format,
    Uint8List? rawStlBytes,
    StlMesh? mesh,
  }) async {
    final fileName = resolveExportFileName(entry, format);

    if (rawStlBytes != null && mesh != null) {
      final payload = preparePayloadBytes(
        entry: entry,
        rawStlBytes: rawStlBytes,
        mesh: mesh,
        format: format,
      );

      // 1. Try direct desktop slicer execution (Native Desktop OR Web Local Bridge)
      final launchedExe = await _fileBridge.openDirectlyInDesktopSlicer(
        targetId: target.id,
        fileName: fileName,
        bytes: payload,
      );
      if (launchedExe != null) {
        return BridgeDispatchResult(
          status: DispatchStatus.launchedDirectBridge,
          message:
              '$fileName doğrudan ${target.name} uygulamasına aktarıldı ve tablaya yüklendi ($launchedExe).',
        );
      }

      // 2. On iOS / Android native app, hand real file directly to Bambu Handy / Creality Cloud via Share Sheet
      if (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.android)) {
        return shareFileToPrinterApp(
          target: target,
          entry: entry,
          rawStlBytes: rawStlBytes,
          mesh: mesh,
          format: format,
        );
      }

      // 3. Bambu Studio & Flash Studio block non-MakerWorld remote URLs on bambustudio:// ("unknown file format").
      // If local bridge isn't running on a remote browser, download the .3mf/.stl cleanly instead of triggering error!
      final blocksThirdPartyUrl = target.id == 'bambu_studio' ||
          target.id == 'flash_studio' ||
          entry.hostedFileUrl.isEmpty ||
          entry.isOwnedByUser;

      if (kIsWeb && blocksThirdPartyUrl) {
        await _fileBridge.exportOrDownloadFile(
          fileName: fileName,
          bytes: payload,
          mimeType: format.mimeType,
        );
        return BridgeDispatchResult(
          status: DispatchStatus.exportedFile,
          message:
              '${target.name} dış sitelerden URL indirmesini güvenlik nedeniyle kısıtladığı için $fileName otomatik indirildi. '
              '(Chrome İndirilenler menüsünde dosyaya sağ tıklayıp "Bu tür dosyaları her zaman aç" derseniz doğrudan ${target.name} içinde açılır.)',
        );
      }
    }

    final uriString = buildTargetProtocolUri(
      target: target,
      entry: entry,
      format: format,
    );
    final uri = Uri.parse(uriString);

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (launched) {
        return BridgeDispatchResult(
          status: DispatchStatus.launchedProtocol,
          protocolUri: uriString,
          message:
              '${target.name} protokolü tetiklendi ($uriString). Uygulama kuruluysa model otomatik yüklenecektir.',
        );
      }
    } catch (_) {
      // Fall through to fallback
    }

    if (target.webUploadFallbackUrl != null) {
      final fallbackUri = Uri.parse(target.webUploadFallbackUrl!);
      final openedWeb = await launchUrl(
        fallbackUri,
        mode: LaunchMode.externalApplication,
      );
      if (openedWeb) {
        return BridgeDispatchResult(
          status: DispatchStatus.fallbackUsed,
          protocolUri: uriString,
          message:
              '${target.name} özel protokol işleyicisi cihazda bulunamadı; bulut yükleme sayfası açıldı.',
        );
      }
    }

    return BridgeDispatchResult(
      status: DispatchStatus.failed,
      protocolUri: uriString,
      message:
          '${target.name} uygulaması algılanamadı. "Dosyayı İndir" veya "Sistem Paylaşımı ile Gönder" seçeneğini kullanabilirsiniz.',
    );
  }

  /// Uses native Android Intent (`ACTION_SEND`) / iOS Share Sheet (`UIActivityViewController`)
  /// to hand the `.stl` or `.3mf` file directly to Creality Cloud, Bambu Handy, or FlashMaker.
  Future<BridgeDispatchResult> shareFileToPrinterApp({
    required SlicerTarget target,
    required StlModelEntry entry,
    required Uint8List rawStlBytes,
    required StlMesh mesh,
    required ExportContainerFormat format,
  }) async {
    try {
      final payload = preparePayloadBytes(
        entry: entry,
        rawStlBytes: rawStlBytes,
        mesh: mesh,
        format: format,
      );
      final fileName = resolveExportFileName(entry, format);

      XFile xFile;
      if (!kIsWeb) {
        final tempPath = await _fileBridge.writeTempShareFile(
          fileName: fileName,
          bytes: payload,
        );
        if (tempPath != null) {
          xFile = XFile(
            tempPath,
            name: fileName,
            mimeType: format.mimeType,
          );
        } else {
          xFile = XFile.fromData(
            payload,
            name: fileName,
            mimeType: format.mimeType,
          );
        }
      } else {
        xFile = XFile.fromData(
          payload,
          name: fileName,
          mimeType: format.mimeType,
        );
      }

      await SharePlus.instance.share(
        ShareParams(
          files: [xFile],
          subject: '${entry.title} ($fileName)',
          text:
              '${entry.title} — ${target.name} ile dilimlemek/yazdırmak için gönderildi.',
          sharePositionOrigin: const Rect.fromLTWH(16, 16, 120, 48),
          downloadFallbackEnabled: true,
        ),
      );

      return BridgeDispatchResult(
        status: DispatchStatus.sharedViaOsSheet,
        message:
            '$fileName (${format.label}) hazırlandı ve işletim sistemi paylaşım menüsüne aktarıldı. Listeden ${target.name} uygulamasını seçebilirsiniz.',
      );
    } catch (e) {
      return BridgeDispatchResult(
        status: DispatchStatus.failed,
        message: 'Paylaşım menüsü başlatılamadı: $e',
      );
    }
  }

  /// Downloads or exports `.stl` or `.3mf` locally for OS file association ("Open With Flash Studio / Bambu Studio").
  Future<BridgeDispatchResult> exportModelFile({
    required StlModelEntry entry,
    required Uint8List rawStlBytes,
    required StlMesh mesh,
    required ExportContainerFormat format,
  }) async {
    try {
      final payload = preparePayloadBytes(
        entry: entry,
        rawStlBytes: rawStlBytes,
        mesh: mesh,
        format: format,
      );
      final fileName = resolveExportFileName(entry, format);
      final savedLocation = await _fileBridge.exportOrDownloadFile(
        fileName: fileName,
        bytes: payload,
        mimeType: format.mimeType,
      );

      return BridgeDispatchResult(
        status: DispatchStatus.exportedFile,
        savedPath: savedLocation,
        message: kIsWeb
            ? '$fileName tarayıcı üzerinden indirildi. İndirilen dosyaya çift tıklayarak ${entry.title} modelini Slicer içinde açabilirsiniz.'
            : '$fileName dışa aktarıldı: ${savedLocation ?? fileName}',
      );
    } catch (e) {
      return BridgeDispatchResult(
        status: DispatchStatus.failed,
        message: 'Dosya dışa aktarma hatası: $e',
      );
    }
  }
}
