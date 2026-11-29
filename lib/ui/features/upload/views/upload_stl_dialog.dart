import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'package:stl_print_bridge/domain/models/stl_mesh.dart';
import 'package:stl_print_bridge/domain/models/stl_model_entry.dart';
import 'package:stl_print_bridge/ui/features/viewer_3d/stl_mesh_viewer.dart';

class UploadStlResult {
  const UploadStlResult({
    required this.title,
    required this.description,
    required this.author,
    required this.category,
    required this.recommendedMaterial,
    required this.isPublic,
    required this.fileName,
    required this.bytes,
  });

  final String title;
  final String description;
  final String author;
  final ModelCategory category;
  final String recommendedMaterial;
  final bool isPublic;
  final String fileName;
  final Uint8List bytes;
}

class UploadStlDialog extends StatefulWidget {
  const UploadStlDialog({
    super.key,
    required this.onParsePreview,
  });

  final StlMesh Function(Uint8List bytes) onParsePreview;

  @override
  State<UploadStlDialog> createState() => _UploadStlDialogState();
}

class _UploadStlDialogState extends State<UploadStlDialog> {
  final _formKey = GlobalKey<FormState>();
  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _authorCtrl = TextEditingController(text: 'Benim Atölyem');

  ModelCategory _category = ModelCategory.accessories;
  String _material = 'PLA';
  bool _isPublic = true;

  Uint8List? _pickedBytes;
  String? _pickedFileName;
  StlMesh? _previewMesh;
  String? _parseError;
  bool _picking = false;

  static const _materials = ['PLA', 'PLA+', 'PETG', 'ABS / ASA', 'TPU', 'Silk PLA'];

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _authorCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickStlFile() async {
    setState(() {
      _picking = true;
      _parseError = null;
    });

    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['stl', 'STL'],
        withData: true,
      );

      if (result == null || result.files.isEmpty) {
        setState(() => _picking = false);
        return;
      }

      final file = result.files.first;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        setState(() {
          _picking = false;
          _parseError = 'Dosya içeriği okunamadı.';
        });
        return;
      }

      final mesh = widget.onParsePreview(bytes);
      if (mesh.triangles.isEmpty) {
        setState(() {
          _picking = false;
          _parseError = 'Dosyada geçerli 3B STL üçgen yüzeyi bulunamadı.';
        });
        return;
      }

      setState(() {
        _pickedBytes = bytes;
        _pickedFileName = file.name;
        _previewMesh = mesh;
        _picking = false;
        if (_titleCtrl.text.trim().isEmpty) {
          final cleanName = file.name
              .replaceAll(RegExp(r'\.[sS][tT][lL]$'), '')
              .replaceAll(RegExp(r'[_\-]+'), ' ');
          _titleCtrl.text = cleanName;
        }
      });
    } catch (e) {
      setState(() {
        _picking = false;
        _parseError = 'STL ayrıştırma hatası: $e';
      });
    }
  }

  void _submit() {
    if (_pickedBytes == null || _pickedFileName == null) {
      setState(() {
        _parseError = 'Lütfen önce bir .STL dosyası seçin.';
      });
      return;
    }
    if (!(_formKey.currentState?.validate() ?? false)) return;

    Navigator.of(context).pop(
      UploadStlResult(
        title: _titleCtrl.text,
        description: _descCtrl.text,
        author: _authorCtrl.text,
        category: _category,
        recommendedMaterial: _material,
        isPublic: _isPublic,
        fileName: _pickedFileName!,
        bytes: _pickedBytes!,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selectableCategories = ModelCategory.values
        .where((c) => c != ModelCategory.all)
        .toList();

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      backgroundColor: const Color(0xFF131C31),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680, maxHeight: 760),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.upload_file_rounded,
                      color: Color(0xFF10B981),
                      size: 28,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Yeni STL Modeli Yükle',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        InkWell(
                          onTap: _picking ? null : _pickStlFile,
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0B1120),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: _previewMesh != null
                                    ? const Color(0xFF10B981)
                                    : Colors.white24,
                              ),
                            ),
                            child: _previewMesh == null
                                ? Column(
                                    children: [
                                      const Icon(
                                        Icons.view_in_ar_rounded,
                                        size: 40,
                                        color: Color(0xFF10B981),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        _picking
                                            ? 'STL Dosyası Okunuyor...'
                                            : 'Cihazdan .STL Dosyası Seçmek İçin Dokunun',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      const Text(
                                        'Binary ve ASCII STL desteklenir • Otomatik 3MF ve boyut analizi yapılır',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Colors.white60,
                                        ),
                                      ),
                                    ],
                                  )
                                : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      SizedBox(
                                        height: 270,
                                        child: StlMeshViewer(
                                          mesh: _previewMesh!,
                                          modelTitle: _pickedFileName,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Row(
                                        children: [
                                          const Icon(
                                            Icons.check_circle_rounded,
                                            color: Color(0xFF10B981),
                                            size: 18,
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              '$_pickedFileName • '
                                              'Yaklaşık ${_previewMesh!.estimatedPlaGrams.toStringAsFixed(1)} g PLA',
                                              style: const TextStyle(
                                                fontSize: 12.5,
                                                color: Colors.white70,
                                              ),
                                            ),
                                          ),
                                          TextButton(
                                            onPressed: _pickStlFile,
                                            child: const Text('Değiştir'),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                        if (_parseError != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _parseError!,
                            style: const TextStyle(
                              color: Colors.redAccent,
                              fontSize: 13,
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _titleCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Model Başlığı',
                            hintText: 'Örn: Bambu A1 Kablo Tutucu Klips',
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Lütfen model başlığı girin'
                              : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _descCtrl,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Baskı Notları ve Açıklama',
                            hintText:
                                'Örn: 0.2mm katman yüksekliği, desteksiz basılabilir.',
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<ModelCategory>(
                                value: _category,
                                decoration: const InputDecoration(
                                  labelText: 'Kategori',
                                ),
                                items: selectableCategories
                                    .map(
                                      (c) => DropdownMenuItem(
                                        value: c,
                                        child: Text(c.label),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (val) {
                                  if (val != null) {
                                    setState(() => _category = val);
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                value: _material,
                                decoration: const InputDecoration(
                                  labelText: 'Önerilen Filament',
                                ),
                                items: _materials
                                    .map(
                                      (m) => DropdownMenuItem(
                                        value: m,
                                        child: Text(m),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (val) {
                                  if (val != null) {
                                    setState(() => _material = val);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _authorCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Tasarımcı / Kullanıcı Adı',
                          ),
                        ),
                        const SizedBox(height: 12),
                        SwitchListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          tileColor: const Color(0xFF0B1120),
                          title: Text(
                            _isPublic
                                ? 'Topluluk Vitrininde Paylaş (Herkese Açık)'
                                : 'Sadece Kişisel Kütüphanemde Sakla (Gizli)',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            _isPublic
                                ? 'Diğer kullanıcılar da bu STL dosyasını kendi yazıcı uygulamalarına gönderebilir.'
                                : 'Model yalnızca Kişisel Kütüphanem sekmesinde görünür.',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.white60,
                            ),
                          ),
                          value: _isPublic,
                          activeColor: const Color(0xFF10B981),
                          onChanged: (v) => setState(() => _isPublic = v),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Vazgeç'),
                    ),
                    const SizedBox(width: 10),
                    FilledButton.icon(
                      onPressed: _submit,
                      icon: const Icon(Icons.cloud_done_rounded),
                      label: const Text('Kütüphaneye Ekle'),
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
