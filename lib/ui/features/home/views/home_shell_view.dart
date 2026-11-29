import 'package:flutter/material.dart';

import 'package:stl_print_bridge/domain/models/slicer_target.dart';
import 'package:stl_print_bridge/domain/models/stl_mesh.dart';
import 'package:stl_print_bridge/domain/models/stl_model_entry.dart';
import 'package:stl_print_bridge/ui/features/catalog/view_models/catalog_view_model.dart';
import 'package:stl_print_bridge/ui/features/catalog/views/model_detail_view.dart';
import 'package:stl_print_bridge/ui/features/cloud/views/cloud_settings_tab.dart';
import 'package:stl_print_bridge/ui/features/slicer_bridge/views/send_to_slicer_sheet.dart';
import 'package:stl_print_bridge/ui/features/upload/views/upload_stl_dialog.dart';
import 'package:stl_print_bridge/ui/features/viewer_3d/stl_mesh_viewer.dart';

class HomeShellView extends StatefulWidget {
  const HomeShellView({super.key, required this.viewModel});

  final CatalogViewModel viewModel;

  @override
  State<HomeShellView> createState() => _HomeShellViewState();
}

class _HomeShellViewState extends State<HomeShellView> {
  int _selectedTab = 0;
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openUploadDialog() async {
    final result = await showDialog<UploadStlResult>(
      context: context,
      builder: (_) => UploadStlDialog(
        onParsePreview: widget.viewModel.parsePreview,
      ),
    );

    if (result == null || !mounted) return;

    try {
      final created = await widget.viewModel.uploadNewStl(
        title: result.title,
        description: result.description,
        author: result.author,
        category: result.category,
        recommendedMaterial: result.recommendedMaterial,
        isPublic: result.isPublic,
        fileName: result.fileName,
        bytes: result.bytes,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '"${created.title}" yüklendi! Şimdi doğrudan yazıcı uygulamasına gönderebilirsiniz.',
          ),
          action: SnackBarAction(
            label: 'Gönder',
            onPressed: () => _openSendSheet(created),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Yükleme hatası: $e')),
      );
    }
  }

