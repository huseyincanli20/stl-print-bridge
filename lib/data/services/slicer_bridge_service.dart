import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
    http.Client? httpClient,
  })  : _fileBridge = fileBridge,
        _r2Storage = r2Storage,
        _threeMfPackager = threeMfPackager ?? const ThreeMfPackager(),
        _http = httpClient ?? http.Client();

  static const MethodChannel _iosBridgeChannel =
      MethodChannel('com.stlbridge.app/ios_bridge');
  static const String _pcBridgeIpPrefsKey = 'stl_bridge_pc_lan_ip_v1';

  final PlatformFileBridge _fileBridge;
  final CloudflareR2StorageService? _r2Storage;
  final ThreeMfPackager _threeMfPackager;
  final http.Client _http;

  bool get isIosNative =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  bool get isMobileNative =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  Future<String> getSavedPcLanIp() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_pcBridgeIpPrefsKey) ?? '192.168.1.52';
  }

  Future<void> savePcLanIp(String ip) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pcBridgeIpPrefsKey, ip.trim());
  }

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

  /// Sends `.3mf` or `.stl` from iPhone / Android over Wi-Fi LAN directly to the
  /// user's PC running `bin/local_slicer_bridge.dart` (opening Bambu Studio or Flash Studio on PC!).
  Future<BridgeDispatchResult> sendOverWifiToPcSlicer({
    required String pcLanIp,
    required SlicerTarget target,
    required StlModelEntry entry,
    required Uint8List rawStlBytes,
    required StlMesh mesh,
    required ExportContainerFormat format,
  }) async {
    final cleanIp = pcLanIp
        .trim()
        .replaceFirst(RegExp(r'^https?://'), '')
        .split(':')
        .first
        .trim();
    if (cleanIp.isEmpty) {
      return const BridgeDispatchResult(
        status: DispatchStatus.failed,
        message: 'Lütfen bilgisayarınızın Wi-Fi IP adresini girin (Örn: 192.168.1.52).',
      );
    }

    await savePcLanIp(cleanIp);

    final desktopTargetId = switch (target.id) {
      'bambu_handy' => 'bambu_studio',
      'flash_maker' => 'flash_studio',
      'creality_cloud' => 'creality_print',
      _ => target.id,
    };

    final payload = preparePayloadBytes(
      entry: entry,
      rawStlBytes: rawStlBytes,
      mesh: mesh,
      format: format,
    );
    final fileName = resolveExportFileName(entry, format);

    try {
      final uri = Uri.parse(
        'http://$cleanIp:17580/open-in-slicer'
        '?target=${Uri.encodeQueryComponent(desktopTargetId)}'
        '&filename=${Uri.encodeQueryComponent(fileName)}',
      );
      final resp = await _http
          .post(
            uri,
            headers: const {'Content-Type': 'application/octet-stream'},
            body: payload,
          )
          .timeout(const Duration(seconds: 5));

      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
        final exe = decoded['exe'] as String? ?? desktopTargetId;
        return BridgeDispatchResult(
          status: DispatchStatus.launchedDirectBridge,
          message:
              'Başarılı! $fileName Wi-Fi üzerinden bilgisayarınıza ($cleanIp) gönderildi ve doğrudan açıldı: $exe',
        );
      }
      return BridgeDispatchResult(
        status: DispatchStatus.failed,
        message:
            'Bilgisayar yanıt verdi ancak dilimleyici açılamadı (${resp.statusCode}): ${resp.body}',
      );
    } catch (e) {
      return BridgeDispatchResult(
        status: DispatchStatus.failed,
        message:
            'Bilgisayara ($cleanIp:17580) ulaşılamadı. Telefon ve bilgisayarın aynı Wi-Fi ağında olduğundan ve bilgisayarda local_slicer_bridge servisinin (veya Windows Güvenlik Duvarı izninin) açık olduğundan emin olun.',
      );
    }
  }

  /// Launches the mobile companion app directly on iOS/Android (`bambulab://`, `crealitycloud://`, etc.)
  /// AND saves the `.stl`/`.3mf` into iPhone `Dosyalar -> iPhone'umda -> STL Bridge` so it's ready to pick.
  Future<BridgeDispatchResult> launchCompanionMobileApp({
    required SlicerTarget target,
    required StlModelEntry entry,
    required Uint8List rawStlBytes,
    required StlMesh mesh,
    required ExportContainerFormat format,
  }) async {
    final payload = preparePayloadBytes(
      entry: entry,
      rawStlBytes: rawStlBytes,
      mesh: mesh,
      format: format,
    );
    final fileName = resolveExportFileName(entry, format);

    // Save into visible iOS Files -> "STL Bridge" directory first!
    await _fileBridge.exportOrDownloadFile(
      fileName: fileName,
      bytes: payload,
      mimeType: format.mimeType,
    );

    final schemeCandidates = switch (target.id) {
      'bambu_handy' || 'bambu_studio' => <String>[
          'bambulab://bbl/home',
          'bambulab://bbl',
          'bambulab://',
          'makerworld://',
          'bbl://',
          'bambuhandy://',
        ],
      'creality_cloud' || 'creality_print' => <String>[
          'crealitycloud://',
          'cxcloud://',
        ],
      'flash_maker' || 'flash_studio' => <String>[
          'flashmaker://',
        ],
      _ => const <String>[],
    };

    final universalLinkCandidates = switch (target.id) {
      'bambu_handy' || 'bambu_studio' => <String>[
          'https://makerworld.com/en',
        ],
      'creality_cloud' || 'creality_print' => <String>[
          'https://www.crealitycloud.com/upload-model',
        ],
      _ => const <String>[],
    };

    if (isIosNative &&
        (schemeCandidates.isNotEmpty || universalLinkCandidates.isNotEmpty)) {
      try {
        final openedUrl = await _iosBridgeChannel.invokeMethod<String>(
          'launchCandidateUrls',
          {
            'urls': schemeCandidates,
            'universalLinks': universalLinkCandidates,
          },
        );
        if (openedUrl != null) {
          return BridgeDispatchResult(
            status: DispatchStatus.launchedProtocol,
            protocolUri: openedUrl,
            message:
                '$fileName "Dosyalar → iPhone\'umda → STL Bridge" klasörüne kaydedildi ve ${target.name} doğrudan açıldı!',
          );
        }
      } catch (_) {}
    }

    for (final raw in [...schemeCandidates, ...universalLinkCandidates]) {
      final uri = Uri.parse(raw);
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          return BridgeDispatchResult(
            status: DispatchStatus.launchedProtocol,
            protocolUri: raw,
            message:
                '$fileName cihazınıza kaydedildi ve ${target.name} başlatıldı.',
          );
        }
      } catch (_) {}
    }

    return shareFileToPrinterApp(
      target: target,
      entry: entry,
      rawStlBytes: rawStlBytes,
      mesh: mesh,
      format: format,
    );
  }

  /// Smart cross-platform primary opener:
  /// - On iOS Native: uses Apple `UIDocumentInteractionController` (`presentOpenInMenu`) with exact
  ///   `.stl` (`public.standard-tesselated-geometry-format`) or `.3mf` (`org.3mf.3mf`) UTI so
  ///   installed 3D apps (like Creality Cloud) appear directly in "Open In"!
  /// - On Android Native: uses Android `ACTION_SEND` Intent.
  /// - On Desktop / Web: opens directly in Bambu Studio / Flash Studio via Local Bridge.
  Future<BridgeDispatchResult> launchDirectProtocol({
    required SlicerTarget target,
    required StlModelEntry entry,
    required ExportContainerFormat format,
    Uint8List? rawStlBytes,
    StlMesh? mesh,
  }) async {
    final fileName = resolveExportFileName(entry, format);

    if (rawStlBytes != null && mesh != null) {
      // 1. iOS & Android Native:
      if (isMobileNative) {
        // IMPORTANT: Bambu Handy on iOS/Android has NO local STL/3MF Open-In handler (only MakerWorld cloud or Bambu Studio PC can slice).
        // So when user taps the primary button on Bambu Handy:
        //  a) Try sending directly over Wi-Fi to Bambu Studio on their PC (1.8s fast check) AND launch Bambu Handy on phone!
        //  b) If PC is not reachable, save .stl/.3mf to "Dosyalar -> STL Bridge" and open MakerWorld Cloud Slicer Upload / Bambu Handy!
        if (target.id == 'bambu_handy') {
          return _handleSmartMobileBambuHandy(
            target: target,
            entry: entry,
            rawStlBytes: rawStlBytes,
            mesh: mesh,
            format: format,
          );
        }

        return shareFileToPrinterApp(
          target: target,
          entry: entry,
          rawStlBytes: rawStlBytes,
          mesh: mesh,
          format: format,
          preferDirectOpenIn: true,
        );
      }

      final payload = preparePayloadBytes(
        entry: entry,
        rawStlBytes: rawStlBytes,
        mesh: mesh,
        format: format,
      );

      // 2. Desktop/Web Creality Cloud -> download + open upload page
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
    } catch (_) {}

    return BridgeDispatchResult(
      status: DispatchStatus.failed,
      protocolUri: uriString,
      message:
          '${target.name} bu cihazda algılanamadı. ".${format.extension.toUpperCase()} Olarak İndir" butonunu kullanabilirsiniz.',
    );
  }

  Future<BridgeDispatchResult> _handleSmartMobileBambuHandy({
    required SlicerTarget target,
    required StlModelEntry entry,
    required Uint8List rawStlBytes,
    required StlMesh mesh,
    required ExportContainerFormat format,
  }) async {
    final payload = preparePayloadBytes(
      entry: entry,
      rawStlBytes: rawStlBytes,
      mesh: mesh,
      format: format,
    );
    final fileName = resolveExportFileName(entry, format);

    // Always save both .stl and selected format into iPhone Files -> STL Bridge
    await _fileBridge.exportOrDownloadFile(
      fileName: fileName,
      bytes: payload,
      mimeType: format.mimeType,
    );
    final stlFileName = resolveExportFileName(entry, ExportContainerFormat.stl);
    if (stlFileName != fileName) {
      await _fileBridge.exportOrDownloadFile(
        fileName: stlFileName,
        bytes: rawStlBytes,
        mimeType: ExportContainerFormat.stl.mimeType,
      );
    }

    // Step 1: Fast 2.2s check — if PC Bambu Studio Wi-Fi bridge is reachable, open model on PC Bambu Studio AND wake Bambu Handy on iPhone!
    final savedIp = (await getSavedPcLanIp()).trim();
    if (savedIp.isNotEmpty) {
      try {
        final uri = Uri.parse(
          'http://$savedIp:17580/open-in-slicer'
          '?target=bambu_studio'
          '&filename=${Uri.encodeQueryComponent(fileName)}',
        );
        final resp = await _http
            .post(
              uri,
              headers: const {'Content-Type': 'application/octet-stream'},
              body: payload,
            )
            .timeout(const Duration(milliseconds: 2200));

        if (resp.statusCode == 200) {
          await launchCompanionMobileApp(
            target: target,
            entry: entry,
            rawStlBytes: rawStlBytes,
            mesh: mesh,
            format: format,
          );
          return BridgeDispatchResult(
            status: DispatchStatus.launchedDirectBridge,
            message:
                '$fileName Wi-Fi ile bilgisayarınızdaki Bambu Studio\'da açıldı ve telefonunuzda Bambu Handy başlatıldı! Bilgisayarda "Print Plate" dediğiniz anda baskıyı Bambu Handy\'den takip edebilirsiniz.',
          );
        }
      } catch (_) {
        // PC not reachable right now; proceed to phone-only Bambu Handy + MakerWorld Cloud Slicer flow!
      }
    }

    // Step 2: PC is off or away — launch Bambu Handy natively (or MakerWorld Cloud Slicer if requested)
    final launchedApp = await launchCompanionMobileApp(
      target: target,
      entry: entry,
      rawStlBytes: rawStlBytes,
      mesh: mesh,
      format: format,
    );
    if (launchedApp.status == DispatchStatus.launchedProtocol) {
      return BridgeDispatchResult(
        status: DispatchStatus.launchedProtocol,
        protocolUri: launchedApp.protocolUri,
        message:
            'Bambu Handy açıldı ve "$stlFileName" dosyası iPhone "Dosyalar → STL Bridge" klasörüne kaydedildi. '
            '(Bilgisayar olmadan doğrudan telefondan dilimlemek için alttaki "MakerWorld Bulut Dilimleyiciye Yükle" butonunu kullanabilirsiniz.)',
      );
    }
    return launchedApp;
  }

  /// Opens MakerWorld mobile upload page after saving `.stl` into `Dosyalar -> STL Bridge`
  /// so Bambu's official cloud servers slice the STL for printing inside Bambu Handy without a PC!
  Future<BridgeDispatchResult> openMakerWorldCloudSlicerUpload({
    required StlModelEntry entry,
    required Uint8List rawStlBytes,
  }) async {
    final stlFileName = resolveExportFileName(entry, ExportContainerFormat.stl);
    await _fileBridge.exportOrDownloadFile(
      fileName: stlFileName,
      bytes: rawStlBytes,
      mimeType: ExportContainerFormat.stl.mimeType,
    );

    final uploadUri = Uri.parse('https://makerworld.com/en/my/models/upload');
    await launchUrl(uploadUri, mode: LaunchMode.externalApplication);

    return BridgeDispatchResult(
      status: DispatchStatus.fallbackUsed,
      message:
          '"$stlFileName" iPhone "Dosyalar → iPhone\'umda → STL Bridge" klasörüne kaydedildi ve MakerWorld Bulut Yükleme sayfası açıldı. '
          'Dosyayı "Private (Gizli)" olarak yüklediğinizde Bambu bulutu otomatik dilimler ve Bambu Handy "Modellerim" sekmesinden tek dokunuşla yazdırabilirsiniz.',
    );
  }

  /// On iOS, calls our native UIKit `UIDocumentInteractionController` (`com.stlbridge.app/ios_bridge`)
  /// so Creality Cloud & 3D apps recognize the `.stl` / `.3mf` UTI properly without `share_plus` metadata bugs!
  Future<BridgeDispatchResult> shareFileToPrinterApp({
    required SlicerTarget target,
    required StlModelEntry entry,
    required Uint8List rawStlBytes,
    required StlMesh mesh,
    required ExportContainerFormat format,
    bool preferDirectOpenIn = false,
  }) async {
    try {
      // Important iOS quirk: Creality Cloud on iOS registers `.stl` (`public.standard-tesselated-geometry-format`)
      // for "Open In", whereas it may ignore `.3mf` in Open-In!
      final effectiveFormat =
          (isIosNative && target.id == 'creality_cloud')
              ? ExportContainerFormat.stl
              : format;

      final payload = preparePayloadBytes(
        entry: entry,
        rawStlBytes: rawStlBytes,
        mesh: mesh,
        format: effectiveFormat,
      );
      final fileName = resolveExportFileName(entry, effectiveFormat);

      if (isIosNative) {
        // Also mirror into visible Files -> STL Bridge folder so user can import from inside any app too!
        await _fileBridge.exportOrDownloadFile(
          fileName: fileName,
          bytes: payload,
          mimeType: effectiveFormat.mimeType,
        );

        final tempPath = await _fileBridge.writeTempShareFile(
          fileName: fileName,
          bytes: payload,
        );
        if (tempPath != null) {
          final uti = effectiveFormat == ExportContainerFormat.stl
              ? 'public.standard-tesselated-geometry-format'
              : 'org.3mf.3mf';
          final modeUsed = await _iosBridgeChannel.invokeMethod<String>(
            'presentOpenIn',
            {
              'filePath': tempPath,
              'uti': uti,
              'fileName': fileName,
              'forceActivitySheet': !preferDirectOpenIn,
            },
          );

          final bambuIosNote = (target.id == 'bambu_handy' ||
                  target.id == 'flash_maker')
              ? ' (Not: ${target.name} iOS\'ta yerel .STL dilimlemez; dosyayı doğrudan bilgisayarınızdaki Bambu/Flash Studio\'da açmak için aşağıdaki "Wi-Fi ile PC\'de Aç" özelliğini kullanabilirsiniz.)'
              : '';

          return BridgeDispatchResult(
            status: DispatchStatus.sharedViaOsSheet,
            message: modeUsed == 'open_in_menu'
                ? '$fileName için iOS "Uygulamayla Aç" menüsü açıldı; listeden ${target.name} uygulamasını seçin.$bambuIosNote'
                : '$fileName hazırlandı (aynı zamanda iPhone "Dosyalar → STL Bridge" klasörüne kaydedildi). Paylaşım satırından uygulamayı seçebilirsiniz.$bambuIosNote',
          );
        }
      }

      XFile xFile;
      if (!kIsWeb) {
        final tempPath = await _fileBridge.writeTempShareFile(
          fileName: fileName,
          bytes: payload,
        );
        xFile = tempPath != null
            ? XFile(tempPath, name: fileName, mimeType: effectiveFormat.mimeType)
            : XFile.fromData(
                payload,
                name: fileName,
                mimeType: effectiveFormat.mimeType,
              );
      } else {
        xFile = XFile.fromData(
          payload,
          name: fileName,
          mimeType: effectiveFormat.mimeType,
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
            : '$fileName kaydedildi ("Dosyalar → iPhone\'umda → STL Bridge" klasöründen erişebilirsiniz).',
      );
    } catch (e) {
      return BridgeDispatchResult(
        status: DispatchStatus.failed,
        message: 'Dosya dışa aktarma hatası: $e',
      );
    }
  }
}
