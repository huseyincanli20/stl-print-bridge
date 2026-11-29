import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:stl_print_bridge/data/services/slicer_bridge_service.dart';
import 'package:stl_print_bridge/domain/models/slicer_target.dart';
import 'package:stl_print_bridge/domain/models/stl_model_entry.dart';
import 'package:stl_print_bridge/ui/features/catalog/view_models/catalog_view_model.dart';

class SendToSlicerSheet extends StatefulWidget {
  const SendToSlicerSheet({
    super.key,
    required this.entry,
    required this.viewModel,
    this.initialTarget,
  });

  final StlModelEntry entry;
  final CatalogViewModel viewModel;
  final SlicerTarget? initialTarget;

  @override
  State<SendToSlicerSheet> createState() => _SendToSlicerSheetState();
}

class _SendToSlicerSheetState extends State<SendToSlicerSheet> {
  late SlicerTarget _selectedTarget;
  late ExportContainerFormat _format;
  final _pcIpCtrl = TextEditingController(text: '192.168.1.52');
  bool _busy = false;
  BridgeDispatchResult? _lastResult;

  bool get _isMobileNative =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  @override
  void initState() {
    super.initState();
    _selectedTarget = widget.initialTarget ??
        (kIsWeb
            ? SlicerTarget.presets[1] // Bambu Studio on Web
            : SlicerTarget.presets[2]); // Creality Cloud (native mobile slicer) default on Mobile!
    _format = _defaultFormatFor(_selectedTarget);
    if (_isMobileNative) {
      widget.viewModel.bridgeService.getSavedPcLanIp().then((savedIp) {
        if (mounted) {
          _pcIpCtrl.text = savedIp;
        }
      });
    }
  }

  @override
  void dispose() {
    _pcIpCtrl.dispose();
    super.dispose();
  }

  ExportContainerFormat _defaultFormatFor(SlicerTarget target) {
    // On mobile, .STL (`public.standard-tesselated-geometry-format`) has universal Open-In support in Creality Cloud & CAD apps
    if (_isMobileNative && target.id == 'creality_cloud') {
      return ExportContainerFormat.stl;
    }
    return target.prefersThreeMf
        ? ExportContainerFormat.threemf
        : ExportContainerFormat.stl;
  }

  void _selectTarget(SlicerTarget target) {
    setState(() {
      _selectedTarget = target;
      _format = _defaultFormatFor(target);
      _lastResult = null;
    });
  }

  Future<void> _handleProtocolLaunch() async {
    setState(() {
      _busy = true;
      _lastResult = null;
    });

    try {
      final bytes = await widget.viewModel.loadStlBytes(widget.entry);
      final mesh = await widget.viewModel.loadMesh(widget.entry);
      final result = await widget.viewModel.bridgeService.launchDirectProtocol(
        target: _selectedTarget,
        entry: widget.entry,
        format: _format,
        rawStlBytes: bytes,
        mesh: mesh,
      );
      if (result.isSuccess) {
        await widget.viewModel.recordDispatch(widget.entry.id);
      }
      if (mounted) {
        setState(() {
          _busy = false;
          _lastResult = result;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _lastResult = BridgeDispatchResult(
            status: DispatchStatus.failed,
            message: 'Gönderim hatası: $e',
          );
        });
      }
    }
  }

  Future<void> _handleLaunchMobileApp() async {
    setState(() {
      _busy = true;
      _lastResult = null;
    });

    try {
      final bytes = await widget.viewModel.loadStlBytes(widget.entry);
      final mesh = await widget.viewModel.loadMesh(widget.entry);
      final result =
          await widget.viewModel.bridgeService.launchCompanionMobileApp(
        target: _selectedTarget,
        entry: widget.entry,
        rawStlBytes: bytes,
        mesh: mesh,
        format: _format,
      );
      if (result.isSuccess) {
        await widget.viewModel.recordDispatch(widget.entry.id);
      }
      if (mounted) {
        setState(() {
          _busy = false;
          _lastResult = result;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _lastResult = BridgeDispatchResult(
            status: DispatchStatus.failed,
            message: 'Uygulama başlatma hatası: $e',
          );
        });
      }
    }
  }

  Future<void> _handleWifiToPcSlicer() async {
    setState(() {
      _busy = true;
      _lastResult = null;
    });

    try {
      final bytes = await widget.viewModel.loadStlBytes(widget.entry);
      final mesh = await widget.viewModel.loadMesh(widget.entry);
      final result =
          await widget.viewModel.bridgeService.sendOverWifiToPcSlicer(
        pcLanIp: _pcIpCtrl.text,
        target: _selectedTarget,
        entry: widget.entry,
        rawStlBytes: bytes,
        mesh: mesh,
        format: _format,
      );
      if (result.isSuccess) {
        await widget.viewModel.recordDispatch(widget.entry.id);
      }
      if (mounted) {
        setState(() {
          _busy = false;
          _lastResult = result;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _lastResult = BridgeDispatchResult(
            status: DispatchStatus.failed,
            message: 'Wi-Fi aktarım hatası: $e',
          );
        });
      }
    }
  }