  void _openSendSheet(StlModelEntry entry, [SlicerTarget? initialTarget]) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF131C31),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => SendToSlicerSheet(
        entry: entry,
        viewModel: widget.viewModel,
        initialTarget: initialTarget,
      ),
    );
  }

  void _openModelDetail(StlModelEntry entry) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ListenableBuilder(
          listenable: widget.viewModel,
          builder: (context, _) {
            final current = widget.viewModel.findById(entry.id) ?? entry;
            return ModelDetailView(
              entry: current,
              meshFuture: widget.viewModel.loadMesh(current),
              onOpenSendSheet: ([target]) => _openSendSheet(current, target),
              onToggleSave: () =>
                  widget.viewModel.toggleSaveToLibrary(current.id),
              onTogglePublic: () =>
                  widget.viewModel.togglePublicShare(current.id),
              onLike: () => widget.viewModel.likeModel(current.id),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 820;

            final bodyContent = _buildTabContent(isWide: isWide);

            return Scaffold(
              appBar: AppBar(
                title: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withOpacity(0.18),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.precision_manufacturing_rounded,
                        color: Color(0xFF10B981),
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Flexible(
                      child: Text(
                        'STL Print Bridge',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                actions: [
                  FilledButton.icon(
                    onPressed: _openUploadDialog,
                    icon: const Icon(Icons.add_rounded, size: 19),
                    label: const Text('STL Ekle / Paylaş'),
                  ),
                  const SizedBox(width: 14),
                ],
              ),
              body: isWide
                  ? Row(
                      children: [
                        NavigationRail(
                          selectedIndex: _selectedTab,
                          onDestinationSelected: (idx) =>
                              setState(() => _selectedTab = idx),
                          labelType: NavigationRailLabelType.all,
                          backgroundColor: const Color(0xFF0B1120),
                          destinations: [
                            const NavigationRailDestination(
                              icon: Icon(Icons.explore_outlined),
                              selectedIcon: Icon(Icons.explore_rounded),
                              label: Text('Topluluk'),
                            ),
                            const NavigationRailDestination(
                              icon: Icon(Icons.folder_special_outlined),
                              selectedIcon: Icon(Icons.folder_special_rounded),
                              label: Text('Kütüphanem'),
                            ),
                            const NavigationRailDestination(
                              icon: Icon(Icons.hub_outlined),
                              selectedIcon: Icon(Icons.hub_rounded),
                              label: Text('Yazıcı Köprüsü'),
                            ),
                            NavigationRailDestination(
                              icon: Badge(
                                isLabelVisible:
                                    widget.viewModel.isCloudConnected,
                                backgroundColor: const Color(0xFF10B981),
                                child: const Icon(Icons.cloud_outlined),
                              ),
                              selectedIcon: const Icon(Icons.cloud_done_rounded),
                              label: const Text('Bulut & R2'),
                            ),
                          ],
                        ),
                        const VerticalDivider(width: 1, color: Colors.white12),
                        Expanded(child: bodyContent),
                      ],
                    )
                  : bodyContent,
              bottomNavigationBar: isWide
                  ? null
                  : NavigationBar(
                      selectedIndex: _selectedTab,
                      onDestinationSelected: (idx) =>
                          setState(() => _selectedTab = idx),
                      destinations: [
                        const NavigationDestination(
                          icon: Icon(Icons.explore_outlined),
                          selectedIcon: Icon(Icons.explore_rounded),
                          label: 'Topluluk',
                        ),
                        const NavigationDestination(
                          icon: Icon(Icons.folder_special_outlined),
                          selectedIcon: Icon(Icons.folder_special_rounded),
                          label: 'Kütüphanem',
                        ),
                        const NavigationDestination(
                          icon: Icon(Icons.hub_outlined),
                          selectedIcon: Icon(Icons.hub_rounded),
                          label: 'Yazıcı Köprüsü',
                        ),
                        NavigationDestination(
                          icon: Badge(
                            isLabelVisible: widget.viewModel.isCloudConnected,
                            backgroundColor: const Color(0xFF10B981),
                            child: const Icon(Icons.cloud_outlined),
                          ),
                          selectedIcon: const Icon(Icons.cloud_done_rounded),
                          label: 'Bulut & R2',
                        ),
                      ],
                    ),
            );
          },
        );
      },
    );
  }

  Widget _buildTabContent({required bool isWide}) {
    if (widget.viewModel.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_selectedTab == 2) {
      return const _BridgeIntegrationGuideTab();
    }

    if (_selectedTab == 3) {
      return CloudSettingsTab(viewModel: widget.viewModel);
    }

    final isPersonalTab = _selectedTab == 1;
    final items = isPersonalTab
        ? widget.viewModel.personalLibraryEntries
        : widget.viewModel.communityEntries;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1280),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isPersonalTab
                        ? 'Kişisel STL Arşivim ve Kaydedilenler'
                        : 'Topluluk STL Vitrini — Tek Tıkla Yazıcıya Gönder',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _searchCtrl,
                    onChanged: widget.viewModel.setSearchQuery,
                    decoration: InputDecoration(
                      hintText:
                          'Model adı, malzeme (PLA, PETG) veya tasarımcı ara...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: widget.viewModel.searchQuery.isNotEmpty
                          ? IconButton(
                              onPressed: () {
                                _searchCtrl.clear();
                                widget.viewModel.setSearchQuery('');
                              },
                              icon: const Icon(Icons.clear_rounded),
                            )
                          : null,
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: ModelCategory.values.map((cat) {
                        final selected =
                            widget.viewModel.selectedCategory == cat;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: FilterChip(
                            selected: selected,
                            label: Text(cat.label),
                            onSelected: (_) =>
                                widget.viewModel.setCategory(cat),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: items.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.view_in_ar_outlined,
                              size: 52,
                              color: Colors.white38,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              isPersonalTab
                                  ? 'Kütüphanenizde bu filtreye uygun STL modeli bulunmuyor.'
                                  : 'Aramanızla eşleşen topluluk modeli bulunamadı.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white60),
                            ),
                            const SizedBox(height: 14),
                            FilledButton.tonalIcon(
                              onPressed: _openUploadDialog,
                              icon: const Icon(Icons.upload_file_rounded),
                              label: const Text('İlk STL Dosyanı Yükle'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.all(16),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 380,
                        mainAxisExtent: 345,
                        crossAxisSpacing: 14,
                        mainAxisSpacing: 14,
                      ),
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final entry = items[index];
                        return _ModelCatalogCard(
                          entry: entry,
                          meshFuture: widget.viewModel.loadMesh(entry),
                          showOwnerControls: isPersonalTab && entry.isOwnedByUser,
                          onTapDetail: () => _openModelDetail(entry),
                          onTapSend: ([target]) => _openSendSheet(entry, target),
                          onToggleSave: () =>
                              widget.viewModel.toggleSaveToLibrary(entry.id),
                          onTogglePublic: () =>
                              widget.viewModel.togglePublicShare(entry.id),
                          onDelete: () =>
                              widget.viewModel.deleteModel(entry.id),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModelCatalogCard extends StatelessWidget {
  const _ModelCatalogCard({
    required this.entry,
    required this.meshFuture,
    required this.showOwnerControls,
    required this.onTapDetail,
    required this.onTapSend,
    required this.onToggleSave,
    required this.onTogglePublic,
    required this.onDelete,
  });

  final StlModelEntry entry;
  final Future<StlMesh> meshFuture;
  final bool showOwnerControls;
  final VoidCallback onTapDetail;
  final void Function([SlicerTarget? target]) onTapSend;
  final VoidCallback onToggleSave;
  final VoidCallback onTogglePublic;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTapDetail,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 150,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: IgnorePointer(
                        child: FutureBuilder<StlMesh>(
                          future: meshFuture,
                          builder: (context, snapshot) {
                            if (!snapshot.hasData) {
                              return Container(
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0B1120),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Center(
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              );
                            }
                            return StlMeshViewer(
                              mesh: snapshot.data!,
                              compact: true,
                            );
                          },
                        ),
                      ),
                    ),
                    Positioned(
                      left: 8,
                      top: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.65),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          entry.recommendedMaterial,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF34D399),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 6,
                      top: 6,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (showOwnerControls) ...[
                            IconButton.filledTonal(
                              visualDensity: VisualDensity.compact,
                              tooltip: entry.isPublic
                                  ? 'Toplulukta Açık (Gizlemek için dokun)'
                                  : 'Gizli (Toplulukta paylaşmak için dokun)',
                              onPressed: onTogglePublic,
                              icon: Icon(
                                entry.isPublic
                                    ? Icons.public_rounded
                                    : Icons.lock_outline_rounded,
                                size: 16,
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton.filledTonal(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Modeli Sil',
                              onPressed: onDelete,
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 16,
                              ),
                            ),
                          ] else
                            IconButton.filledTonal(
                              visualDensity: VisualDensity.compact,
                              tooltip: entry.isSavedToLibrary
                                  ? 'Kütüphanemde Kayıtlı'
                                  : 'Kütüphaneme Ekle',
                              onPressed: onToggleSave,
                              icon: Icon(
                                entry.isSavedToLibrary
                                    ? Icons.bookmark_added_rounded
                                    : Icons.bookmark_add_outlined,
                                size: 16,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text(
                entry.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '${entry.author} • ${entry.dimensionsText}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Colors.white60),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  const Icon(
                    Icons.scale_outlined,
                    size: 14,
                    color: Colors.white54,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '~${entry.estimatedGrams.toStringAsFixed(1)} g',
                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                  const Spacer(),
                  const Icon(
                    Icons.favorite_border_rounded,
                    size: 14,
                    color: Colors.pinkAccent,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    '${entry.likesCount}',
                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                  const SizedBox(width: 10),
                  const Icon(
                    Icons.rocket_launch_outlined,
                    size: 14,
                    color: Color(0xFF10B981),
                  ),
                  const SizedBox(width: 3),
                  Text(
                    '${entry.downloadsCount}',
                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                ],
              ),
              const Spacer(),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                ),
                onPressed: () => onTapSend(),
                icon: const Icon(Icons.send_to_mobile_rounded, size: 17),
                label: const Text('Yazıcı Uygulamasına Gönder'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BridgeIntegrationGuideTab extends StatelessWidget {
  const _BridgeIntegrationGuideTab();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 960),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Doğrudan Yazıcı ve Dilimleyici Köprüsü (Slicer Bridge)',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Uygulama; Web/Masaüstünde özel URL protokol şemalarını, iOS ve Android\'de ise otomatik STL → 3MF dönüştürücü destekli Sistem Paylaşım Katmanını kullanarak modelleri doğrudan yazıcı yazılımlarına iletir.',
              style: TextStyle(color: Colors.white70, height: 1.45),
            ),
            const SizedBox(height: 18),
            ...SlicerTarget.presets.map((target) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: target.accentColor.withOpacity(0.18),
                      child: Icon(target.icon, color: target.accentColor),
                    ),
                    title: Text(
                      '${target.name} (${target.vendor})',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 4),
                        Text(target.integrationSummary),
                        const SizedBox(height: 6),
                        Text(
                          'Protokol: ${target.schemeTemplate}  •  Önerilen Paket: ${target.prefersThreeMf ? ".3MF" : ".STL"}',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11.5,
                            color: target.accentColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
