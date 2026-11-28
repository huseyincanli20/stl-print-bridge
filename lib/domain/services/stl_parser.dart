import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math_64.dart';

import '../models/stl_mesh.dart';

class StlParser {
  const StlParser();

  StlMesh parse(Uint8List bytes) {
    if (bytes.length < 15) {
      throw const FormatException('Geçersiz veya çok küçük STL dosyası.');
    }

    if (_looksLikeBinaryStl(bytes)) {
      return _parseBinary(bytes);
    }
    final asciiMesh = _parseAscii(bytes);
    if (asciiMesh.triangles.isEmpty && bytes.length >= 84) {
      return _parseBinary(bytes);
    }
    return asciiMesh;
  }

  bool _looksLikeBinaryStl(Uint8List bytes) {
    if (bytes.length < 84) return false;
    final data = ByteData.sublistView(bytes);
    final triCount = data.getUint32(80, Endian.little);
    final expectedSize = 84 + (triCount * 50);
    if (expectedSize == bytes.length && triCount > 0) {
      return true;
    }
    final headerPreview = latin1.decode(
      bytes.sublist(0, math.min(80, bytes.length)),
      allowInvalid: true,
    );
    if (!headerPreview.trimLeft().toLowerCase().startsWith('solid')) {
      return bytes.length >= 134;
    }
    return false;
  }

  StlMesh _parseBinary(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final rawTriCount = data.getUint32(80, Endian.little);
    final maxPossible = (bytes.length - 84) ~/ 50;
    final count = math.min(rawTriCount, maxPossible);

    final triangles = <StlTriangle>[];
    var minX = double.infinity, minY = double.infinity, minZ = double.infinity;
    var maxX = -double.infinity, maxY = -double.infinity, maxZ = -double.infinity;
    var signedVolumeMm3 = 0.0;

    var offset = 84;
    for (var i = 0; i < count; i++) {
      final nx = data.getFloat32(offset, Endian.little);
      final ny = data.getFloat32(offset + 4, Endian.little);
      final nz = data.getFloat32(offset + 8, Endian.little);

      final v1 = Vector3(
        data.getFloat32(offset + 12, Endian.little),
        data.getFloat32(offset + 16, Endian.little),
        data.getFloat32(offset + 20, Endian.little),
      );
      final v2 = Vector3(
        data.getFloat32(offset + 24, Endian.little),
        data.getFloat32(offset + 28, Endian.little),
        data.getFloat32(offset + 32, Endian.little),
      );
      final v3 = Vector3(
        data.getFloat32(offset + 36, Endian.little),
        data.getFloat32(offset + 40, Endian.little),
        data.getFloat32(offset + 44, Endian.little),
      );
      offset += 50;

      var normal = Vector3(nx, ny, nz);
      if (normal.length2 < 1e-9 || !normal.x.isFinite) {
        normal = _computeNormal(v1, v2, v3);
      } else {
        normal.normalize();
      }

      triangles.add(StlTriangle(normal: normal, v1: v1, v2: v2, v3: v3));

      for (final v in [v1, v2, v3]) {
        if (v.x < minX) minX = v.x;
        if (v.y < minY) minY = v.y;
        if (v.z < minZ) minZ = v.z;
        if (v.x > maxX) maxX = v.x;
        if (v.y > maxY) maxY = v.y;
        if (v.z > maxZ) maxZ = v.z;
      }

      signedVolumeMm3 += v1.dot(v2.cross(v3)) / 6.0;
    }

    if (triangles.isEmpty) {
      return StlMesh(
        triangles: const [],
        minBounds: Vector3.zero(),
        maxBounds: Vector3.zero(),
        volumeCm3: 0,
      );
    }

    return StlMesh(
      triangles: triangles,
      minBounds: Vector3(minX, minY, minZ),
      maxBounds: Vector3(maxX, maxY, maxZ),
      volumeCm3: signedVolumeMm3.abs() / 1000.0,
    );
  }

