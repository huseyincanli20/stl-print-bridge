import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:vector_math/vector_math_64.dart' as vm;

import 'package:stl_print_bridge/domain/models/stl_mesh.dart';
import 'package:stl_print_bridge/ui/features/viewer_3d/viewer_models.dart';

class StlMeshViewer extends StatefulWidget {
  const StlMeshViewer({
    super.key,
    required this.mesh,
    this.accentColor = const Color(0xFF10B981),
    this.compact = false,
    this.isFullscreen = false,
    this.modelTitle,
  });

  final StlMesh mesh;
  final Color accentColor;
  final bool compact;
  final bool isFullscreen;
  final String? modelTitle;

  static Future<void> openFullscreenStudio(
    BuildContext context, {
    required StlMesh mesh,
    String? title,
  }) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (ctx) => Scaffold(
          backgroundColor: const Color(0xFF070B14),
          appBar: AppBar(
            backgroundColor: const Color(0xFF0B1120),
            title: Row(
              children: [
                const Icon(
                  Icons.view_in_ar_rounded,
                  color: Color(0xFF10B981),
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title != null
                        ? '$title — 3D Slicer Stüdyosu'
                        : '3D Slicer Stüdyosu',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16),
                  ),
                ),
              ],
            ),
          ),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: StlMeshViewer(
                mesh: mesh,
                isFullscreen: true,
                modelTitle: title,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  State<StlMeshViewer> createState() => _StlMeshViewerState();
}

