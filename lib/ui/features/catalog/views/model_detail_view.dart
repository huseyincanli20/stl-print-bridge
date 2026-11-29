import 'package:flutter/material.dart';

import 'package:stl_print_bridge/domain/models/slicer_target.dart';
import 'package:stl_print_bridge/domain/models/stl_mesh.dart';
import 'package:stl_print_bridge/domain/models/stl_model_entry.dart';
import 'package:stl_print_bridge/ui/features/viewer_3d/stl_mesh_viewer.dart';

class ModelDetailView extends StatelessWidget {
  const ModelDetailView({
    super.key,
    required this.entry,
    required this.meshFuture,
    required this.onOpenSendSheet,
    required this.onToggleSave,
    required this.onTogglePublic,
    required this.onLike,
  });

  final StlModelEntry entry;
  final Future<StlMesh> meshFuture;
  final void Function([SlicerTarget? initialTarget]) onOpenSendSheet;
  final VoidCallback onToggleSave;
  final VoidCallback onTogglePublic;
  final VoidCallback onLike;

  @override
  Widget build(BuildContext context) {
    final quickTargets = SlicerTarget.presets.take(5).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(entry.title),
        actions: [
          FutureBuilder<StlMesh>(
            future: meshFuture,
            builder: (context, snap) {
              if (!snap.hasData) return const SizedBox.shrink();
              return IconButton(
                tooltip: 'Tam Ekran 3D Slicer Stüdyosunda Aç',
                onPressed: () => StlMeshViewer.openFullscreenStudio(
                  context,
                  mesh: snap.data!,
                  title: entry.title,
                ),
                icon: const Icon(
                  Icons.fullscreen_rounded,
                  color: Color(0xFF38BDF8),
                ),
              );
            },
          ),
          IconButton(
            tooltip: entry.isSavedToLibrary
                ? 'Kütüphanemden Çıkar'
                : 'Kişisel Kütüphaneme Kaydet',
            onPressed: onToggleSave,
            icon: Icon(
              entry.isSavedToLibrary
                  ? Icons.bookmark_added_rounded
                  : Icons.bookmark_add_outlined,
              color: entry.isSavedToLibrary ? const Color(0xFF10B981) : null,
            ),
          ),
          if (entry.isOwnedByUser)
            IconButton(
              tooltip: entry.isPublic
                  ? 'Gizliye Al (Sadece Kütüphanem)'
                  : 'Toplulukta Paylaş',
              onPressed: onTogglePublic,
              icon: Icon(
                entry.isPublic ? Icons.public_rounded : Icons.lock_outline,
                color: entry.isPublic ? const Color(0xFF06B6D4) : Colors.amber,
              ),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: FutureBuilder<StlMesh>(
            future: meshFuture,
            builder: (context, snapshot) {
              final loadedMesh = snapshot.data;

              return ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  SizedBox(
                    height: 460,
                    child: snapshot.connectionState == ConnectionState.waiting
                        ? const Center(child: CircularProgressIndicator())
                        : (snapshot.hasError || loadedMesh == null)
                            ? Center(
                                child: Text(
                                  '3B Önizleme yüklenemedi: ${snapshot.error}',
                                ),
                              )
                            : StlMeshViewer(
                                mesh: loadedMesh,
                                modelTitle: entry.title,
                              ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Chip(
                        avatar: const Icon(Icons.category_outlined, size: 16),
                        label: Text(entry.category.label),
                      ),
                      Chip(
                        avatar: const Icon(Icons.science_outlined, size: 16),
                        label: Text('Filament: ${entry.recommendedMaterial}'),
                      ),
                      Chip(
                        avatar: const Icon(Icons.straighten_rounded, size: 16),
                        label: Text(entry.dimensionsText),
                      ),
                      Chip(
                        avatar: const Icon(Icons.scale_outlined, size: 16),
                        label: Text(
                          '~${entry.estimatedGrams.toStringAsFixed(1)} g (${entry.volumeCm3.toStringAsFixed(1)} cm³)',
                        ),
                      ),
                      if (loadedMesh != null) ...[
                        Chip(
                          avatar: const Icon(Icons.layers_outlined, size: 16),
                          label: Text(
                            '~${loadedMesh.estimatedLayerCount} katman (0.2mm) • ${loadedMesh.formattedPrintTime}',
                          ),
                        ),
                        Chip(
                          avatar: Icon(
                            loadedMesh.needsSupport
                                ? Icons.warning_amber_rounded
                                : Icons.verified_rounded,
                            size: 16,
                            color: loadedMesh.needsSupport
                                ? Colors.amber
                                : const Color(0xFF10B981),
                          ),
                          label: Text(
                            loadedMesh.needsSupport
                                ? 'Destek Önerilir (%${(loadedMesh.overhangRatio * 100).toStringAsFixed(0)} sarkma)'
                                : 'Desteksiz Basılabilir',
                          ),
                        ),
                      ],
                      Chip(
                        avatar: const Icon(
                          Icons.change_history_rounded,
                          size: 16,
                        ),
                        label: Text(
                          '${entry.triangleCount} üçgen • ${entry.fileSizeText}',
                        ),
                      ),
                      ActionChip(
                        avatar: const Icon(
                          Icons.favorite_rounded,
                          size: 16,
                          color: Colors.pinkAccent,
                        ),
                        label: Text('${entry.likesCount} Beğeni'),
                        onPressed: onLike,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                radius: 16,
                                backgroundColor:
                                    const Color(0xFF10B981).withOpacity(0.2),
                                child: const Icon(
                                  Icons.person_outline_rounded,
                                  size: 18,
                                  color: Color(0xFF10B981),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Tasarımcı: ${entry.author}  •  Dosya: ${entry.fileName}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: entry.isPublic
                                      ? const Color(0xFF10B981).withOpacity(0.16)
                                      : Colors.amber.withOpacity(0.16),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  entry.isPublic
                                      ? 'Toplulukta Açık'
                                      : 'Özel Arşiv',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: entry.isPublic
                                        ? const Color(0xFF34D399)
                                        : Colors.amber,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(
                            entry.description.isEmpty
                                ? 'Bu 3B STL modeli tüm FDM/FFF yazıcı dilimleyicileriyle uyumludur.'
                                : entry.description,
                            style: const TextStyle(
                              fontSize: 14.5,
                              height: 1.45,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(
                                Icons.rocket_launch_rounded,
                                color: Color(0xFF10B981),
                              ),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Doğrudan Yazıcı veya Slicer Uygulamasına Gönder',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Tek dokunuşla STL veya otomatik dönüştürülmüş .3MF paketini seçtiğiniz ekosisteme aktarın:',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.white60,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: quickTargets.map((target) {
                              return OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: BorderSide(
                                    color: target.accentColor.withOpacity(0.65),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                ),
                                onPressed: () => onOpenSendSheet(target),
                                icon: Icon(
                                  target.icon,
                                  size: 18,
                                  color: target.accentColor,
                                ),
                                label: Text(target.name),
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 14),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 14,
                                ),
                              ),
                              onPressed: () => onOpenSendSheet(),
                              icon: const Icon(Icons.send_to_mobile_rounded),
                              label: const Text(
                                'Tüm Gönderim Seçeneklerini Aç (Bambu, Creality, Flash Studio, Orca...)',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
