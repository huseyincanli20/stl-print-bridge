import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' as vm;

import '../../../domain/models/stl_mesh.dart';

class StlMeshViewer extends StatefulWidget {
  const StlMeshViewer({
    super.key,
    required this.mesh,
    this.accentColor = const Color(0xFF10B981),
    this.compact = false,
  });

  final StlMesh mesh;
  final Color accentColor;
  final bool compact;

  @override
  State<StlMeshViewer> createState() => _StlMeshViewerState();
}

class _StlMeshViewerState extends State<StlMeshViewer>
    with SingleTickerProviderStateMixin {
  double _yaw = -0.65;
  double _pitch = 0.48;
  double _zoom = 1.0;
  bool _wireframe = false;
  bool _autoRotate = false;
  late final AnimationController _spinController;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 16),
    )..addListener(() {
        if (_autoRotate && mounted) {
          setState(() {
            _yaw += 0.012;
          });
        }
      });
  }

  @override
  void dispose() {
    _spinController.dispose();
    super.dispose();
  }

  void _toggleAutoRotate() {
    setState(() {
      _autoRotate = !_autoRotate;
      if (_autoRotate) {
        _spinController.repeat();
      } else {
        _spinController.stop();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.mesh.triangles.isEmpty) {
      return const Center(child: Text('Önizlenecek 3B yüzey yok'));
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.compact ? 12 : 16),
      child: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -0.2),
            radius: 1.1,
            colors: [Color(0xFF1E293B), Color(0xFF090E1A)],
          ),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: Listener(
                onPointerSignal: (event) {
                  if (event is PointerScrollEvent) {
                    setState(() {
                      final delta = event.scrollDelta.dy > 0 ? 0.90 : 1.10;
                      _zoom = (_zoom * delta).clamp(0.45, 3.2);
                    });
                  }
                },
                child: GestureDetector(
                  onScaleUpdate: (details) {
                    setState(() {
                      _yaw += details.focalPointDelta.dx * 0.012;
                      _pitch = (_pitch + details.focalPointDelta.dy * 0.012)
                          .clamp(-1.45, 1.45);
                      if ((details.scale - 1.0).abs() > 0.01) {
                        _zoom = (_zoom * details.scale).clamp(0.45, 3.2);
                      }
                    });
                  },
                  child: CustomPaint(
                    painter: _MeshScenePainter(
                      mesh: widget.mesh,
                      yaw: _yaw,
                      pitch: _pitch,
                      zoom: _zoom,
                      wireframe: _wireframe,
                      baseColor: widget.accentColor,
                    ),
                  ),
                ),
              ),
            ),
            if (!widget.compact) ...[
              Positioned(
                left: 12,
                top: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.52),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white.withOpacity(0.1)),
                  ),
                  child: Text(
                    '${widget.mesh.widthMm.toStringAsFixed(1)} × '
                    '${widget.mesh.depthMm.toStringAsFixed(1)} × '
                    '${widget.mesh.heightMm.toStringAsFixed(1)} mm  •  '
                    '${widget.mesh.triangleCount} üçgen',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.white70,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 10,
                bottom: 10,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ViewerActionChip(
                      icon: _autoRotate
                          ? Icons.pause_circle_outline
                          : Icons.threesixty_rounded,
                      label: _autoRotate ? 'Durdur' : 'Döndür',
                      active: _autoRotate,
                      onTap: _toggleAutoRotate,
                    ),
                    const SizedBox(width: 6),
                    _ViewerActionChip(
                      icon: Icons.grid_4x4_rounded,
                      label: 'Tel Kafes',
                      active: _wireframe,
                      onTap: () => setState(() => _wireframe = !_wireframe),
                    ),
                    const SizedBox(width: 6),
                    _ViewerActionChip(
                      icon: Icons.center_focus_strong_rounded,
                      label: 'Sıfırla',
                      active: false,
                      onTap: () => setState(() {
                        _yaw = -0.65;
                        _pitch = 0.48;
                        _zoom = 1.0;
                      }),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ViewerActionChip extends StatelessWidget {
  const _ViewerActionChip({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active
          ? const Color(0xFF10B981).withOpacity(0.28)
          : Colors.black.withOpacity(0.55),
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: Colors.white),
              const SizedBox(width: 5),
              Text(
                label,
                style: const TextStyle(fontSize: 11.5, color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProjectedFace {
  const _ProjectedFace({
    required this.p1,
    required this.p2,
    required this.p3,
    required this.depth,
    required this.shade,
  });

  final Offset p1;
  final Offset p2;
  final Offset p3;
  final double depth;
  final double shade;
}

class _MeshScenePainter extends CustomPainter {
  _MeshScenePainter({
    required this.mesh,
    required this.yaw,
    required this.pitch,
    required this.zoom,
    required this.wireframe,
    required this.baseColor,
  });

  final StlMesh mesh;
  final double yaw;
  final double pitch;
  final double zoom;
  final bool wireframe;
  final Color baseColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || mesh.triangles.isEmpty) return;

    final maxDim = math.max(1.0, mesh.maxDimensionMm);
    final baseScale = (math.min(size.width, size.height) * 0.56 * zoom) / maxDim;
    final center = mesh.center;
    final screenCenter = Offset(size.width / 2, size.height * 0.54);

    // Rotation where model Z is vertical up -> screen Y
    final cosYaw = math.cos(yaw);
    final sinYaw = math.sin(yaw);
    final cosPitch = math.cos(pitch);
    final sinPitch = math.sin(pitch);

    vm.Vector3 transformPoint(vm.Vector3 world) {
      final x = world.x - center.x;
      final y = world.y - center.y;
      final z = world.z - center.z;

      // Orbit around Z axis (yaw), then tilt X axis (pitch)
      final rx = x * cosYaw - y * sinYaw;
      final ry = x * sinYaw + y * cosYaw;
      final rz = z;

      final py = ry * cosPitch - rz * sinPitch;
      final pz = ry * sinPitch + rz * cosPitch;
      return vm.Vector3(rx, py, pz);
    }

    Offset projectToScreen(vm.Vector3 camPos) {
      const fovDistance = 420.0;
      final perspective = fovDistance / math.max(120.0, fovDistance + camPos.y * 0.6);
      return Offset(
        screenCenter.dx + camPos.x * baseScale * perspective,
        screenCenter.dy - camPos.z * baseScale * perspective,
      );
    }

    // Draw build plate grid at minBounds.z
    final gridPaint = Paint()
      ..color = Colors.white.withOpacity(0.08)
      ..strokeWidth = 1.0;
    final gridHalf = maxDim * 0.75;
    const gridSteps = 6;
    final zFloor = mesh.minBounds.z;
    for (var i = -gridSteps; i <= gridSteps; i++) {
      final t = (i / gridSteps) * gridHalf;
      final a1 = projectToScreen(
        transformPoint(vm.Vector3(center.x - gridHalf, center.y + t, zFloor)),
      );
      final a2 = projectToScreen(
        transformPoint(vm.Vector3(center.x + gridHalf, center.y + t, zFloor)),
      );
      canvas.drawLine(a1, a2, gridPaint);

      final b1 = projectToScreen(
        transformPoint(vm.Vector3(center.x + t, center.y - gridHalf, zFloor)),
      );
      final b2 = projectToScreen(
        transformPoint(vm.Vector3(center.x + t, center.y + gridHalf, zFloor)),
      );
      canvas.drawLine(b1, b2, gridPaint);
    }

    // Decimate smoothly if huge STL (> 6000 triangles) for 60fps interactive drag
    final totalTris = mesh.triangles.length;
    final stride = totalTris > 6000 ? (totalTris ~/ 4500) : 1;

    final lightDir = vm.Vector3(-0.45, -0.65, 0.72)..normalize();
    final faces = <_ProjectedFace>[];

    for (var i = 0; i < totalTris; i += stride) {
      final tri = mesh.triangles[i];
      final c1 = transformPoint(tri.v1);
      final c2 = transformPoint(tri.v2);
      final c3 = transformPoint(tri.v3);

      // Rotate normal to view space for directional shading
      final nx = tri.normal.x * cosYaw - tri.normal.y * sinYaw;
      final ny = tri.normal.x * sinYaw + tri.normal.y * cosYaw;
      final nz = tri.normal.z;
      final vny = ny * cosPitch - nz * sinPitch;
      final vnz = ny * sinPitch + nz * cosPitch;
      final viewNormal = vm.Vector3(nx, vny, vnz);
      if (viewNormal.length2 > 1e-9) {
        viewNormal.normalize();
      }

      final diffuse = viewNormal.dot(lightDir).abs();
      final shade = (0.28 + diffuse * 0.72).clamp(0.2, 1.0);
      final avgDepth = (c1.y + c2.y + c3.y) / 3.0;

      faces.add(
        _ProjectedFace(
          p1: projectToScreen(c1),
          p2: projectToScreen(c2),
          p3: projectToScreen(c3),
          depth: avgDepth,
          shade: shade,
        ),
      );
    }

    // Painter's algorithm: farthest first (largest y in camera space)
    faces.sort((a, b) => b.depth.compareTo(a.depth));

    final fillPaint = Paint()..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = wireframe ? 1.05 : 0.45
      ..color = wireframe
          ? baseColor.withOpacity(0.88)
          : Colors.black.withOpacity(0.18);

    final hsl = HSLColor.fromColor(baseColor);

    for (final face in faces) {
      final path = Path()
        ..moveTo(face.p1.dx, face.p1.dy)
        ..lineTo(face.p2.dx, face.p2.dy)
        ..lineTo(face.p3.dx, face.p3.dy)
        ..close();

      if (!wireframe) {
        final lightness = (0.18 + face.shade * 0.44).clamp(0.12, 0.75);
        fillPaint.color = hsl.withLightness(lightness).toColor();
        canvas.drawPath(path, fillPaint);
      }
      if (wireframe || faces.length < 1800) {
        canvas.drawPath(path, strokePaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MeshScenePainter oldDelegate) {
    return oldDelegate.mesh != mesh ||
        oldDelegate.yaw != yaw ||
        oldDelegate.pitch != pitch ||
        oldDelegate.zoom != zoom ||
        oldDelegate.wireframe != wireframe ||
        oldDelegate.baseColor != baseColor;
  }
}
