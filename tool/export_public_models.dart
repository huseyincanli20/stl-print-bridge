import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:stl_print_bridge/domain/services/stl_parser.dart';
import 'package:stl_print_bridge/domain/services/threemf_packager.dart';

void main() {
  const parser = StlParser();
  const packager = ThreeMfPackager();

  final items = <({String key, String fileName, String title})>[
    (
      key: 'calibration_cube',
      fileName: 'xyz_calibration_cube_20mm',
      title: 'XYZ Calibration Cube 20mm',
    ),
    (
      key: 'phone_stand',
      fileName: 'ergonomic_phone_stand',
      title: 'Ergonomic Desk Phone Stand',
    ),
    (
      key: 'cable_clip',
      fileName: 'desk_cable_clip_dual',
      title: 'Dual Desk Cable Clip',
    ),
    (
      key: 'spiral_vase',
      fileName: 'twisted_poly_vase',
      title: 'Twisted Low Poly Vase',
    ),
    (
      key: 'stepper_bracket',
      fileName: 'nema17_gusset_bracket',
      title: 'NEMA17 Stepper Bracket',
    ),
  ];

  final outDir = Directory('public_models');
  if (!outDir.existsSync()) {
    outDir.createSync(recursive: true);
  }

  for (final item in items) {
    final stlBytes = ProceduralStlGenerator.generatePresetBytes(item.key);
    final mesh = parser.parse(stlBytes);
    final threeMfBytes = packager.packMeshTo3mf(
      mesh: mesh,
      title: item.title,
    );

    File(p.join(outDir.path, '${item.fileName}.stl')).writeAsBytesSync(stlBytes);
    File(p.join(outDir.path, '${item.fileName}.3mf'))
        .writeAsBytesSync(threeMfBytes);
  }
  stdout.writeln('Generated 10 model files (.stl + .3mf) in public_models/');
}
