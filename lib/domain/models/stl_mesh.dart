import 'dart:math' as math;
import 'package:vector_math/vector_math_64.dart';

class StlTriangle {
  const StlTriangle({
    required this.normal,
    required this.v1,
    required this.v2,
    required this.v3,
  });

  final Vector3 normal;
  final Vector3 v1;
  final Vector3 v2;
  final Vector3 v3;
}

class StlMesh {
  StlMesh({
    required this.triangles,
    required this.minBounds,
    required this.maxBounds,
    required this.volumeCm3,
  });

  final List<StlTriangle> triangles;
  final Vector3 minBounds;
  final Vector3 maxBounds;
  final double volumeCm3;

  double? _cachedSurfaceAreaCm2;
  double? _cachedOverhangRatio;

  int get triangleCount => triangles.length;

  double get widthMm => math.max(0, maxBounds.x - minBounds.x);
  double get depthMm => math.max(0, maxBounds.y - minBounds.y);
  double get heightMm => math.max(0, maxBounds.z - minBounds.z);

  Vector3 get center => Vector3(
        (minBounds.x + maxBounds.x) / 2.0,
        (minBounds.y + maxBounds.y) / 2.0,
        (minBounds.z + maxBounds.z) / 2.0,
      );

  double get maxDimensionMm => math.max(widthMm, math.max(depthMm, heightMm));

  /// Surface area in cm^2 computed from triangle cross products.
  double get surfaceAreaCm2 {
    if (_cachedSurfaceAreaCm2 != null) return _cachedSurfaceAreaCm2!;
    var areaMm2 = 0.0;
    for (final t in triangles) {
      final cross = (t.v2 - t.v1).cross(t.v3 - t.v1);
      areaMm2 += 0.5 * cross.length;
    }
    _cachedSurfaceAreaCm2 = areaMm2 / 100.0;
    return _cachedSurfaceAreaCm2!;
  }

  /// Fraction (0.0 - 1.0) of surface area facing downward steeper than 45 degrees
  /// above the first build plate layer (requiring support material).
  double get overhangRatio {
    if (_cachedOverhangRatio != null) return _cachedOverhangRatio!;
    if (triangles.isEmpty) return 0.0;

    final floorThreshold = minBounds.z + 0.35;
    var totalArea = 0.0;
    var overhangArea = 0.0;

    for (final t in triangles) {
      final area = 0.5 * (t.v2 - t.v1).cross(t.v3 - t.v1).length;
      totalArea += area;
      final avgZ = (t.v1.z + t.v2.z + t.v3.z) / 3.0;
      // Normal pointing downward (z < -cos(45deg) = -0.707) and not resting on build plate
      if (avgZ > floorThreshold && t.normal.z < -0.68) {
        overhangArea += area;
      }
    }

    _cachedOverhangRatio =
        totalArea > 1e-6 ? (overhangArea / totalArea).clamp(0.0, 1.0) : 0.0;
    return _cachedOverhangRatio!;
  }

  bool get needsSupport => overhangRatio >= 0.035;

  /// Approximate layer count at standard 0.20mm layer height.
  int get estimatedLayerCount => math.max(1, (heightMm / 0.20).ceil());

  /// Approximate filament mass in grams assuming PLA (1.24 g/cm^3) and ~35% effective shell+infill density.
  double get estimatedPlaGrams => math.max(0.5, volumeCm3 * 1.24 * 0.35);

  /// Approximate print duration in minutes on a high-speed CoreXY printer (~14 mm^3/s effective volumetric flow).
  int get estimatedHighSpeedMinutes {
    final effectiveVolumeMm3 = (volumeCm3 * 1000.0 * 0.38) + (surfaceAreaCm2 * 100.0 * 0.6);
    final travelAndLayerOverheadMin = estimatedLayerCount * 0.035;
    return math.max(3, ((effectiveVolumeMm3 / (14.0 * 60.0)) + travelAndLayerOverheadMin).round());
  }

  String get formattedPrintTime {
    final mins = estimatedHighSpeedMinutes;
    if (mins < 60) return '~$mins dk';
    final h = mins ~/ 60;
    final m = mins % 60;
    return m == 0 ? '~$h sa' : '~$h sa $m dk';
  }
}