  Future<void> _handleMakerWorldUpload() async {
    setState(() {
      _busy = true;
      _lastResult = null;
    });

    try {
      final bytes = await widget.viewModel.loadStlBytes(widget.entry);
      final result = await widget.viewModel.bridgeService
          .openMakerWorldCloudSlicerUpload(
        entry: widget.entry,
        rawStlBytes: bytes,
      );
      await widget.viewModel.recordDispatch(widget.entry.id);
      if (mounted) {
        setState(() {
          _busy = false;
          _lastResult = result;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _lastResult = BridgeDispatchResult(
            status: DispatchStatus.failed,
            message: 'MakerWorld açılırken hata: $e',
          );
        });
      }
    }
  }

  Future<void> _handleOsShare() async {
    setState(() {
      _busy = true;
      _lastResult = null;
    });

    try {
      final bytes = await widget.viewModel.loadStlBytes(widget.entry);
      final mesh = await widget.viewModel.loadMesh(widget.entry);
      final result =
          await widget.viewModel.bridgeService.shareFileToPrinterApp(
        target: _selectedTarget,
        entry: widget.entry,
        rawStlBytes: bytes,
        mesh: mesh,
        format: _format,
        preferDirectOpenIn: false,
      );
      if (result.isSuccess) {
        await widget.viewModel.recordDispatch(widget.entry.id);
      }
      if (mounted) {
        setState(() {
          _busy = false;
          _lastResult = result;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _lastResult = BridgeDispatchResult(
            status: DispatchStatus.failed,
            message: 'Model verisi hazırlanırken hata: $e',
          );
        });
      }
    }
  }

  Future<void> _handleDirectDownload() async {
    setState(() {
      _busy = true;
      _lastResult = null;
    });

    try {
      final bytes = await widget.viewModel.loadStlBytes(widget.entry);
      final mesh = await widget.viewModel.loadMesh(widget.entry);
      final result = await widget.viewModel.bridgeService.exportModelFile(
        entry: widget.entry,
        rawStlBytes: bytes,
        mesh: mesh,
        format: _format,
      );
      if (result.isSuccess) {
        await widget.viewModel.recordDispatch(widget.entry.id);
      }
      if (mounted) {
        setState(() {
          _busy = false;
          _lastResult = result;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _lastResult = BridgeDispatchResult(
            status: DispatchStatus.failed,
            message: 'İndirme hatası: $e',
          );
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final protocolPreview =
        widget.viewModel.bridgeService.buildTargetProtocolUri(
      target: _selectedTarget,
      entry: widget.entry,
      format: _format,
    );

    final isIosBambuOrFlash = _isMobileNative &&
        (_selectedTarget.id == 'bambu_handy' ||
            _selectedTarget.id == 'bambu_studio' ||
            _selectedTarget.id == 'flash_maker' ||
            _selectedTarget.id == 'flash_studio');

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 740),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Icon(
                      Icons.send_to_mobile_rounded,
                      color: _selectedTarget.accentColor,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Yazıcı / Slicer Uygulamasına Doğrudan Gönder',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            '${widget.entry.title} (${widget.entry.dimensionsText})',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: Colors.white60,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const Text(
                  '1. Hedef Yazıcı Ekosistemini Seçin:',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.white70,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: SlicerTarget.presets.map((target) {
                    final selected = target.id == _selectedTarget.id;
                    return ChoiceChip(
                      selected: selected,
                      selectedColor: target.accentColor.withOpacity(0.26),
                      side: BorderSide(
                        color: selected
                            ? target.accentColor
                            : Colors.white.withOpacity(0.12),
                      ),
                      avatar: Icon(
                        target.icon,
                        size: 17,
                        color: target.accentColor,
                      ),
                      label: Text(target.name),
                      onSelected: (_) => _selectTarget(target),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0B1120),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _selectedTarget.accentColor.withOpacity(0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: _selectedTarget.accentColor.withOpacity(0.18),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${_selectedTarget.vendor} • ${_selectedTarget.platformType.label}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: _selectedTarget.accentColor,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        isIosBambuOrFlash
                            ? 'Bambu Handy ve FlashMaker iOS uygulamaları telefondan ham .STL dilimlemez (telefonda doğrudan dilimleme için Creality Cloud seçebilir veya aşağıdaki Wi-Fi Köprüsü ile modeli tek dokunuşla bilgisayarınızdaki Bambu Studio / Flash Studio ekranında açabilirsiniz).'
                            : _selectedTarget.integrationSummary,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Colors.white70,
                          height: 1.4,
                        ),
                      ),
                      if (! _isMobileNative &&
                          _selectedTarget.supportsCustomScheme) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.04),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.link_rounded,
                                size: 16,
                                color: Colors.white54,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  protocolPreview,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11.5,
                                    color: Colors.white70,
                                  ),
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: 'Protokol Linkini Kopyala',
                                onPressed: () {
                                  Clipboard.setData(
                                    ClipboardData(text: protocolPreview),
                                  );
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Derin bağlantı protokolü panoya kopyalandı.',
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.copy_rounded, size: 16),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  '2. Gönderim Paket Formatı:',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.white70,
                  ),
                ),
                const SizedBox(height: 8),
                SegmentedButton<ExportContainerFormat>(
                  segments: ExportContainerFormat.values
                      .map(
                        (fmt) => ButtonSegment<ExportContainerFormat>(
                          value: fmt,
                          icon: Icon(
                            fmt == ExportContainerFormat.threemf
                                ? Icons.inventory_2_outlined
                                : Icons.polyline_rounded,
                          ),
                          label: Text(fmt.label),
                        ),
                      )
                      .toList(),
                  selected: {_format},
                  onSelectionChanged: (selection) {
                    setState(() {
                      _format = selection.first;
                      _lastResult = null;
                    });
                  },
                ),

                // Mobile-only Wi-Fi Direct to PC Bambu Studio / Flash Studio Bridge!
                if (_isMobileNative) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0B1120),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: const Color(0xFF38BDF8).withOpacity(0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            Icon(
                              Icons.wifi_rounded,
                              size: 18,
                              color: Color(0xFF38BDF8),
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Wi-Fi ile Bilgisayardaki Slicer\'da Aç (Bambu / Flash Studio)',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF38BDF8),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _pcIpCtrl,
                                keyboardType: TextInputType.url,
                                style: const TextStyle(fontSize: 13),
                                decoration: const InputDecoration(
                                  isDense: true,
                                  labelText: 'Bilgisayar Wi-Fi IP Adresi',
                                  hintText: '192.168.1.52',
                                  prefixIcon: Icon(Icons.computer_rounded, size: 18),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF38BDF8),
                                foregroundColor: Colors.black,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 12,
                                ),
                              ),
                              onPressed: _busy ? null : _handleWifiToPcSlicer,
                              icon: const Icon(Icons.cast_connected_rounded, size: 17),
                              label: const Text(
                                'PC\'de Aç',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],

