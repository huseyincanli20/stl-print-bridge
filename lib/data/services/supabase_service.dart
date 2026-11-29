import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/cloud_config.dart';
import '../../domain/models/stl_model_entry.dart';

/// Handles Supabase GoTrue Authentication and PostgREST (`stl_models` & `saved_models`)
/// while delegating heavy `.stl` / `.3mf` binary storage to Cloudflare R2.
class SupabaseCloudService {
  SupabaseCloudService({http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  static const String _configPrefsKey = 'stl_bridge_cloud_config_v1';
  static const String _sessionPrefsKey = 'stl_bridge_cloud_session_v1';

  final http.Client _http;
  CloudBackendConfig _config = CloudBackendConfig.fromEnvironment();
  CloudUserSession? _session;

  CloudBackendConfig get config => _config;
  CloudUserSession? get session => _session;
  bool get isCloudEnabled => _config.isConfigured;
  bool get isAuthenticated => _session != null;

  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    final savedConfigJson = prefs.getString(_configPrefsKey);
    if (savedConfigJson != null && savedConfigJson.isNotEmpty) {
      final parsed = CloudBackendConfig.fromJson(
        jsonDecode(savedConfigJson) as Map<String, dynamic>,
      );
      if (parsed.isConfigured) {
        _config = parsed;
      }
    }

    final savedSessionJson = prefs.getString(_sessionPrefsKey);
    if (savedSessionJson != null && savedSessionJson.isNotEmpty) {
      _session = CloudUserSession.fromJson(
        jsonDecode(savedSessionJson) as Map<String, dynamic>,
      );
      if (_session!.isExpired && _config.isConfigured) {
        await _tryRefreshSession();
      }
    }

    // Check if redirected back from Supabase email verification link (#access_token=...)
    await _tryConsumeRedirectFragment();
  }

  Future<void> _tryConsumeRedirectFragment() async {
    if (!_config.isConfigured) return;
    final fragment = Uri.base.fragment;
    if (!fragment.contains('access_token=')) return;

    try {
      final params = Uri.splitQueryString(fragment);
      final accessToken = params['access_token'];
      final refreshToken = params['refresh_token'] ?? '';
      final expiresIn = int.tryParse(params['expires_in'] ?? '3600') ?? 3600;
      if (accessToken == null || accessToken.isEmpty) return;

      final userResp = await _http.get(
        Uri.parse('${_config.normalizedSupabaseUrl}/auth/v1/user'),
        headers: _restHeaders(bearerToken: accessToken),
      );
      if (userResp.statusCode == 200) {
        final userObj = jsonDecode(userResp.body) as Map<String, dynamic>;
        await _parseAndPersistSession({
          'access_token': accessToken,
          'refresh_token': refreshToken,
          'expires_in': expiresIn,
          'user': userObj,
        });
      }
    } catch (_) {}
  }

  Future<void> saveConfig(CloudBackendConfig newConfig) async {
    _config = newConfig;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_configPrefsKey, jsonEncode(newConfig.toJson()));
  }

