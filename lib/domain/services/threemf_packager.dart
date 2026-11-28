import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:vector_math/vector_math_64.dart';

import '../models/stl_mesh.dart';

/// Packages an [StlMesh] into a valid Open Packaging Conventions `.3mf` container
/// compatible with Bambu Studio, Bambu Handy, Orca-Flashforge (Flash Studio),
/// Creality Print, and PrusaSlicer.
class ThreeMfPackager {
  const ThreeMfPackager();

  Uint8List packMeshTo3mf({
    required StlMesh mesh,
    required String title,
    String author = 'STL Print Bridge',
  }) {
    final archive = Archive();

    archive.addFile(
      ArchiveFile.string(
        '[Content_Types].xml',
        '''<?xml version="1.0" encoding="UTF-8"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="model" ContentType="application/vnd.ms-package.3dmanufacturing-3dmodel+xml"/>
</Types>''',
      ),
    );

    archive.addFile(
      ArchiveFile.string(
        '_rels/.rels',
        '''<?xml version="1.0" encoding="UTF-8"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Target="/3D/3dmodel.model" Id="rel0" Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/>
</Relationships>''',
      ),
    );

    final modelXml = _build3dModelXml(
      mesh: mesh,
      title: _escapeXml(title),
      author: _escapeXml(author),
    );

    archive.addFile(ArchiveFile.string('3D/3dmodel.model', modelXml));

    return ZipEncoder().encodeBytes(archive);
  }

  String _build3dModelXml({
    required StlMesh mesh,
    required String title,
    required String author,
  }) {
    // Center X/Y around origin and place bottom on Z = 0 for clean slicer plate import
    final shiftX = -mesh.center.x;
    final shiftY = -mesh.center.y;
    final shiftZ = -mesh.minBounds.z;

    final vertexIndexByKey = <String, int>{};
    final verticesXml = StringBuffer();
    final trianglesXml = StringBuffer();

    int registerVertex(Vector3 v) {
      final vx = (v.x + shiftX);
      final vy = (v.y + shiftY);
      final vz = (v.z + shiftZ);
      final key =
          '${vx.toStringAsFixed(4)}_${vy.toStringAsFixed(4)}_${vz.toStringAsFixed(4)}';
      final existing = vertexIndexByKey[key];
      if (existing != null) return existing;

      final idx = vertexIndexByKey.length;
      vertexIndexByKey[key] = idx;
      verticesXml.writeln(
        '          <vertex x="${vx.toStringAsFixed(4)}" y="${vy.toStringAsFixed(4)}" z="${vz.toStringAsFixed(4)}"/>',
      );
      return idx;
    }

    for (final tri in mesh.triangles) {
      final i1 = registerVertex(tri.v1);
      final i2 = registerVertex(tri.v2);
      final i3 = registerVertex(tri.v3);
      if (i1 == i2 || i2 == i3 || i1 == i3) continue;
      trianglesXml.writeln(
        '          <triangle v1="$i1" v2="$i2" v3="$i3"/>',
      );
    }

    return '''<?xml version="1.0" encoding="UTF-8"?>
<model unit="millimeter" xml:lang="en-US" xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02">
  <metadata name="Title">$title</metadata>
  <metadata name="Designer">$author</metadata>
  <metadata name="Application">STL Print Bridge</metadata>
  <resources>
    <object id="1" type="model">
      <mesh>
        <vertices>
$verticesXml        </vertices>
        <triangles>
$trianglesXml        </triangles>
      </mesh>
    </object>
  </resources>
  <build>
    <item objectid="1"/>
  </build>
</model>''';
  }

  String _escapeXml(String input) {
    return const HtmlEscape(HtmlEscapeMode.element).convert(input);
  }
}