                if (_lastResult != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _lastResult!.isSuccess
                          ? const Color(0xFF10B981).withOpacity(0.14)
                          : Colors.amber.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _lastResult!.isSuccess
                            ? const Color(0xFF10B981).withOpacity(0.5)
                            : Colors.amber.withOpacity(0.5),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          _lastResult!.isSuccess
                              ? Icons.check_circle_outline_rounded
                              : Icons.info_outline_rounded,
                          color: _lastResult!.isSuccess
                              ? const Color(0xFF34D399)
                              : Colors.amber,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _lastResult!.message,
                            style: const TextStyle(
                              fontSize: 12.8,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: _selectedTarget.accentColor,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 13,
                        ),
                      ),
                      onPressed: _busy ? null : _handleProtocolLaunch,
                      icon: const Icon(Icons.open_in_new_rounded),
                      label: Text(
                        _isMobileNative
                            ? (_selectedTarget.id == 'bambu_handy'
                                ? 'Bambu Handy / Studio\'ya Gönder'
                                : 'Uygulamayla Aç (${_selectedTarget.name})')
                            : '${_selectedTarget.name} İçinde Doğrudan Aç',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    if (_isMobileNative && _selectedTarget.id == 'bambu_handy')
                      FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 13,
                          ),
                        ),
                        onPressed: _busy ? null : _handleMakerWorldUpload,
                        icon: const Icon(Icons.cloud_upload_rounded),
                        label: const Text(
                          'MakerWorld Bulutta Dilimle (PC\'siz Baskı)',
                        ),
                      ),
                    if (_isMobileNative)
                      FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 13,
                          ),
                        ),
                        onPressed: _busy ? null : _handleLaunchMobileApp,
                        icon: const Icon(Icons.launch_rounded),
                        label: Text(
                          '${_selectedTarget.name} Uygulamasını Aç',
                        ),
                      ),
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 13,
                        ),
                      ),
                      onPressed: _busy ? null : _handleOsShare,
                      icon: const Icon(Icons.ios_share_rounded),
                      label: Text(
                        'Paylaş (.${_format.extension.toUpperCase()})',
                      ),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 13,
                        ),
                      ),
                      onPressed: _busy ? null : _handleDirectDownload,
                      icon: const Icon(Icons.download_rounded),
                      label: Text(
                        _isMobileNative
                            ? 'Dosyalar\'a Kaydet (.${_format.extension.toUpperCase()})'
                            : '.${_format.extension.toUpperCase()} Olarak İndir',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
