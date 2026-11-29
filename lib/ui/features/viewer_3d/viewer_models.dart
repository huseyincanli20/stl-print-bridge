import 'dart:math' as math;
import 'package:flutter/material.dart';

enum MeshRenderMode {
  studio('Stüdyo', Icons.wb_iridescent_rounded),
  cadEdges('Kenarlı CAD', Icons.view_in_ar_rounded),
  overhang('Destek Analizi', Icons.warning_amber_rounded),
  xray('X-Ray Kesit', Icons.blur_on_rounded),
  wireframe('Tel Kafes', Icons.grid_4x4_rounded);

  const MeshRenderMode(this.label, this.icon);
  final String label;
  final IconData icon;
}

class FilamentSwatch {
  const FilamentSwatch({
    required this.id,
    required this.name,
    required this.color,
    required this.specularStrength,
    required this.shininess,
  });

  final String id;
  final String name;
  final Color color;
  final double specularStrength;
  final double shininess;

  static const List<FilamentSwatch> presets = [
    FilamentSwatch(
      id: 'bambu_green',
      name: 'Bambu Yeşili PLA',
      color: Color(0xFF10B981),
      specularStrength: 0.35,
      shininess: 22.0,
    ),
    FilamentSwatch(
      id: 'silk_gold',
      name: 'İpek Altın (Silk PLA)',
      color: Color(0xFFF59E0B),
      specularStrength: 0.72,
      shininess: 42.0,
    ),
    FilamentSwatch(
      id: 'creality_cyan',
      name: 'Creality Mavi PETG',
      color: Color(0xFF0EA5E9),
      specularStrength: 0.48,
      shininess: 30.0,
    ),
    FilamentSwatch(
      id: 'matte_slate',
      name: 'Mat Antrasit CF-PLA',
      color: Color(0xFF64748B),
      specularStrength: 0.14,
      shininess: 10.0,
    ),
    FilamentSwatch(
      id: 'prusa_orange',
      name: 'Turuncu ABS / ASA',
      color: Color(0xFFF97316),
      specularStrength: 0.32,
      shininess: 20.0,
    ),
    FilamentSwatch(
      id: 'crimson_red',
      name: 'Kızıl Kırmızı PLA+',
      color: Color(0xFFEF4444),
      specularStrength: 0.40,
      shininess: 26.0,
    ),
    FilamentSwatch(
      id: 'cad_white',
      name: 'Mühendislik Beyazı',
      color: Color(0xFFE2E8F0),
      specularStrength: 0.28,
      shininess: 18.0,
    ),
  ];
}

class PrinterBedPreset {
  const PrinterBedPreset({
    required this.id,
    required this.name,
    required this.widthMm,
    required this.depthMm,
    required this.heightMm,
  });

  final String id;
  final String name;
  final double widthMm;
  final double depthMm;
  final double heightMm;

  bool get isAuto => widthMm <= 0;

  static const List<PrinterBedPreset> presets = [
    PrinterBedPreset(
      id: 'auto',
      name: 'Otomatik Tabla',
      widthMm: 0,
      depthMm: 0,
      heightMm: 0,
    ),
    PrinterBedPreset(
      id: 'bambu_x1_p1_a1',
      name: 'Bambu X1C / P1S / A1 (256³)',
      widthMm: 256,
      depthMm: 256,
      heightMm: 256,
    ),
    PrinterBedPreset(
      id: 'bambu_a1_mini',
      name: 'Bambu A1 Mini (180³)',
      widthMm: 180,
      depthMm: 180,
      heightMm: 180,
    ),
    PrinterBedPreset(
      id: 'flashforge_5m',
      name: 'Flashforge Adv 5M (220³)',
      widthMm: 220,
      depthMm: 220,
      heightMm: 220,
    ),
    PrinterBedPreset(
      id: 'creality_k1',
      name: 'Creality K1 / Ender (220×220×250)',
      widthMm: 220,
      depthMm: 220,
      heightMm: 250,
    ),
  ];
}

enum CameraViewPreset {
  iso('İzo', -0.68, 0.50),
  front('Ön', 0.0, 0.05),
  right('Sağ', -math.pi / 2, 0.05),
  top('Üst', 0.0, 1.54),
  bottom('Alt', 0.0, -1.54);

  const CameraViewPreset(this.label, this.yaw, this.pitch);
  final String label;
  final double yaw;
  final double pitch;
}
