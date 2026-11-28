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
  const StlMesh({
    required this.triangles,
    required this.minBounds,
    required this.maxBounds,
    required this.volumeCm3,
  });

  final List<StlTriangle> triangles;
  final Vector3 minBounds;
  final Vector3 maxBounds;
  final double volumeCm3;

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

  /// Approximate filament mass in grams assuming PLA (1.24 g/cm^3) and ~32% effective shell+infill density.
  double get estimatedPlaGrams => math.max(0.5, volumeCm3 * 1.24 * 0.35);
}
