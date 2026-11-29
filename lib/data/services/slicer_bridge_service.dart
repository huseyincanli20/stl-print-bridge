import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../domain/models/slicer_target.dart';
import '../../domain/models/stl_mesh.dart';
import '../../domain/models/stl_model_entry.dart';
import '../../domain/services/threemf_packager.dart';
import 'cloudflare_r2_service.dart';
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
    CloudflareR2StorageService? r2Storage,
    ThreeMfPackager? threeMfPackager,
  })  : _fileBridge = fileBridge,
        _r2Storage = r2Storage,
        _threeMfPackager = threeMfPackager ?? const ThreeMfPackager();

  final PlatformFileBridge _fileBridge;
  final CloudflareR2StorageService? _r2Storage;
  final ThreeMfPackager _threeMfPackager;

  String buildTargetProtocolUri({
    required SlicerTarget target,
    required StlModelEntry entry,
    required ExportContainerFormat format,
  }) {
    var remoteUrl = entry.hostedFileUrl;
    if (format == ExportContainerFormat.threemf) {
      remoteUrl = remoteUrl.replaceFirst(
        RegExp(r'\.stl(?=\?|$)', caseSensitive: false),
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
  ///    visibly (`SW_SHOWNORMAL`) inside `bambu-studio.exe` / `flash studio.exe`.
  /// 2. iOS / Android Native: opens pure single-file OS Share Sheet (`NSURL`) so Creality Cloud,
  ///    Bambu Handy, Files, and other 3D apps appear in the native "Open In" row.
  /// 3. Desktop/Web selecting a mobile-only target (e.g. Bambu Handy on PC): offers automatic
  ///    desktop companion fallback (Bambu Studio / Flash Studio) or cloud upload page + file download.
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

      // 1. On iOS / Android native app, hand pure single file to OS Document/Share Sheet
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

      // 2. Desktop / Web: If user selected a mobile app on PC (e.g. Bambu Handy or FlashMaker),
      // check if its desktop counterpart (Bambu Studio / Flash Studio) can open it, or open Creality Cloud Web!
      if (target.id == 'creality_cloud') {
        await _fileBridge.exportOrDownloadFile(
          fileName: fileName,
          bytes: payload,
          mimeType: format.mimeType,
        );
        if (target.webUploadFallbackUrl != null) {
          await launchUrl(
            Uri.parse(target.webUploadFallbackUrl!),
            mode: LaunchMode.externalApplication,
          );
        }
        return BridgeDispatchResult(
          status: DispatchStatus.fallbackUsed,
          message:
              '$fileName indirildi ve Creality Cloud model yükleme sayfası açıldı; indirilen dosyayı doğrudan yükleyip dilimleyebilirsiniz.',
        );
      }

      final effectiveDesktopTargetId = switch (target.id) {
        'bambu_handy' => 'bambu_studio',
        'flash_maker' => 'flash_studio',
        _ => target.id,
      };

      final launchedExe = await _fileBridge.openDirectlyInDesktopSlicer(
        targetId: effectiveDesktopTargetId,
        fileName: fileName,
        bytes: payload,
      );
      if (launchedExe != null) {
        final viaCompanionNote = effectiveDesktopTargetId != target.id
            ? ' (${target.name} mobil uygulama olduğu için masaüstü dilimleyicisinde açıldı)'
            : '';
        return BridgeDispatchResult(
          status: DispatchStatus.launchedDirectBridge,
          message:
              '$fileName doğrudan dilimleyici penceresinde açıldı$viaCompanionNote: $launchedExe',
        );
      }

      // 3. Remote Web without Local Bridge or uninstalled slicer:
      // Avoid broken third-party URL errors by downloading the ready .3mf/.stl file cleanly
      final blocksThirdPartyUrl = target.id == 'bambu_studio' ||
          target.id == 'bambu_handy' ||
          target.id == 'flash_studio' ||
          target.id == 'flash_maker' ||
          (entry.hostedFileUrl.isEmpty && !entry.isCloudStored);

      if (kIsWeb && blocksThirdPartyUrl) {
        await _fileBridge.exportOrDownloadFile(
          fileName: fileName,
          bytes: payload,
          mimeType: format.mimeType,
        );
        return BridgeDispatchResult(
          status: DispatchStatus.exportedFile,
          message:
              '${target.name} bu cihazda doğrudan bulunamadığı için $fileName indirildi. İndirilen dosyaya çift tıklayarak dilimleyicinizde açabilirsiniz.',
        );
      }
    }

    var uriString = buildTargetProtocolUri(
      target: target,
      entry: entry,
      format: format,
    );
    if (entry.isCloudStored && _r2Storage != null) {
      final targetKey = format == ExportContainerFormat.threemf
          ? (entry.r2ThreeMfKey ?? entry.r2StlKey)
          : entry.r2StlKey;
      final resolvedR2Url = await _r2Storage.resolveSlicerDownloadUrl(
        fallbackUrl: entry.hostedFileUrl,
        r2Key: targetKey,
      );
      uriString = target.buildDeepLink(resolvedR2Url);
    }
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
      // Fall through
    }

    return BridgeDispatchResult(
      status: DispatchStatus.failed,
      protocolUri: uriString,
      message:
          '${target.name} bu cihazda algılanamadı. ".${format.extension.toUpperCase()} Olarak İndir" butonunu kullanabilirsiniz.',
    );
  }

  /// Uses native Android Intent (`ACTION_SEND`) / iOS Share Sheet (`UIActivityViewController`)
  /// with a PURE single-file `XFile` (no `text` or `subject` string attached!) so iOS/Android
  /// recognizes the `.stl`/`.3mf` document UTI and displays Creality Cloud, Bambu, and Files.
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
          sharePositionOrigin: const Rect.fromLTWH(16, 16, 120, 48),
          downloadFallbackEnabled: true,
        ),
      );

      return BridgeDispatchResult(
        status: DispatchStatus.sharedViaOsSheet,
        message:
            '$fileName hazırlandı. Açılan menüden ${target.name} veya "Dosyalar\'a Kaydet" seçeneğine dokunarak modeli aktarabilirsiniz.',
      );
    } catch (e) {
      return BridgeDispatchResult(
        status: DispatchStatus.failed,
        message: 'Paylaşım menüsü başlatılamadı: $e',
      );
    }
  }

  /// Downloads or exports `.stl` or `.3mf` locally for OS file association.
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
            ? '$fileName tarayıcı üzerinden indirildi. İndirilen dosyaya çift tıklayarak dilimleyicinizde açabilirsiniz.'
            : '$fileName kaydedildi (iPhone Dosyalar -> STL Bridge klasöründen de erişebilirsiniz): ${savedLocation ?? fileName}',
      );
    } catch (e) {
      return BridgeDispatchResult(
        status: DispatchStatus.failed,
        message: 'Dosya dışa aktarma hatası: $e',
      );
    }
  }
}
