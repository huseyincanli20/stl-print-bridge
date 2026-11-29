import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'supabase_service.dart';

/// Uploads, downloads, signs, and deletes `.stl` and `.3mf` objects on Cloudflare R2
/// via our zero-egress Cloudflare Worker (`backend/cloudflare_r2_worker`).
class CloudflareR2StorageService {
  CloudflareR2StorageService({
    required SupabaseCloudService supabaseService,
    http.Client? httpClient,
  })  : _supabase = supabaseService,
        _http = httpClient ?? http.Client();

  final SupabaseCloudService _supabase;
  final http.Client _http;

  String get _workerBase => _supabase.config.normalizedR2WorkerUrl;

  Future<({String stlKey, String threeMfKey, String stlUrl})> uploadModelBundle({
    required String fileName,
    required bool isPublic,
    required Uint8List stlBytes,
    required Uint8List threeMfBytes,
  }) async {
    final token = await _supabase.validAccessToken();
    final userId = _supabase.session?.userId;
    if (token == null || userId == null) {
      throw Exception('Cloudflare R2 yüklemesi için Supabase oturumu gereklidir.');
    }

    final stamp = DateTime.now().millisecondsSinceEpoch;
    final baseSlug = fileName
        .replaceAll(RegExp(r'\.(stl|3mf)$', caseSensitive: false), '')
        .replaceAll(RegExp(r'[^\w\-]'), '_');
    final scope = isPublic ? 'public' : 'private';

    final stlKey = '$scope/$userId/${stamp}_$baseSlug.stl';
    final threeMfKey = '$scope/$userId/${stamp}_$baseSlug.3mf';

    final stlUrl = await _putObject(
      objectKey: stlKey,
      bytes: stlBytes,
      contentType: 'model/stl',
      bearerToken: token,
    );

    await _putObject(
      objectKey: threeMfKey,
      bytes: threeMfBytes,
      contentType: 'model/3mf',
      bearerToken: token,
    );

    return (stlKey: stlKey, threeMfKey: threeMfKey, stlUrl: stlUrl);
  }

  Future<String> _putObject({
    required String objectKey,
    required Uint8List bytes,
    required String contentType,
    required String bearerToken,
  }) async {
    final uri = Uri.parse('$_workerBase/upload/$objectKey');
    final resp = await _http.put(
      uri,
      headers: {
        'Authorization': 'Bearer $bearerToken',
        'Content-Type': contentType,
      },
      body: bytes,
    );

    if (resp.statusCode >= 400) {
      throw Exception('Cloudflare R2 yükleme hatası (${resp.statusCode}): ${resp.body}');
    }
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    return decoded['url'] as String? ?? '$_workerBase/files/$objectKey';
  }

  Future<Uint8List> downloadObjectBytes({
    required String fileUrl,
    String? r2Key,
  }) async {
    final token = await _supabase.validAccessToken();
    final uri = (r2Key != null && r2Key.isNotEmpty && _workerBase.isNotEmpty)
        ? Uri.parse('$_workerBase/files/$r2Key')
        : Uri.parse(fileUrl);

    final resp = await _http.get(
      uri,
      headers: {
        if (token != null) 'Authorization': 'Bearer $token',
      },
    );

    if (resp.statusCode != 200 || resp.bodyBytes.isEmpty) {
      throw Exception('R2 model dosyası indirilemedi (${resp.statusCode}).');
    }
    return resp.bodyBytes;
  }

  /// Obtains a short-lived (15 min) HMAC-signed HTTPS URL for private R2 models
  /// so external desktop slicers (OrcaSlicer, Creality Print, etc.) can fetch them directly.
  Future<String> resolveSlicerDownloadUrl({
    required String fallbackUrl,
    String? r2Key,
  }) async {
    if (r2Key == null || r2Key.isEmpty || _workerBase.isEmpty) {
      return fallbackUrl;
    }
    if (r2Key.startsWith('public/')) {
      return '$_workerBase/files/$r2Key';
    }

    final token = await _supabase.validAccessToken();
    if (token == null) return fallbackUrl;

    try {
      final resp = await _http.post(
        Uri.parse('$_workerBase/sign-url'),
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'key': r2Key}),
      );
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
        final signed = decoded['signedUrl'] as String?;
        if (signed != null && signed.isNotEmpty) return signed;
      }
    } catch (_) {}
    return fallbackUrl;
  }

  Future<void> deleteModelBundle({
    String? stlKey,
    String? threeMfKey,
  }) async {
    final token = await _supabase.validAccessToken();
    if (token == null || _workerBase.isEmpty) return;

    for (final key in [stlKey, threeMfKey]) {
      if (key == null || key.isEmpty) continue;
      try {
        await _http.delete(
          Uri.parse('$_workerBase/files/$key'),
          headers: {'Authorization': 'Bearer $token'},
        );
      } catch (_) {}
    }
  }
}