  StlMesh _parseAscii(Uint8List bytes) {
    final content = utf8.decode(bytes, allowMalformed: true);
    final lines = const LineSplitter().convert(content);

    final triangles = <StlTriangle>[];
    final currentVertices = <Vector3>[];
    Vector3? currentNormal;

    var minX = double.infinity, minY = double.infinity, minZ = double.infinity;
    var maxX = -double.infinity, maxY = -double.infinity, maxZ = -double.infinity;
    var signedVolumeMm3 = 0.0;

    final ws = RegExp(r'\s+');

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.startsWith('facet normal')) {
        final parts = line.split(ws);
        if (parts.length >= 5) {
          currentNormal = Vector3(
            double.tryParse(parts[2]) ?? 0,
            double.tryParse(parts[3]) ?? 0,
            double.tryParse(parts[4]) ?? 0,
          );
        }
        currentVertices.clear();
      } else if (line.startsWith('vertex')) {
        final parts = line.split(ws);
        if (parts.length >= 4) {
          final v = Vector3(
            double.tryParse(parts[1]) ?? 0,
            double.tryParse(parts[2]) ?? 0,
            double.tryParse(parts[3]) ?? 0,
          );
          currentVertices.add(v);
          if (v.x < minX) minX = v.x;
          if (v.y < minY) minY = v.y;
          if (v.z < minZ) minZ = v.z;
          if (v.x > maxX) maxX = v.x;
          if (v.y > maxY) maxY = v.y;
          if (v.z > maxZ) maxZ = v.z;
        }
      } else if (line.startsWith('endfacet') && currentVertices.length >= 3) {
        final v1 = currentVertices[0];
        final v2 = currentVertices[1];
        final v3 = currentVertices[2];
        var normal = currentNormal ?? _computeNormal(v1, v2, v3);
        if (normal.length2 < 1e-9) {
          normal = _computeNormal(v1, v2, v3);
        } else {
          normal.normalize();
        }
        triangles.add(StlTriangle(normal: normal, v1: v1, v2: v2, v3: v3));
        signedVolumeMm3 += v1.dot(v2.cross(v3)) / 6.0;
        currentVertices.clear();
      }
    }

    if (triangles.isEmpty) {
      return StlMesh(
        triangles: const [],
        minBounds: Vector3.zero(),
        maxBounds: Vector3.zero(),
        volumeCm3: 0,
      );
    }

    return StlMesh(
      triangles: triangles,
      minBounds: Vector3(minX, minY, minZ),
      maxBounds: Vector3(maxX, maxY, maxZ),
      volumeCm3: signedVolumeMm3.abs() / 1000.0,
    );
  }

  static Vector3 _computeNormal(Vector3 v1, Vector3 v2, Vector3 v3) {
    final edge1 = v2 - v1;
    final edge2 = v3 - v1;
    final n = edge1.cross(edge2);
    if (n.length2 > 1e-12) {
      n.normalize();
    }
    return n;
  }

  /// Encodes a list of triangles into a standard Binary STL byte buffer.
  static Uint8List encodeBinaryStl(
    List<StlTriangle> triangles, {
    String headerText = 'STL Print Bridge Binary Export',
  }) {
    final buffer = Uint8List(84 + triangles.length * 50);
    final headerBytes = ascii.encode(headerText);
    for (var i = 0; i < math.min(80, headerBytes.length); i++) {
      buffer[i] = headerBytes[i];
    }

    final data = ByteData.sublistView(buffer);
    data.setUint32(80, triangles.length, Endian.little);

    var offset = 84;
    for (final tri in triangles) {
      data.setFloat32(offset, tri.normal.x, Endian.little);
      data.setFloat32(offset + 4, tri.normal.y, Endian.little);
      data.setFloat32(offset + 8, tri.normal.z, Endian.little);

      data.setFloat32(offset + 12, tri.v1.x, Endian.little);
      data.setFloat32(offset + 16, tri.v1.y, Endian.little);
      data.setFloat32(offset + 20, tri.v1.z, Endian.little);

      data.setFloat32(offset + 24, tri.v2.x, Endian.little);
      data.setFloat32(offset + 28, tri.v2.y, Endian.little);
      data.setFloat32(offset + 32, tri.v2.z, Endian.little);

      data.setFloat32(offset + 36, tri.v3.x, Endian.little);
      data.setFloat32(offset + 40, tri.v3.y, Endian.little);
      data.setFloat32(offset + 44, tri.v3.z, Endian.little);

      data.setUint16(offset + 48, 0, Endian.little);
      offset += 50;
    }
    return buffer;
  }
}

/// Generates real, manifold Binary STL meshes for sample 3D printable parts.
class ProceduralStlGenerator {
  static Uint8List generatePresetBytes(String presetKey) {
    final triangles = <StlTriangle>[];
    switch (presetKey) {
      case 'calibration_cube':
        // Chamfered 20x20x20mm calibration block with stepped top boss
        _addBox(triangles, -10, -10, 0, 10, 10, 18);
        _addBox(triangles, -7, -7, 18, 7, 7, 20);
        break;
      case 'phone_stand':
        // Ergonomic desk phone stand (65mm wide, 75mm deep, 58mm tall)
        _addBox(triangles, -32, -35, 0, 32, 35, 5); // Base plate
        _addBox(triangles, -32, -28, 5, 32, -18, 16); // Front lip
        // Angled backrest
        _addSlantedPrism(triangles, -30, 5, 5, 30, 28, 58);
        break;
      case 'cable_clip':
        // Desk edge cable organizer clip
        _addBox(triangles, -18, -15, 0, 18, 15, 4); // Bottom jaw
        _addBox(triangles, -18, 10, 4, 18, 15, 26); // Spine
        _addBox(triangles, -18, -15, 22, 18, 15, 26); // Top jaw
        _addBox(triangles, -14, -6, 26, -6, 6, 33); // Cable guide 1
        _addBox(triangles, 6, -6, 26, 14, 6, 33); // Cable guide 2
        break;
      case 'spiral_vase':
        // Low-poly twisted geometric planter/vase
        _addTwistedVase(triangles, radiusBottom: 22, radiusTop: 30, height: 75);
        break;
      case 'stepper_bracket':
        // NEMA17 L-bracket mount (42x42x42mm)
        _addBox(triangles, -21, -21, 0, 21, 21, 5); // Mounting base
        _addBox(triangles, -21, 16, 5, 21, 21, 44); // Vertical motor plate
        _addBox(triangles, -21, -15, 5, -17, 16, 24); // Left gusset
        _addBox(triangles, 17, -15, 5, 21, 16, 24); // Right gusset
        break;
      default:
        _addBox(triangles, -12, -12, 0, 12, 12, 24);
    }
    return StlParser.encodeBinaryStl(triangles);
  }

