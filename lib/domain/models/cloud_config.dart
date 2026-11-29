class CloudBackendConfig {
  const CloudBackendConfig({
    required this.supabaseUrl,
    required this.supabaseAnonKey,
    required this.r2WorkerUrl,
  });

  static const String defaultSupabaseUrl =
      'https://cnryjkribhafttkdppgx.supabase.co';
  static const String defaultSupabaseAnonKey =
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImNucnlqa3JpYmhhZnR0a2RwcGd4Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTU5MzY1OTUsImV4cCI6MjExMTUxMjU5NX0.kmXJWZRsww5hVs_Klv4LNIVY2BpnBpdkFQqSMHIoqnQ';
  static const String defaultR2WorkerUrl =
      'https://stl-bridge-r2-worker.huseyincanli20-stl.workers.dev';

  /// Uses `--dart-define` overrides if passed, otherwise connects automatically to the live Supabase + R2 backend.
  factory CloudBackendConfig.fromEnvironment() {
    return const CloudBackendConfig(
      supabaseUrl: String.fromEnvironment(
        'SUPABASE_URL',
        defaultValue: defaultSupabaseUrl,
      ),
      supabaseAnonKey: String.fromEnvironment(
        'SUPABASE_ANON_KEY',
        defaultValue: defaultSupabaseAnonKey,
      ),
      r2WorkerUrl: String.fromEnvironment(
        'R2_WORKER_URL',
        defaultValue: defaultR2WorkerUrl,
      ),
    );
  }

  final String supabaseUrl;
  final String supabaseAnonKey;
  final String r2WorkerUrl;

  String get normalizedSupabaseUrl =>
      supabaseUrl.trim().replaceAll(RegExp(r'/+$'), '');

  String get normalizedR2WorkerUrl =>
      r2WorkerUrl.trim().replaceAll(RegExp(r'/+$'), '');

  bool get isConfigured =>
      normalizedSupabaseUrl.startsWith('http') &&
      supabaseAnonKey.trim().length > 20 &&
      normalizedR2WorkerUrl.startsWith('http');

  Map<String, dynamic> toJson() => {
        'supabaseUrl': normalizedSupabaseUrl,
        'supabaseAnonKey': supabaseAnonKey.trim(),
        'r2WorkerUrl': normalizedR2WorkerUrl,
      };

  factory CloudBackendConfig.fromJson(Map<String, dynamic> json) {
    return CloudBackendConfig(
      supabaseUrl: json['supabaseUrl'] as String? ?? '',
      supabaseAnonKey: json['supabaseAnonKey'] as String? ?? '',
      r2WorkerUrl: json['r2WorkerUrl'] as String? ?? '',
    );
  }
}

class CloudUserSession {
  const CloudUserSession({
    required this.userId,
    required this.email,
    required this.displayName,
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAtEpochSec,
  });

  final String userId;
  final String email;
  final String displayName;
  final String accessToken;
  final String refreshToken;
  final int expiresAtEpochSec;

  bool get isExpired {
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return nowSec >= (expiresAtEpochSec - 45);
  }

  Map<String, dynamic> toJson() => {
        'userId': userId,
        'email': email,
        'displayName': displayName,
        'accessToken': accessToken,
        'refreshToken': refreshToken,
        'expiresAtEpochSec': expiresAtEpochSec,
      };

  factory CloudUserSession.fromJson(Map<String, dynamic> json) {
    return CloudUserSession(
      userId: json['userId'] as String,
      email: json['email'] as String? ?? '',
      displayName: json['displayName'] as String? ?? 'Maker',
      accessToken: json['accessToken'] as String,
      refreshToken: json['refreshToken'] as String? ?? '',
      expiresAtEpochSec: (json['expiresAtEpochSec'] as num?)?.toInt() ?? 0,
    );
  }
}
