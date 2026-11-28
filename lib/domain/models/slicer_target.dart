import 'package:flutter/material.dart';

enum SlicerPlatformType {
  mobileEcosystem('Mobil Yazıcı Uygulaması'),
  desktopSlicer('Masaüstü Dilimleyici (Slicer)'),
  hybridCloud('Mobil & Web Bulut Dilimleyici');

  const SlicerPlatformType(this.label);
  final String label;
}

enum ExportContainerFormat {
  stl('.STL (Standart Mesh)', 'model/stl', 'stl'),
  threemf('.3MF (Bambu / Modern Paket)', 'model/3mf', '3mf');

  const ExportContainerFormat(this.label, this.mimeType, this.extension);
  final String label;
  final String mimeType;
  final String extension;
}

class SlicerTarget {
  const SlicerTarget({
    required this.id,
    required this.name,
    required this.vendor,
    required this.platformType,
    required this.accentColor,
    required this.icon,
    required this.prefersThreeMf,
    required this.supportsCustomScheme,
    required this.schemeTemplate,
    required this.integrationSummary,
    this.androidPackage,
    this.webUploadFallbackUrl,
  });

  final String id;
  final String name;
  final String vendor;
  final SlicerPlatformType platformType;
  final Color accentColor;
  final IconData icon;
  final bool prefersThreeMf;
  final bool supportsCustomScheme;

  /// Use `{url}` placeholder for URL-encoded HTTPS model link, or `{raw_url}` for unencoded.
  final String schemeTemplate;
  final String integrationSummary;
  final String? androidPackage;
  final String? webUploadFallbackUrl;

  String buildDeepLink(String fileHttpsUrl) {
    final encoded = Uri.encodeComponent(fileHttpsUrl);
    return schemeTemplate
        .replaceAll('{url}', encoded)
        .replaceAll('{raw_url}', fileHttpsUrl);
  }

  static const List<SlicerTarget> presets = [
    SlicerTarget(
      id: 'bambu_handy',
      name: 'Bambu Handy',
      vendor: 'Bambu Lab',
      platformType: SlicerPlatformType.mobileEcosystem,
      accentColor: Color(0xFF00AE42),
      icon: Icons.smartphone_rounded,
      prefersThreeMf: true,
      supportsCustomScheme: true,
      schemeTemplate: 'bambuhandy://open?file={url}',
      androidPackage: 'bbl.intl.bambulab.com',
      webUploadFallbackUrl: 'https://makerworld.com/en/upload',
      integrationSummary:
          'STL modelini otomatik .3MF konteynerine paketleyip Sistem Paylaşım Menüsü (iOS/Android) ve bambuhandy:// köprüsüyle aktarır.',
    ),
    SlicerTarget(
      id: 'bambu_studio',
      name: 'Bambu Studio',
      vendor: 'Bambu Lab',
      platformType: SlicerPlatformType.desktopSlicer,
      accentColor: Color(0xFF22C55E),
      icon: Icons.precision_manufacturing_rounded,
      prefersThreeMf: true,
      supportsCustomScheme: true,
      schemeTemplate: 'bambustudio://open?file={url}',
      integrationSummary:
          'Resmi bambustudio://open?file= protokolüyle modeli tek tıkla masaüstü Bambu Studio tablasına indirir.',
    ),
    SlicerTarget(
      id: 'creality_cloud',
      name: 'Creality Cloud',
      vendor: 'Creality',
      platformType: SlicerPlatformType.hybridCloud,
      accentColor: Color(0xFF0EA5E9),
      icon: Icons.cloud_upload_rounded,
      prefersThreeMf: false,
      supportsCustomScheme: true,
      schemeTemplate: 'crealitycloud://open?file={url}',
      androidPackage: 'com.cxsw.sdprinter',
      webUploadFallbackUrl: 'https://www.crealitycloud.com/upload-model',
      integrationSummary:
          'Yerleşik Cloud Slicer desteği sayesinde mobilde Sistem Paylaşımı (Share Sheet) ile ham .STL dosyasını doğrudan dilimleyiciye alır.',
    ),
    SlicerTarget(
      id: 'creality_print',
      name: 'Creality Print',
      vendor: 'Creality',
      platformType: SlicerPlatformType.desktopSlicer,
      accentColor: Color(0xFF38BDF8),
      icon: Icons.desktop_windows_rounded,
      prefersThreeMf: false,
      supportsCustomScheme: true,
      schemeTemplate: 'crealityprint://open?file={url}',
      integrationSummary:
          'crealityprint://open?file= protokolü ile modeli doğrudan Creality Print masaüstü çalışma alanına aktarır.',
    ),
    SlicerTarget(
      id: 'flash_studio',
      name: 'Flash Studio (Orca-Flashforge)',
      vendor: 'Flashforge',
      platformType: SlicerPlatformType.desktopSlicer,
      accentColor: Color(0xFFF59E0B),
      icon: Icons.bolt_rounded,
      prefersThreeMf: true,
      supportsCustomScheme: true,
      schemeTemplate: 'orcaslicer://open?file={url}',
      integrationSummary:
          'OrcaSlicer tabanlı Flashforge dilimleyicisidir. Doğrudan .3MF/.STL dosya ilişkilendirmesi (Birlikte Aç) ve Orca protokolüyle açılır.',
    ),
    SlicerTarget(
      id: 'flash_maker',
      name: 'FlashMaker',
      vendor: 'Flashforge',
      platformType: SlicerPlatformType.mobileEcosystem,
      accentColor: Color(0xFFF97316),
      icon: Icons.wifi_tethering_rounded,
      prefersThreeMf: true,
      supportsCustomScheme: false,
      schemeTemplate: 'flashmaker://open?file={url}',
      integrationSummary:
          'Flashforge mobil yönetim uygulamasıdır; .3MF/.STL dosyasını işletim sistemi paylaşım menüsü üzerinden dışa aktarır.',
    ),
    SlicerTarget(
      id: 'orca_slicer',
      name: 'OrcaSlicer',
      vendor: 'Open Source',
      platformType: SlicerPlatformType.desktopSlicer,
      accentColor: Color(0xFF14B8A6),
      icon: Icons.layers_rounded,
      prefersThreeMf: true,
      supportsCustomScheme: true,
      schemeTemplate: 'orcaslicer://open?file={url}',
      integrationSummary:
          'orcaslicer://open?file= protokolüyle tek tıkla modeli indirir ve baskı tablasına yerleştirir.',
    ),
    SlicerTarget(
      id: 'prusa_cura',
      name: 'PrusaSlicer',
      vendor: 'Prusa Research',
      platformType: SlicerPlatformType.desktopSlicer,
      accentColor: Color(0xFFEF4444),
      icon: Icons.view_in_ar_rounded,
      prefersThreeMf: false,
      supportsCustomScheme: true,
      schemeTemplate: 'prusaslicer://open?file={url}',
      integrationSummary:
          'Printables standardındaki prusaslicer://open?file= protokolüyle modeli doğrudan PrusaSlicer içinde açar.',
    ),
  ];
}