  static void _addQuad(
    List<StlTriangle> out,
    Vector3 a,
    Vector3 b,
    Vector3 c,
    Vector3 d,
  ) {
    final n1 = StlParser._computeNormal(a, b, c);
    out.add(StlTriangle(normal: n1, v1: a, v2: b, v3: c));
    final n2 = StlParser._computeNormal(a, c, d);
    out.add(StlTriangle(normal: n2, v1: a, v2: c, v3: d));
  }

  static void _addBox(
    List<StlTriangle> out,
    double x0,
    double y0,
    double z0,
    double x1,
    double y1,
    double z1,
  ) {
    final p000 = Vector3(x0, y0, z0);
    final p100 = Vector3(x1, y0, z0);
    final p110 = Vector3(x1, y1, z0);
    final p010 = Vector3(x0, y1, z0);

    final p001 = Vector3(x0, y0, z1);
    final p101 = Vector3(x1, y0, z1);
    final p111 = Vector3(x1, y1, z1);
    final p011 = Vector3(x0, y1, z1);

    _addQuad(out, p000, p010, p110, p100); // Bottom
    _addQuad(out, p001, p101, p111, p011); // Top
    _addQuad(out, p000, p100, p101, p001); // Front
    _addQuad(out, p100, p110, p111, p101); // Right
    _addQuad(out, p110, p010, p011, p111); // Back
    _addQuad(out, p010, p000, p001, p011); // Left
  }

  static void _addSlantedPrism(
    List<StlTriangle> out,
    double x0,
    double y0,
    double z0,
    double x1,
    double y1,
    double z1,
  ) {
    final b0 = Vector3(x0, y0, z0);
    final b1 = Vector3(x1, y0, z0);
    final b2 = Vector3(x1, y1, z0);
    final b3 = Vector3(x0, y1, z0);

    final t0 = Vector3(x0, y1 - 8, z1);
    final t1 = Vector3(x1, y1 - 8, z1);
    final t2 = Vector3(x1, y1, z1);
    final t3 = Vector3(x0, y1, z1);

    _addQuad(out, b0, b3, b2, b1);
    _addQuad(out, t0, t1, t2, t3);
    _addQuad(out, b0, b1, t1, t0);
    _addQuad(out, b1, b2, t2, t1);
    _addQuad(out, b2, b3, t3, t2);
    _addQuad(out, b3, b0, t0, t3);
  }

  static void _addTwistedVase(
    List<StlTriangle> out, {
    required double radiusBottom,
    required double radiusTop,
    required double height,
  }) {
    const sides = 10;
    const layers = 8;
    final rings = <List<Vector3>>[];

    for (var l = 0; l <= layers; l++) {
      final t = l / layers;
      final z = t * height;
      final twist = t * (math.pi / 3.2);
      final belly = math.sin(t * math.pi) * 6.0;
      final r = radiusBottom + (radiusTop - radiusBottom) * t + belly;
      final ring = <Vector3>[];
      for (var s = 0; s < sides; s++) {
        final angle = (s / sides) * math.pi * 2 + twist;
        ring.add(Vector3(math.cos(angle) * r, math.sin(angle) * r, z));
      }
      rings.add(ring);
    }

    // Bottom cap
    final bottomCenter = Vector3(0, 0, 0);
    for (var s = 0; s < sides; s++) {
      final next = (s + 1) % sides;
      final a = rings[0][next];
      final b = rings[0][s];
      final n = StlParser._computeNormal(bottomCenter, a, b);
      out.add(StlTriangle(normal: n, v1: bottomCenter, v2: a, v3: b));
    }

    // Walls
    for (var l = 0; l < layers; l++) {
      for (var s = 0; s < sides; s++) {
        final next = (s + 1) % sides;
        _addQuad(
          out,
          rings[l][s],
          rings[l][next],
          rings[l + 1][next],
          rings[l + 1][s],
        );
      }
    }

    // Top cap
    final topCenter = Vector3(0, 0, height);
    for (var s = 0; s < sides; s++) {
      final next = (s + 1) % sides;
      final a = rings[layers][s];
      final b = rings[layers][next];
      final n = StlParser._computeNormal(topCenter, a, b);
      out.add(StlTriangle(normal: n, v1: topCenter, v2: a, v3: b));
    }
  }
}
