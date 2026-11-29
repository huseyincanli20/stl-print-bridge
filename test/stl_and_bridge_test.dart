import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:stl_print_bridge/data/services/platform/file_bridge_stub.dart';
import 'package:stl_print_bridge/data/services/slicer_bridge_service.dart';
import 'package:stl_print_bridge/domain/models/slicer_target.dart';
import 'package:stl_print_bridge/domain/models/stl_model_entry.dart';
import 'package:stl_print_bridge/domain/services/stl_parser.dart';
import 'package:stl_print_bridge/domain/services/threemf_packager.dart';

void main() {
  group('StlParser & ThreeMfPackager', () {
    test('parses procedural Binary STL dimensions and volume accurately', () {
      const parser = StlParser();
      final bytes = ProceduralStlGenerator.generatePresetBytes(
        'calibration_cube',
      );
      final mesh = parser.parse(bytes);

      expect(mesh.triangleCount, greaterThan(12));
      expect(mesh.widthMm, closeTo(20.0, 0.01));
      expect(mesh.depthMm, closeTo(20.0, 0.01));
      expect(mesh.heightMm, closeTo(20.0, 0.01));
      expect(mesh.volumeCm3, greaterThan(7.0));
      expect(mesh.surfaceAreaCm2, greaterThan(20.0));
      expect(mesh.estimatedLayerCount, 100);
      expect(mesh.formattedPrintTime, isNotEmpty);
    });

    test('parses ASCII STL format', () {
      const asciiStl = '''
solid test_pyramid
  facet normal 0 0 -1
    outer loop
      vertex 0 0 0
      vertex 0 10 0
      vertex 10 0 0
    endloop
  endfacet
  facet normal 0 -1 0
    outer loop
      vertex 0 0 0
      vertex 10 0 0
      vertex 0 0 15
    endloop
  endfacet
endsolid test_pyramid
''';
      const parser = StlParser();
      final mesh = parser.parse(Uint8List.fromList(utf8.encode(asciiStl)));

      expect(mesh.triangleCount, 2);
      expect(mesh.widthMm, closeTo(10.0, 0.01));
      expect(mesh.heightMm, closeTo(15.0, 0.01));
    });

    test('converts STL mesh into valid 3MF ZIP package with 3dmodel.model', () {
      const parser = StlParser();
      const packager = ThreeMfPackager();

      final stlBytes =
          ProceduralStlGenerator.generatePresetBytes('phone_stand');
      final mesh = parser.parse(stlBytes);

      final threeMfBytes = packager.packMeshTo3mf(
        mesh: mesh,
        title: 'Test Stand & Holder',
        author: 'MakerTR',
      );

      final decodedZip = ZipDecoder().decodeBytes(threeMfBytes);
      final names = decodedZip.map((f) => f.name).toSet();

      expect(names, contains('[Content_Types].xml'));
      expect(names, contains('_rels/.rels'));
      expect(names, contains('3D/3dmodel.model'));

      final modelEntry =
          decodedZip.firstWhere((f) => f.name == '3D/3dmodel.model');
      final xmlText = utf8.decode(modelEntry.content);
      expect(xmlText, contains('<vertex '));
      expect(xmlText, contains('<triangle '));
      expect(xmlText, contains('Test Stand &amp; Holder'));
    });
  });

  group('SlicerBridgeService Deep Links', () {
    test('builds Bambu Studio, Creality Print, and Flash Studio URLs', () {
      final service = SlicerBridgeService(
        fileBridge: createPlatformFileBridge(),
      );
      final entry = StlModelEntry(
        id: 'm1',
        title: 'Calibration Cube',
        description: 'Test',
        author: 'User',
        category: ModelCategory.calibration,
        recommendedMaterial: 'PLA',
        isPublic: true,
        isOwnedByUser: true,
        isSavedToLibrary: true,
        likesCount: 5,
        downloadsCount: 2,
        triangleCount: 24,
        widthMm: 20,
        depthMm: 20,
        heightMm: 20,
        volumeCm3: 8,
        estimatedGrams: 3.5,
        fileSizeBytes: 1284,
        fileName: 'cube.stl',
        hostedFileUrl: 'https://cdn.stlprintbridge.app/models/m1/cube.stl',
        createdAt: DateTime(2026, 11, 29),
      );

      final bambuStudio = SlicerTarget.presets
          .firstWhere((t) => t.id == 'bambu_studio');
      final crealityPrint = SlicerTarget.presets
          .firstWhere((t) => t.id == 'creality_print');
      final flashStudio = SlicerTarget.presets
          .firstWhere((t) => t.id == 'flash_studio');

      final bambuUri = service.buildTargetProtocolUri(
        target: bambuStudio,
        entry: entry,
        format: ExportContainerFormat.threemf,
      );
      expect(bambuUri, startsWith('bambustudio://open?file='));
      expect(bambuUri, contains('.3mf'));

      final crealityUri = service.buildTargetProtocolUri(
        target: crealityPrint,
        entry: entry,
        format: ExportContainerFormat.stl,
      );
      expect(crealityUri, startsWith('crealityprint://open?file='));
      expect(crealityUri, contains('cube.stl'));

      final flashUri = service.buildTargetProtocolUri(
        target: flashStudio,
        entry: entry,
        format: ExportContainerFormat.threemf,
      );
      expect(flashUri, startsWith('orcaslicer://open?file='));
    });
  });
}