class _StlMeshViewerState extends State<StlMeshViewer>
    with TickerProviderStateMixin {
  double _yaw = CameraViewPreset.iso.yaw;
  double _pitch = CameraViewPreset.iso.pitch;
  double _zoom = 1.0;
  Offset _panOffset = Offset.zero;

  MeshRenderMode _renderMode = MeshRenderMode.studio;
  FilamentSwatch _selectedSwatch = FilamentSwatch.presets.first;
  PrinterBedPreset _bedPreset = PrinterBedPreset.presets.first;

  bool _orthographic = false;
  bool _showDimensions = true;
  bool _panModeActive = false;
  bool _autoRotate = false;
  double _sliceFraction = 1.0; // 0.02 .. 1.0 Z-layer clipping
  int _mouseButtons = 0;

  late final AnimationController _spinController;
  late final AnimationController _camAnimController;
  VoidCallback? _camAnimListener;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 16),
    )..addListener(() {
        if (_autoRotate && mounted) {
          setState(() {
            _yaw += 0.010;
          });
        }
      });

    _camAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    );
  }

  @override
  void dispose() {
    if (_camAnimListener != null) {
      _camAnimController.removeListener(_camAnimListener!);
    }
    _spinController.dispose();
    _camAnimController.dispose();
    super.dispose();
  }

  void _animateToPreset(
    double targetYaw,
    double targetPitch, {
    double? targetZoom,
    Offset? targetPan,
  }) {
    if (_autoRotate) {
      _autoRotate = false;
      _spinController.stop();
    }
    if (_camAnimListener != null) {
      _camAnimController.removeListener(_camAnimListener!);
    }

    final startYaw = _yaw;
    final startPitch = _pitch;
    final startZoom = _zoom;
    final startPan = _panOffset;
    final endZoom = targetZoom ?? _zoom;
    final endPan = targetPan ?? _panOffset;

    final curved = CurvedAnimation(
      parent: _camAnimController,
      curve: Curves.easeOutCubic,
    );

    _camAnimListener = () {
      if (!mounted) return;
      final t = curved.value;
      setState(() {
        _yaw = ui.lerpDouble(startYaw, targetYaw, t)!;
        _pitch = ui.lerpDouble(startPitch, targetPitch, t)!;
        _zoom = ui.lerpDouble(startZoom, endZoom, t)!;
        _panOffset = Offset.lerp(startPan, endPan, t)!;
      });
    };

    _camAnimController
      ..reset()
      ..addListener(_camAnimListener!)
      ..forward();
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

  bool get _exceedsSelectedBed {
    if (_bedPreset.isAuto) return false;
    return widget.mesh.widthMm > _bedPreset.widthMm + 0.05 ||
        widget.mesh.depthMm > _bedPreset.depthMm + 0.05 ||
        widget.mesh.heightMm > _bedPreset.heightMm + 0.05;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.mesh.triangles.isEmpty) {
      return const Center(child: Text('Önizlenecek 3B yüzey yok'));
    }

    if (widget.compact) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.25),
              radius: 1.15,
              colors: [Color(0xFF1E293B), Color(0xFF080D1A)],
            ),
          ),
          child: CustomPaint(
            painter: _StudioMeshPainter(
              mesh: widget.mesh,
              yaw: -0.68,
              pitch: 0.48,
              zoom: 1.05,
              panOffset: Offset.zero,
              renderMode: MeshRenderMode.studio,
              swatch: FilamentSwatch(
                id: 'card',
                name: 'Card',
                color: widget.accentColor,
                specularStrength: 0.42,
                shininess: 26.0,
              ),
              bedPreset: PrinterBedPreset.presets.first,
              orthographic: false,
              showDimensions: false,
              sliceFraction: 1.0,
              compact: true,
            ),
          ),
        ),
      );
    }

    final mesh = widget.mesh;
    final currentZHeightMm = mesh.heightMm * _sliceFraction;
    final currentLayer = math.max(
      1,
      (mesh.estimatedLayerCount * _sliceFraction).round(),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: BoxDecoration(
          gradient: const RadialGradient(
            center: Alignment(0, -0.15),
            radius: 1.25,
            colors: [Color(0xFF1B263B), Color(0xFF070B14)],
          ),
          border: Border.all(color: Colors.white.withOpacity(0.10)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Stack(
          children: [
            // 1. Interactive 3D Viewport Canvas
            Positioned.fill(
              child: Listener(
                onPointerDown: (e) => _mouseButtons = e.buttons,
                onPointerMove: (e) => _mouseButtons = e.buttons,
                onPointerUp: (_) => _mouseButtons = 0,
                onPointerSignal: (event) {
                  if (event is PointerScrollEvent) {
                    setState(() {
                      final delta = event.scrollDelta.dy > 0 ? 0.89 : 1.12;
                      _zoom = (_zoom * delta).clamp(0.32, 5.0);
                    });
                  }
                },
                child: GestureDetector(
                  onDoubleTap: () => _animateToPreset(
                    CameraViewPreset.iso.yaw,
                    CameraViewPreset.iso.pitch,
                    targetZoom: 1.0,
                    targetPan: Offset.zero,
                  ),
                  onScaleUpdate: (details) {
                    setState(() {
                      final isRightOrMiddleDrag =
                          (_mouseButtons & kSecondaryMouseButton) != 0 ||
                              (_mouseButtons & kMiddleMouseButton) != 0;
                      final isMultiFingerPan = details.pointerCount >= 2 &&
                          (details.scale - 1.0).abs() < 0.04;

                      if (_panModeActive ||
                          isRightOrMiddleDrag ||
                          isMultiFingerPan) {
                        _panOffset += details.focalPointDelta;
                      } else {
                        _yaw += details.focalPointDelta.dx * 0.011;
                        _pitch = (_pitch + details.focalPointDelta.dy * 0.011)
                            .clamp(-1.55, 1.55);
                      }

                      if ((details.scale - 1.0).abs() > 0.012) {
                        _zoom = (_zoom * details.scale).clamp(0.32, 5.0);
                      }
                    });
                  },
                  child: CustomPaint(
                    painter: _StudioMeshPainter(
                      mesh: mesh,
                      yaw: _yaw,
                      pitch: _pitch,
                      zoom: _zoom,
                      panOffset: _panOffset,
                      renderMode: _renderMode,
                      swatch: _selectedSwatch,
                      bedPreset: _bedPreset,
                      orthographic: _orthographic,
                      showDimensions: _showDimensions,
                      sliceFraction: _sliceFraction,
                      compact: false,
                    ),
                  ),
                ),
              ),
            ),

            // 2. Top-Left Engineering Telemetry HUD
            Positioned(
              left: 12,
              top: 12,
              child: IgnorePointer(
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 310),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF090E1A).withOpacity(0.80),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white.withOpacity(0.10)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${mesh.widthMm.toStringAsFixed(1)} × '
                        '${mesh.depthMm.toStringAsFixed(1)} × '
                        '${mesh.heightMm.toStringAsFixed(1)} mm',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${mesh.triangleCount} üçgen • ${mesh.volumeCm3.toStringAsFixed(1)} cm³ • '
                        '${mesh.surfaceAreaCm2.toStringAsFixed(1)} cm² • ${mesh.formattedPrintTime}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.white70,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          _StatusPill(
                            label: mesh.needsSupport
                                ? 'Destek Önerilir (%${(mesh.overhangRatio * 100).toStringAsFixed(0)} sarkma)'
                                : 'Desteksiz Basılabilir ✓',
                            color: mesh.needsSupport
                                ? const Color(0xFFF59E0B)
                                : const Color(0xFF10B981),
                          ),
                          if (!_bedPreset.isAuto)
                            _StatusPill(
                              label: _exceedsSelectedBed
                                  ? 'Tablaya Sığmıyor!'
                                  : 'Tablaya Uygun ✓',
                              color: _exceedsSelectedBed
                                  ? const Color(0xFFEF4444)
                                  : const Color(0xFF38BDF8),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // 3. Top-Right Camera View Cube & Viewport Controls
            Positioned(
              right: 12,
              top: 12,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 5,
                  runSpacing: 5,
                  children: [
                    ...CameraViewPreset.values.map((preset) {
                      return _MiniHudButton(
                        label: preset.label,
                        tooltip: '${preset.label} Görünümü',
                        onTap: () => _animateToPreset(preset.yaw, preset.pitch),
                      );
                    }),
                    _MiniHudButton(
                      icon: _orthographic
                          ? Icons.grid_goldenratio_rounded
                          : Icons.panorama_photosphere_outlined,
                      label: _orthographic ? 'Orto' : 'Persp',
                      active: _orthographic,
                      tooltip: 'Ortografik / Perspektif Kamera',
                      onTap: () =>
                          setState(() => _orthographic = !_orthographic),
                    ),
                    _MiniHudButton(
                      icon: Icons.straighten_rounded,
                      tooltip: '3D Ölçü Çizgilerini Göster/Gizle',
                      active: _showDimensions,
                      onTap: () =>
                          setState(() => _showDimensions = !_showDimensions),
                    ),
                    if (!widget.isFullscreen)
                      _MiniHudButton(
                        icon: Icons.fullscreen_rounded,
                        label: 'Tam Ekran',
                        active: false,
                        tooltip: 'Tam Ekran 3D Slicer Stüdyosunu Aç',
                        onTap: () => StlMeshViewer.openFullscreenStudio(
                          context,
                          mesh: widget.mesh,
                          title: widget.modelTitle,
                        ),
                      ),
                  ],
                ),
              ),
            ),

            // 4. Right-Side Vertical Z-Layer Cross-Section Slider (Slicer Preview!)
            Positioned(
              right: 10,
              top: 86,
              bottom: 72,
              child: Container(
                width: 44,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF090E1A).withOpacity(0.78),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white.withOpacity(0.10)),
                ),
                child: Column(
                  children: [
                    Tooltip(
                      message:
                          'Z-Katman Kesit İnceleyici (Çift dokunuş: Tam katman)',
                      child: GestureDetector(
                        onTap: () => setState(() => _sliceFraction = 1.0),
                        child: Column(
                          children: [
                            Icon(
                              Icons.layers_rounded,
                              size: 16,
                              color: _sliceFraction < 0.999
                                  ? const Color(0xFF06B6D4)
                                  : Colors.white70,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'K:$currentLayer',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.bold,
                                color: _sliceFraction < 0.999
                                    ? const Color(0xFF38BDF8)
                                    : Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: RotatedBox(
                        quarterTurns: 3,
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3.5,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 7,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 13,
                            ),
                            activeTrackColor: const Color(0xFF10B981),
                            inactiveTrackColor: Colors.white24,
                            thumbColor: const Color(0xFF34D399),
                          ),
                          child: Slider(
                            value: _sliceFraction,
                            min: 0.03,
                            max: 1.0,
                            onChanged: (v) =>
                                setState(() => _sliceFraction = v),
                          ),
                        ),
                      ),
                    ),
                    Text(
                      '${currentZHeightMm.toStringAsFixed(1)}\nmm',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 9,
                        height: 1.1,
                        color: Colors.white60,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // 5. Bottom Studio Toolbar (Render Modes, Filament Swatches, Printer Plate, Pan/Zoom)
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF090E1A).withOpacity(0.84),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white.withOpacity(0.10)),
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      // Render modes
                      ...MeshRenderMode.values.map((mode) {
                        final selected = _renderMode == mode;
                        return Padding(
                          padding: const EdgeInsets.only(right: 5),
                          child: _MiniHudButton(
                            icon: mode.icon,
                            label: mode.label,
                            active: selected,
                            onTap: () => setState(() => _renderMode = mode),
                          ),
                        );
                      }),
                      Container(
                        width: 1,
                        height: 20,
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        color: Colors.white12,
                      ),
                      // Filament color swatches
                      ...FilamentSwatch.presets.map((swatch) {
                        final isSelected = _selectedSwatch.id == swatch.id;
                        return Tooltip(
                          message: swatch.name,
                          child: GestureDetector(
                            onTap: () =>
                                setState(() => _selectedSwatch = swatch),
                            child: Container(
                              width: 20,
                              height: 20,
                              margin: const EdgeInsets.only(right: 5),
                              decoration: BoxDecoration(
                                color: swatch.color,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: isSelected
                                      ? Colors.white
                                      : Colors.white24,
                                  width: isSelected ? 2.2 : 1.0,
                                ),
                                boxShadow: isSelected
                                    ? [
                                        BoxShadow(
                                          color: swatch.color.withOpacity(0.6),
                                          blurRadius: 6,
                                        ),
                                      ]
                                    : null,
                              ),
                            ),
                          ),
                        );
                      }),
                      Container(
                        width: 1,
                        height: 20,
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        color: Colors.white12,
                      ),
                      // Printer Bed Size Selector
                      PopupMenuButton<PrinterBedPreset>(
                        tooltip: 'Yazıcı Tablası Boyutu Karşılaştır',
                        initialValue: _bedPreset,
                        onSelected: (p) => setState(() => _bedPreset = p),
                        itemBuilder: (_) => PrinterBedPreset.presets
                            .map(
                              (p) => PopupMenuItem(
                                value: p,
                                child: Text(
                                  p.name,
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                            )
                            .toList(),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: !_bedPreset.isAuto
                                ? const Color(0xFF0EA5E9).withOpacity(0.22)
                                : Colors.white.withOpacity(0.06),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: Colors.white.withOpacity(0.12),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.grid_on_rounded,
                                size: 14,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _bedPreset.name,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Colors.white,
                                ),
                              ),
                              const Icon(
                                Icons.arrow_drop_up_rounded,
                                size: 16,
                                color: Colors.white70,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _MiniHudButton(
                        icon: Icons.open_with_rounded,
                        label: 'Kaydır',
                        active: _panModeActive,
                        tooltip:
                            'Kaydırma (Pan) Modu — Sağ tık sürükleme ile de çalışır',
                        onTap: () =>
                            setState(() => _panModeActive = !_panModeActive),
                      ),
                      const SizedBox(width: 5),
                      _MiniHudButton(
                        icon: _autoRotate
                            ? Icons.pause_circle_outline_rounded
                            : Icons.threesixty_rounded,
                        label: _autoRotate ? 'Durdur' : '360°',
                        active: _autoRotate,
                        onTap: _toggleAutoRotate,
                      ),
                      const SizedBox(width: 5),
                      _MiniHudButton(
                        icon: Icons.center_focus_strong_rounded,
                        tooltip: 'Kamerayı Sıfırla (Çift dokunuş)',
                        onTap: () => _animateToPreset(
                          CameraViewPreset.iso.yaw,
                          CameraViewPreset.iso.pitch,
                          targetZoom: 1.0,
                          targetPan: Offset.zero,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.18),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withOpacity(0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _MiniHudButton extends StatelessWidget {
  const _MiniHudButton({
    this.icon,
    this.label,
    this.tooltip,
    this.active = false,
    required this.onTap,
  });

  final IconData? icon;
  final String? label;
  final String? tooltip;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: active
          ? const Color(0xFF10B981).withOpacity(0.30)
          : Colors.white.withOpacity(0.06),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: active
                  ? const Color(0xFF10B981).withOpacity(0.75)
                  : Colors.white.withOpacity(0.10),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) Icon(icon, size: 14, color: Colors.white),
              if (icon != null && label != null) const SizedBox(width: 4),
              if (label != null)
                Text(
                  label!,
                  style: const TextStyle(
                    fontSize: 11.2,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    if (tooltip != null) {
      return Tooltip(message: tooltip!, child: button);
    }
    return button;
  }
}

class _FaceSortItem {
  const _FaceSortItem({
    required this.p1x,
    required this.p1y,
    required this.p2x,
    required this.p2y,
    required this.p3x,
    required this.p3y,
    required this.depth,
    required this.argbColor,
    required this.nearSliceCap,
  });

  final double p1x;
  final double p1y;
  final double p2x;
  final double p2y;
  final double p3x;
  final double p3y;
  final double depth;
  final int argbColor;
  final bool nearSliceCap;
}

class _StudioMeshPainter extends CustomPainter {
  _StudioMeshPainter({
    required this.mesh,
    required this.yaw,
    required this.pitch,
    required this.zoom,
    required this.panOffset,
    required this.renderMode,
    required this.swatch,
    required this.bedPreset,
    required this.orthographic,
    required this.showDimensions,
    required this.sliceFraction,
    required this.compact,
  });

  final StlMesh mesh;
  final double yaw;
  final double pitch;
  final double zoom;
  final Offset panOffset;
  final MeshRenderMode renderMode;
  final FilamentSwatch swatch;
  final PrinterBedPreset bedPreset;
  final bool orthographic;
  final bool showDimensions;
  final double sliceFraction;
  final bool compact;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || mesh.triangles.isEmpty) return;

    final partMaxDim = math.max(1.0, mesh.maxDimensionMm);
    final sceneSpanMm = bedPreset.isAuto
        ? partMaxDim * 1.45
        : math.max(partMaxDim * 1.15, math.max(bedPreset.widthMm, bedPreset.depthMm) * 1.08);

    final baseScale =
        (math.min(size.width, size.height) * (compact ? 0.76 : 0.68) * zoom) /
            sceneSpanMm;
    final center = mesh.center;
    final screenCenter = Offset(
      size.width * (compact ? 0.50 : 0.48) + panOffset.dx,
      size.height * (compact ? 0.55 : 0.52) + panOffset.dy,
    );

    final cosYaw = math.cos(yaw);
    final sinYaw = math.sin(yaw);
    final cosPitch = math.cos(pitch);
    final sinPitch = math.sin(pitch);

    final fovDist = sceneSpanMm * 3.1;

    vm.Vector3 toCamera(double wx, double wy, double wz) {
      final x = wx - center.x;
      final y = wy - center.y;
      final z = wz - center.z;

      final rx = x * cosYaw - y * sinYaw;
      final ry = x * sinYaw + y * cosYaw;

      final py = ry * cosPitch - z * sinPitch;
      final pz = ry * sinPitch + z * cosPitch;
      return vm.Vector3(rx, py, pz);
    }

    Offset project(vm.Vector3 cam) {
      final persp = orthographic
          ? 1.0
          : (fovDist / math.max(sceneSpanMm * 0.45, fovDist + cam.y));
      return Offset(
        screenCenter.dx + cam.x * baseScale * persp,
        screenCenter.dy - cam.z * baseScale * persp,
      );
    }

    final zFloor = mesh.minBounds.z;
    final plateHalfX =
        bedPreset.isAuto ? math.max(partMaxDim * 0.72, 20.0) : bedPreset.widthMm / 2.0;
    final plateHalfY =
        bedPreset.isAuto ? math.max(partMaxDim * 0.72, 20.0) : bedPreset.depthMm / 2.0;

    // 1. Draw Textured PEI Build Plate + Grid + Origin RGB Axes + Footprint Shadow
    _drawBuildPlate(
      canvas: canvas,
      center: center,
      zFloor: zFloor,
      plateHalfX: plateHalfX,
      plateHalfY: plateHalfY,
      toCamera: toCamera,
      project: project,
    );

    // 2. Project, Shade, Z-Clip, and Sort Mesh Triangles
    final totalTris = mesh.triangles.length;
    final maxInteractiveTris = compact ? 3500 : 28000;
    final stride = totalTris > maxInteractiveTris
        ? (totalTris / maxInteractiveTris).ceil()
        : 1;

    final zCutWorld = sliceFraction >= 0.999
        ? double.infinity
        : mesh.minBounds.z + mesh.heightMm * sliceFraction;
    final sliceBandMm = math.max(0.35, mesh.heightMm * 0.018);
    final floorOverhangThreshold = zFloor + 0.35;

    // Studio 3-point lighting in camera space (camera looks toward +Y, +X right, +Z up)
    final keyLight = vm.Vector3(-0.42, -0.68, 0.60)..normalize();
    final fillLight = vm.Vector3(0.65, -0.35, 0.25)..normalize();
    final viewVec = vm.Vector3(0.0, -1.0, 0.0);
    final halfVec = (keyLight + viewVec)..normalize();

    final baseR = swatch.color.red;
    final baseG = swatch.color.green;
    final baseB = swatch.color.blue;

    final sortedFaces = <_FaceSortItem>[];

    for (var i = 0; i < totalTris; i += stride) {
      final tri = mesh.triangles[i];

      // Z-Layer Cross-Section Clipping
      final minTriZ = math.min(tri.v1.z, math.min(tri.v2.z, tri.v3.z));
      if (minTriZ > zCutWorld) continue;
      final maxTriZ = math.max(tri.v1.z, math.max(tri.v2.z, tri.v3.z));
      final nearSliceCap =
          sliceFraction < 0.999 && maxTriZ >= (zCutWorld - sliceBandMm);

      final c1 = toCamera(tri.v1.x, tri.v1.y, tri.v1.z);
      final c2 = toCamera(tri.v2.x, tri.v2.y, tri.v2.z);
      final c3 = toCamera(tri.v3.x, tri.v3.y, tri.v3.z);

      final s1 = project(c1);
      final s2 = project(c2);
      final s3 = project(c3);

      // Screen-space signed area for backface detection
      final cross2d =
          (s2.dx - s1.dx) * (s3.dy - s1.dy) - (s2.dy - s1.dy) * (s3.dx - s1.dx);
      final isBackFace = cross2d > 0;

      // In solid modes without slicing, cull pure backfaces ONLY if mesh is large for extra speed,
      // otherwise shade interior backfaces darker (crucial when Z-slicing reveals hollow interior!)
      if (isBackFace &&
          totalTris > 9000 &&
          sliceFraction >= 0.999 &&
          renderMode != MeshRenderMode.xray &&
          renderMode != MeshRenderMode.wireframe) {
        continue;
      }

      // Rotate normal into camera space
      final nx = tri.normal.x * cosYaw - tri.normal.y * sinYaw;
      final ny = tri.normal.x * sinYaw + tri.normal.y * cosYaw;
      final vny = ny * cosPitch - tri.normal.z * sinPitch;
      final vnz = ny * sinPitch + tri.normal.z * cosPitch;
      var vn = vm.Vector3(nx, vny, vnz);
      final len2 = vn.length2;
      if (len2 > 1e-9) {
        vn.scale(1.0 / math.sqrt(len2));
      }
      if (isBackFace) {
        vn = -vn;
      }

      final nDotKey = math.max(0.0, vn.dot(keyLight));
      final nDotFill = math.max(0.0, vn.dot(fillLight));
      final rim = math.pow(1.0 - math.min(1.0, vn.y.abs()), 2.4) * 0.18;
      final specAngle = math.max(0.0, vn.dot(halfVec));
      final specular = renderMode == MeshRenderMode.overhang
          ? 0.08 * math.pow(specAngle, 16.0)
          : swatch.specularStrength * math.pow(specAngle, swatch.shininess);

      final diffuseFactor = 0.22 + nDotKey * 0.64 + nDotFill * 0.20 + rim;

      int r = baseR;
      int g = baseG;
      int b = baseB;
      int alpha = 255;

      if (nearSliceCap && renderMode != MeshRenderMode.wireframe) {
        // Highlight active Z-slice cross-section rim in bright cyan/emerald
        r = 6;
        g = 214;
        b = 210;
      } else if (renderMode == MeshRenderMode.overhang) {
        final avgZ = (tri.v1.z + tri.v2.z + tri.v3.z) / 3.0;
        if (avgZ > floorOverhangThreshold && tri.normal.z < -0.50) {
          if (tri.normal.z < -0.76) {
            // > 50 deg critical overhang -> Red
            r = 239;
            g = 68;
            b = 68;
          } else {
            // 30-50 deg moderate overhang -> Amber
            r = 245;
            g = 158;
            b = 11;
          }
        } else {
          // Safe printable angle -> Slate Emerald
          r = 34;
          g = 197;
          b = 94;
        }
      } else if (isBackFace && sliceFraction < 0.999) {
        // Interior cavity wall tint when Z-sliced
        r = (baseR * 0.62).round();
        g = (baseG * 0.62).round();
        b = (baseB * 0.72).round();
      }

      if (renderMode == MeshRenderMode.xray) {
        alpha = 96;
      }

      final litR = (r * diffuseFactor + 255.0 * specular).round().clamp(0, 255);
      final litG = (g * diffuseFactor + 255.0 * specular).round().clamp(0, 255);
      final litB = (b * diffuseFactor + 255.0 * specular).round().clamp(0, 255);

      final packedArgb =
          (alpha << 24) | (litR << 16) | (litG << 8) | litB;

      sortedFaces.add(
        _FaceSortItem(
          p1x: s1.dx,
          p1y: s1.dy,
          p2x: s2.dx,
          p2y: s2.dy,
          p3x: s3.dx,
          p3y: s3.dy,
          depth: (c1.y + c2.y + c3.y) * 0.333333,
          argbColor: packedArgb,
          nearSliceCap: nearSliceCap,
        ),
      );
    }

    // Painter's algorithm (back-to-front)
    sortedFaces.sort((a, b) => b.depth.compareTo(a.depth));

    final faceCount = sortedFaces.length;
    if (faceCount > 0 && renderMode != MeshRenderMode.wireframe) {
      final positions = Float32List(faceCount * 6);
      final colors = Int32List(faceCount * 3);

      var pIdx = 0;
      var cIdx = 0;
      for (var i = 0; i < faceCount; i++) {
        final f = sortedFaces[i];
        positions[pIdx++] = f.p1x;
        positions[pIdx++] = f.p1y;
        positions[pIdx++] = f.p2x;
        positions[pIdx++] = f.p2y;
        positions[pIdx++] = f.p3x;
        positions[pIdx++] = f.p3y;

        colors[cIdx++] = f.argbColor;
        colors[cIdx++] = f.argbColor;
        colors[cIdx++] = f.argbColor;
      }

      final vertices = ui.Vertices.raw(
        ui.VertexMode.triangles,
        positions,
        colors: colors,
      );
      final batchPaint = Paint()..isAntiAlias = true;
      canvas.drawVertices(vertices, BlendMode.dst, batchPaint);
    }

    // 3. GPU Batch Edges for Wireframe or CAD Edges Mode
    if (faceCount > 0 &&
        (renderMode == MeshRenderMode.wireframe ||
            renderMode == MeshRenderMode.cadEdges)) {
      final edgeStep = faceCount > 6000 ? (faceCount ~/ 4500) : 1;
      final drawnEdgesCount = (faceCount / edgeStep).ceil();
      final lineCoords = Float32List(drawnEdgesCount * 12);
      var lIdx = 0;
      for (var i = 0; i < faceCount; i += edgeStep) {
        final f = sortedFaces[i];
        if (lIdx + 12 > lineCoords.length) break;
        lineCoords[lIdx++] = f.p1x;
        lineCoords[lIdx++] = f.p1y;
        lineCoords[lIdx++] = f.p2x;
        lineCoords[lIdx++] = f.p2y;

        lineCoords[lIdx++] = f.p2x;
        lineCoords[lIdx++] = f.p2y;
        lineCoords[lIdx++] = f.p3x;
        lineCoords[lIdx++] = f.p3y;

        lineCoords[lIdx++] = f.p3x;
        lineCoords[lIdx++] = f.p3y;
        lineCoords[lIdx++] = f.p1x;
        lineCoords[lIdx++] = f.p1y;
      }

      final edgePaint = Paint()
        ..color = renderMode == MeshRenderMode.wireframe
            ? swatch.color.withOpacity(0.88)
            : Colors.black.withOpacity(0.32)
        ..strokeWidth = renderMode == MeshRenderMode.wireframe ? 1.0 : 0.65;

      canvas.drawRawPoints(
        ui.PointMode.lines,
        Float32List.sublistView(lineCoords, 0, lIdx),
        edgePaint,
      );
    }

    // 4. Draw Z-Slice Laser Plane Indicator when actively slicing
    if (!compact && sliceFraction < 0.999) {
      final cutPlanePaint = Paint()
        ..color = const Color(0xFF06B6D4).withOpacity(0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      final minB = mesh.minBounds;
      final maxB = mesh.maxBounds;
      final pad = partMaxDim * 0.08;
      final pA = project(toCamera(minB.x - pad, minB.y - pad, zCutWorld));
      final pB = project(toCamera(maxB.x + pad, minB.y - pad, zCutWorld));
      final pC = project(toCamera(maxB.x + pad, maxB.y + pad, zCutWorld));
      final pD = project(toCamera(minB.x - pad, maxB.y + pad, zCutWorld));

      final planePath = Path()
        ..moveTo(pA.dx, pA.dy)
        ..lineTo(pB.dx, pB.dy)
        ..lineTo(pC.dx, pC.dy)
        ..lineTo(pD.dx, pD.dy)
        ..close();
      canvas.drawPath(
        planePath,
        Paint()..color = const Color(0xFF06B6D4).withOpacity(0.07),
      );
      canvas.drawPath(planePath, cutPlanePaint);
    }

    // 5. Draw 3D CAD Bounding Box & Dimension Labels (X, Y, Z mm)
    if (!compact && showDimensions) {
      _drawBoundingDimensions(
        canvas: canvas,
        toCamera: toCamera,
        project: project,
      );
    }
  }

  void _drawBuildPlate({
    required Canvas canvas,
    required vm.Vector3 center,
    required double zFloor,
    required double plateHalfX,
    required double plateHalfY,
    required vm.Vector3 Function(double, double, double) toCamera,
    required Offset Function(vm.Vector3) project,
  }) {
    final cx = center.x;
    final cy = center.y;

    final cornerBL = project(toCamera(cx - plateHalfX, cy - plateHalfY, zFloor));
    final cornerBR = project(toCamera(cx + plateHalfX, cy - plateHalfY, zFloor));
    final cornerTR = project(toCamera(cx + plateHalfX, cy + plateHalfY, zFloor));
    final cornerTL = project(toCamera(cx - plateHalfX, cy + plateHalfY, zFloor));

    final exceeds = !bedPreset.isAuto &&
        (mesh.widthMm > bedPreset.widthMm + 0.05 ||
            mesh.depthMm > bedPreset.depthMm + 0.05 ||
            mesh.heightMm > bedPreset.heightMm + 0.05);

    // Textured PEI Dark Plate Surface
    final platePath = Path()
      ..moveTo(cornerBL.dx, cornerBL.dy)
      ..lineTo(cornerBR.dx, cornerBR.dy)
      ..lineTo(cornerTR.dx, cornerTR.dy)
      ..lineTo(cornerTL.dx, cornerTL.dy)
      ..close();

    canvas.drawPath(
      platePath,
      Paint()..color = const Color(0xFF151F32).withOpacity(0.72),
    );

    // Subtle soft ambient shadow directly under the STL bounding footprint
    final sBL = project(toCamera(mesh.minBounds.x, mesh.minBounds.y, zFloor));
    final sBR = project(toCamera(mesh.maxBounds.x, mesh.minBounds.y, zFloor));
    final sTR = project(toCamera(mesh.maxBounds.x, mesh.maxBounds.y, zFloor));
    final sTL = project(toCamera(mesh.minBounds.x, mesh.maxBounds.y, zFloor));
    final shadowPath = Path()
      ..moveTo(sBL.dx, sBL.dy)
      ..lineTo(sBR.dx, sBR.dy)
      ..lineTo(sTR.dx, sTR.dy)
      ..lineTo(sTL.dx, sTL.dy)
      ..close();
    canvas.drawPath(
      shadowPath,
      Paint()
        ..color = Colors.black.withOpacity(0.42)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );

    // Minor (10mm) & Major (50mm) Slicer Grid Lines
    final stepMm = (plateHalfX * 2) > 120 ? 20.0 : 10.0;
    final minorPaint = Paint()
      ..color = Colors.white.withOpacity(0.06)
      ..strokeWidth = 0.8;
    final majorPaint = Paint()
      ..color = Colors.white.withOpacity(0.14)
      ..strokeWidth = 1.1;

    for (double dx = -plateHalfX; dx <= plateHalfX + 0.01; dx += stepMm) {
      final isMajor = (dx.round() % 50 == 0);
      final p1 = project(toCamera(cx + dx, cy - plateHalfY, zFloor));
      final p2 = project(toCamera(cx + dx, cy + plateHalfY, zFloor));
      canvas.drawLine(p1, p2, isMajor ? majorPaint : minorPaint);
    }
    for (double dy = -plateHalfY; dy <= plateHalfY + 0.01; dy += stepMm) {
      final isMajor = (dy.round() % 50 == 0);
      final p1 = project(toCamera(cx - plateHalfX, cy + dy, zFloor));
      final p2 = project(toCamera(cx + plateHalfX, cy + dy, zFloor));
      canvas.drawLine(p1, p2, isMajor ? majorPaint : minorPaint);
    }

    // Plate Outer Border
    canvas.drawPath(
      platePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = exceeds ? 2.0 : 1.4
        ..color = exceeds
            ? const Color(0xFFEF4444).withOpacity(0.85)
            : const Color(0xFF38BDF8).withOpacity(0.32),
    );

    // Origin RGB Gizmo Axes at front-left plate corner (X=Red, Y=Green, Z=Blue)
    if (!compact) {
      final axisLen = math.min(plateHalfX, plateHalfY) * 0.28;
      final ox = cx - plateHalfX;
      final oy = cy - plateHalfY;
      final originPt = project(toCamera(ox, oy, zFloor));
      final xAxisPt = project(toCamera(ox + axisLen, oy, zFloor));
      final yAxisPt = project(toCamera(ox, oy + axisLen, zFloor));
      final zAxisPt = project(toCamera(ox, oy, zFloor + axisLen));

      canvas.drawLine(
        originPt,
        xAxisPt,
        Paint()
          ..color = const Color(0xFFEF4444)
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        originPt,
        yAxisPt,
        Paint()
          ..color = const Color(0xFF22C55E)
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        originPt,
        zAxisPt,
        Paint()
          ..color = const Color(0xFF3B82F6)
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _drawBoundingDimensions({
    required Canvas canvas,
    required vm.Vector3 Function(double, double, double) toCamera,
    required Offset Function(vm.Vector3) project,
  }) {
    final minB = mesh.minBounds;
    final maxB = mesh.maxBounds;

    final boxPaint = Paint()
      ..color = Colors.white.withOpacity(0.22)
      ..strokeWidth = 0.9
      ..style = PaintingStyle.stroke;

    final p000 = project(toCamera(minB.x, minB.y, minB.z));
    final p100 = project(toCamera(maxB.x, minB.y, minB.z));
    final p110 = project(toCamera(maxB.x, maxB.y, minB.z));
    final p010 = project(toCamera(minB.x, maxB.y, minB.z));

    final p001 = project(toCamera(minB.x, minB.y, maxB.z));
    final p101 = project(toCamera(maxB.x, minB.y, maxB.z));
    final p111 = project(toCamera(maxB.x, maxB.y, maxB.z));
    final p011 = project(toCamera(minB.x, maxB.y, maxB.z));

    // Wireframe bounding cage
    for (final pair in [
      (p000, p100),
      (p100, p110),
      (p110, p010),
      (p010, p000),
      (p001, p101),
      (p101, p111),
      (p111, p011),
      (p011, p001),
      (p000, p001),
      (p100, p101),
      (p110, p111),
      (p010, p011),
    ]) {
      canvas.drawLine(pair.$1, pair.$2, boxPaint);
    }

    // Floating X, Y, Z millimeter tags
    _drawLabelBadge(
      canvas,
      Offset((p000.dx + p100.dx) / 2, (p000.dy + p100.dy) / 2 + 10),
      'X: ${mesh.widthMm.toStringAsFixed(1)} mm',
      const Color(0xFFF87171),
    );
    _drawLabelBadge(
      canvas,
      Offset((p100.dx + p110.dx) / 2 + 12, (p100.dy + p110.dy) / 2),
      'Y: ${mesh.depthMm.toStringAsFixed(1)} mm',
      const Color(0xFF4ADE80),
    );
    _drawLabelBadge(
      canvas,
      Offset((p100.dx + p101.dx) / 2 + 14, (p100.dy + p101.dy) / 2),
      'Z: ${mesh.heightMm.toStringAsFixed(1)} mm',
      const Color(0xFF60A5FA),
    );
  }

  void _drawLabelBadge(
    Canvas canvas,
    Offset centerPos,
    String text,
    Color textColor,
  ) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: textColor,
          fontSize: 10.5,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final rect = Rect.fromCenter(
      center: centerPos,
      width: tp.width + 10,
      height: tp.height + 5,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(5)),
      Paint()..color = const Color(0xFF090E1A).withOpacity(0.82),
    );
    tp.paint(
      canvas,
      Offset(centerPos.dx - tp.width / 2, centerPos.dy - tp.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _StudioMeshPainter oldDelegate) {
    return oldDelegate.mesh != mesh ||
        oldDelegate.yaw != yaw ||
        oldDelegate.pitch != pitch ||
        oldDelegate.zoom != zoom ||
        oldDelegate.panOffset != panOffset ||
        oldDelegate.renderMode != renderMode ||
        oldDelegate.swatch != swatch ||
        oldDelegate.bedPreset != bedPreset ||
        oldDelegate.orthographic != orthographic ||
        oldDelegate.showDimensions != showDimensions ||
        oldDelegate.sliceFraction != sliceFraction ||
        oldDelegate.compact != compact;
  }
}