  Future<void> clearConfig() async {
    _config = CloudBackendConfig.fromEnvironment();
    _session = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_configPrefsKey);
    await prefs.remove(_sessionPrefsKey);
  }

  Future<String?> validAccessToken() async {
    if (_session == null) return null;
    if (_session!.isExpired) {
      final refreshed = await _tryRefreshSession();
      if (!refreshed) return null;
    }
    return _session?.accessToken;
  }

  Map<String, String> _restHeaders({String? bearerToken, String? prefer}) {
    final token = bearerToken ?? _config.supabaseAnonKey.trim();
    return {
      'apikey': _config.supabaseAnonKey.trim(),
      'Authorization': 'Bearer $token',
      'Content-Type': 'application/json',
      if (prefer != null) 'Prefer': prefer,
    };
  }

  Future<({bool ok, String message})> testConnection(
    CloudBackendConfig candidate,
  ) async {
    if (!candidate.isConfigured) {
      return (
        ok: false,
        message:
            'Lütfen geçerli Supabase URL, Anon Key ve Cloudflare R2 Worker URL girin.',
      );
    }

    try {
      final sbUri = Uri.parse(
        '${candidate.normalizedSupabaseUrl}/rest/v1/stl_models?select=id&limit=1',
      );
      final sbResp = await _http.get(
        sbUri,
        headers: {
          'apikey': candidate.supabaseAnonKey.trim(),
          'Authorization': 'Bearer ${candidate.supabaseAnonKey.trim()}',
        },
      ).timeout(const Duration(seconds: 8));

      if (sbResp.statusCode >= 400) {
        return (
          ok: false,
          message:
              'Supabase bağlantı hatası (${sbResp.statusCode}): SQL şemasının (schema.sql) çalıştırıldığından emin olun.',
        );
      }

      final r2Uri = Uri.parse('${candidate.normalizedR2WorkerUrl}/health');
      final r2Resp = await _http.get(r2Uri).timeout(const Duration(seconds: 8));
      if (r2Resp.statusCode != 200) {
        return (
          ok: false,
          message:
              'Supabase başarılı, ancak Cloudflare R2 Worker yanıt vermedi (${r2Resp.statusCode}).',
        );
      }

      return (
        ok: true,
        message:
            'Supabase PostgreSQL ve Cloudflare R2 Sıfır-Trafik Depolama bağlantısı doğrulandı!',
      );
    } catch (e) {
      return (ok: false, message: 'Ağ bağlantı hatası: $e');
    }
  }

  Future<CloudUserSession> signUp({
    required String email,
    required String password,
    required String displayName,
  }) async {
    final callbackUrl = Uri.encodeQueryComponent(
      '${_config.normalizedR2WorkerUrl}/auth-callback',
    );
    final uri = Uri.parse(
      '${_config.normalizedSupabaseUrl}/auth/v1/signup?redirect_to=$callbackUrl',
    );
    final resp = await _http.post(
      uri,
      headers: _restHeaders(),
      body: jsonEncode({
        'email': email.trim(),
        'password': password,
        'data': {'display_name': displayName.trim()},
      }),
    );

    final body = jsonDecode(resp.body) as Map<String, dynamic>;
    if (resp.statusCode >= 400) {
      final msg =
          body['msg'] ?? body['error_description'] ?? body['message'] ?? resp.body;
      throw Exception('Kayıt hatası: $msg');
    }

    // Supabase returns `identities: []` when the email is ALREADY registered!
    final identities = body['identities'] as List<dynamic>?;
    final nestedUser = body['user'] as Map<String, dynamic>?;
    final nestedIdentities = nestedUser?['identities'] as List<dynamic>?;
    if ((identities != null && identities.isEmpty) ||
        (nestedIdentities != null && nestedIdentities.isEmpty)) {
      throw Exception(
        'Zaten kayıtlı: Bu e-posta adresi daha önce kaydedilmiş. Lütfen "Giriş Yap" modunu kullanın veya şifrenizi hatırlamıyorsanız "Şifremi Sıfırla" butonuna tıklayın.',
      );
    }

    if (body['access_token'] == null) {
      throw Exception(
        'Kayıt oluşturuldu! E-posta kutunuza gelen onay bağlantısına tıkladıktan sonra buradan giriş yapabilirsiniz.',
      );
    }

    return _parseAndPersistSession(body, fallbackName: displayName);
  }

  Future<void> sendPasswordReset(String email) async {
    final callbackUrl = Uri.encodeQueryComponent(
      '${_config.normalizedR2WorkerUrl}/auth-callback',
    );
    final uri = Uri.parse(
      '${_config.normalizedSupabaseUrl}/auth/v1/recover?redirect_to=$callbackUrl',
    );
    final resp = await _http.post(
      uri,
      headers: _restHeaders(),
      body: jsonEncode({'email': email.trim()}),
    );
    if (resp.statusCode >= 400) {
      throw Exception('Şifre sıfırlama e-postası gönderilemedi (${resp.statusCode}).');
    }
  }

  Future<CloudUserSession> signIn({
    required String email,
    required String password,
  }) async {
    final uri = Uri.parse(
      '${_config.normalizedSupabaseUrl}/auth/v1/token?grant_type=password',
    );
    final resp = await _http.post(
      uri,
      headers: _restHeaders(),
      body: jsonEncode({
        'email': email.trim(),
        'password': password,
      }),
    );

    final body = jsonDecode(resp.body) as Map<String, dynamic>;
    if (resp.statusCode >= 400) {
      final code = body['error_code'] as String? ?? '';
      final msg = body['error_description'] ?? body['msg'] ?? resp.body;
      if (code == 'invalid_credentials') {
        throw Exception(
          'E-posta adresi veya şifre hatalı. Lütfen kullanıcı adı yerine kayıt olduğunuz tam e-posta adresini (örn. adiniz@gmail.com) ve şifrenizi girdiğinizden emin olun.',
        );
      }
      if (code == 'email_not_confirmed') {
        throw Exception(
          'E-posta adresiniz henüz onaylanmamış. Lütfen gelen kutunuzdaki doğrulama bağlantısına tıklayın.',
        );
      }
      throw Exception('Giriş başarısız: $msg');
    }

    return _parseAndPersistSession(body);
  }

  Future<void> signOut() async {
    _session = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionPrefsKey);
  }

  Future<bool> _tryRefreshSession() async {
    final refresh = _session?.refreshToken ?? '';
    if (refresh.isEmpty) return false;
    try {
      final uri = Uri.parse(
        '${_config.normalizedSupabaseUrl}/auth/v1/token?grant_type=refresh_token',
      );
      final resp = await _http.post(
        uri,
        headers: _restHeaders(),
        body: jsonEncode({'refresh_token': refresh}),
      );
      if (resp.statusCode == 200) {
        final body = jsonDecode(resp.body) as Map<String, dynamic>;
        await _parseAndPersistSession(body);
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<CloudUserSession> _parseAndPersistSession(
    Map<String, dynamic> body, {
    String? fallbackName,
  }) async {
    final user = body['user'] as Map<String, dynamic>? ?? const {};
    final meta = user['user_metadata'] as Map<String, dynamic>? ?? const {};
    final email = user['email'] as String? ?? '';
    final expiresIn = (body['expires_in'] as num?)?.toInt() ?? 3600;
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;

    final session = CloudUserSession(
      userId: user['id'] as String,
      email: email,
      displayName: (meta['display_name'] as String?) ??
          fallbackName ??
          email.split('@').first,
      accessToken: body['access_token'] as String,
      refreshToken: body['refresh_token'] as String? ?? '',
      expiresAtEpochSec: nowSec + expiresIn,
    );

    _session = session;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_sessionPrefsKey, jsonEncode(session.toJson()));
    return session;
  }

  Future<List<StlModelEntry>> fetchCatalogModels() async {
    final token = await validAccessToken();
    final savedIds = <String>{};

    if (token != null && _session != null) {
      final savedUri = Uri.parse(
        '${_config.normalizedSupabaseUrl}/rest/v1/saved_models'
        '?user_id=eq.${_session!.userId}&select=model_id',
      );
      final savedResp = await _http.get(
        savedUri,
        headers: _restHeaders(bearerToken: token),
      );
      if (savedResp.statusCode == 200) {
        final rows = jsonDecode(savedResp.body) as List<dynamic>;
        for (final r in rows) {
          final id = (r as Map<String, dynamic>)['model_id'] as String?;
          if (id != null) savedIds.add(id);
        }
      }
    }

    final modelsUri = Uri.parse(
      '${_config.normalizedSupabaseUrl}/rest/v1/stl_models'
      '?select=*&order=created_at.desc',
    );
    final resp = await _http.get(
      modelsUri,
      headers: _restHeaders(bearerToken: token),
    );
    if (resp.statusCode >= 400) {
      throw Exception('Supabase katalog okuma hatası: ${resp.body}');
    }

    final rows = jsonDecode(resp.body) as List<dynamic>;
    final currentUserId = _session?.userId;

    return rows.map((raw) {
      final row = raw as Map<String, dynamic>;
      final id = row['id'] as String;
      final ownerId = row['owner_id'] as String?;
      final catName = row['category'] as String? ?? 'accessories';
      final category = ModelCategory.values.firstWhere(
        (c) => c.name == catName,
        orElse: () => ModelCategory.accessories,
      );

      return StlModelEntry(
        id: id,
        title: row['title'] as String? ?? 'Model',
        description: row['description'] as String? ?? '',
        author: row['author_name'] as String? ?? 'Maker',
        category: category,
        recommendedMaterial: row['recommended_material'] as String? ?? 'PLA',
        isPublic: row['is_public'] as bool? ?? true,
        isOwnedByUser: currentUserId != null && ownerId == currentUserId,
        isSavedToLibrary: savedIds.contains(id) ||
            (currentUserId != null && ownerId == currentUserId),
        likesCount: (row['likes_count'] as num?)?.toInt() ?? 0,
        downloadsCount: (row['downloads_count'] as num?)?.toInt() ?? 0,
        triangleCount: (row['triangle_count'] as num?)?.toInt() ?? 0,
        widthMm: (row['width_mm'] as num?)?.toDouble() ?? 0,
        depthMm: (row['depth_mm'] as num?)?.toDouble() ?? 0,
        heightMm: (row['height_mm'] as num?)?.toDouble() ?? 0,
        volumeCm3: (row['volume_cm3'] as num?)?.toDouble() ?? 0,
        estimatedGrams: (row['estimated_grams'] as num?)?.toDouble() ?? 0,
        fileSizeBytes: (row['file_size_bytes'] as num?)?.toInt() ?? 0,
        fileName: row['file_name'] as String? ?? 'model.stl',
        hostedFileUrl: row['file_url'] as String? ?? '',
        createdAt: DateTime.tryParse(row['created_at'] as String? ?? '') ??
            DateTime.now(),
        r2StlKey: row['r2_stl_key'] as String?,
        r2ThreeMfKey: row['r2_3mf_key'] as String?,
      );
    }).toList();
  }

  Future<StlModelEntry> insertModelRow({
    required String title,
    required String description,
    required String author,
    required ModelCategory category,
    required String recommendedMaterial,
    required bool isPublic,
    required int triangleCount,
    required double widthMm,
    required double depthMm,
    required double heightMm,
    required double volumeCm3,
    required double estimatedGrams,
    required int fileSizeBytes,
    required String fileName,
    required String r2StlKey,
    required String r2ThreeMfKey,
    required String fileUrl,
  }) async {
    final token = await validAccessToken();
    if (token == null || _session == null) {
      throw Exception('Buluta STL yüklemek için lütfen önce giriş yapın.');
    }

    final uri = Uri.parse('${_config.normalizedSupabaseUrl}/rest/v1/stl_models');
    final resp = await _http.post(
      uri,
      headers: _restHeaders(
        bearerToken: token,
        prefer: 'return=representation',
      ),
      body: jsonEncode({
        'owner_id': _session!.userId,
        'title': title,
        'description': description,
        'author_name': author,
        'category': category.name,
        'recommended_material': recommendedMaterial,
        'is_public': isPublic,
        'triangle_count': triangleCount,
        'width_mm': widthMm,
        'depth_mm': depthMm,
        'height_mm': heightMm,
        'volume_cm3': volumeCm3,
        'estimated_grams': estimatedGrams,
        'file_size_bytes': fileSizeBytes,
        'file_name': fileName,
        'r2_stl_key': r2StlKey,
        'r2_3mf_key': r2ThreeMfKey,
        'file_url': fileUrl,
      }),
    );

    if (resp.statusCode >= 400) {
      throw Exception('Supabase model kayıt hatası: ${resp.body}');
    }

    final createdList = jsonDecode(resp.body) as List<dynamic>;
    final row = createdList.first as Map<String, dynamic>;
    final createdId = row['id'] as String;

    return StlModelEntry(
      id: createdId,
      title: title,
      description: description,
      author: author,
      category: category,
      recommendedMaterial: recommendedMaterial,
      isPublic: isPublic,
      isOwnedByUser: true,
      isSavedToLibrary: true,
      likesCount: 0,
      downloadsCount: 0,
      triangleCount: triangleCount,
      widthMm: widthMm,
      depthMm: depthMm,
      heightMm: heightMm,
      volumeCm3: volumeCm3,
      estimatedGrams: estimatedGrams,
      fileSizeBytes: fileSizeBytes,
      fileName: fileName,
      hostedFileUrl: fileUrl,
      createdAt: DateTime.now(),
      r2StlKey: r2StlKey,
      r2ThreeMfKey: r2ThreeMfKey,
    );
  }

  Future<void> updateModelVisibility(String modelId, bool isPublic) async {
    final token = await validAccessToken();
    if (token == null) return;
    final uri = Uri.parse(
      '${_config.normalizedSupabaseUrl}/rest/v1/stl_models?id=eq.$modelId',
    );
    await _http.patch(
      uri,
      headers: _restHeaders(bearerToken: token),
      body: jsonEncode({'is_public': isPublic}),
    );
  }

  Future<void> setSavedToLibrary(String modelId, bool save) async {
    final token = await validAccessToken();
    if (token == null || _session == null) return;

    if (save) {
      final uri =
          Uri.parse('${_config.normalizedSupabaseUrl}/rest/v1/saved_models');
      await _http.post(
        uri,
        headers: _restHeaders(
          bearerToken: token,
          prefer: 'resolution=ignore-duplicates',
        ),
        body: jsonEncode({
          'user_id': _session!.userId,
          'model_id': modelId,
        }),
      );
    } else {
      final uri = Uri.parse(
        '${_config.normalizedSupabaseUrl}/rest/v1/saved_models'
        '?user_id=eq.${_session!.userId}&model_id=eq.$modelId',
      );
      await _http.delete(uri, headers: _restHeaders(bearerToken: token));
    }
  }

  Future<void> deleteModelRow(String modelId) async {
    final token = await validAccessToken();
    if (token == null) return;
    final uri = Uri.parse(
      '${_config.normalizedSupabaseUrl}/rest/v1/stl_models?id=eq.$modelId',
    );
    await _http.delete(uri, headers: _restHeaders(bearerToken: token));
  }

  Future<void> callCounterRpc(String rpcName, String modelId) async {
    final token = await validAccessToken();
    final uri =
        Uri.parse('${_config.normalizedSupabaseUrl}/rest/v1/rpc/$rpcName');
    await _http.post(
      uri,
      headers: _restHeaders(bearerToken: token),
      body: jsonEncode({'target_model_id': modelId}),
    );
  }
}
