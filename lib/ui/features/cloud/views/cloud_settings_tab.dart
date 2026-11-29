import 'package:flutter/material.dart';

import 'package:stl_print_bridge/domain/models/cloud_config.dart';
import 'package:stl_print_bridge/ui/features/catalog/view_models/catalog_view_model.dart';

class CloudSettingsTab extends StatefulWidget {
  const CloudSettingsTab({super.key, required this.viewModel});

  final CatalogViewModel viewModel;

  @override
  State<CloudSettingsTab> createState() => _CloudSettingsTabState();
}

class _CloudSettingsTabState extends State<CloudSettingsTab> {
  late final TextEditingController _supabaseUrlCtrl;
  late final TextEditingController _supabaseAnonCtrl;
  late final TextEditingController _r2WorkerCtrl;

  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();

  bool _isSignUpMode = false;
  bool _obscurePassword = true;
  bool _busyConfig = false;
  bool _busyAuth = false;
  String? _statusMessage;
  bool _statusOk = false;

  @override
  void initState() {
    super.initState();
    final cfg = widget.viewModel.supabaseService?.config;
    _supabaseUrlCtrl = TextEditingController(text: cfg?.supabaseUrl ?? '');
    _supabaseAnonCtrl = TextEditingController(text: cfg?.supabaseAnonKey ?? '');
    _r2WorkerCtrl = TextEditingController(text: cfg?.r2WorkerUrl ?? '');

    // If user clicked an already-used confirmation link on a second device (#error_code=otp_expired)
    final frag = Uri.base.fragment;
    if (frag.contains('otp_expired')) {
      _statusOk = true;
      _statusMessage =
          'E-posta adresiniz zaten doğrulandı! Aşağıdan e-posta adresiniz ve şifrenizle giriş yapabilirsiniz.';
    }
  }

  @override
  void dispose() {
    _supabaseUrlCtrl.dispose();
    _supabaseAnonCtrl.dispose();
    _r2WorkerCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _testAndSaveConfig() async {
    setState(() {
      _busyConfig = true;
      _statusMessage = null;
    });

    final candidate = CloudBackendConfig(
      supabaseUrl: _supabaseUrlCtrl.text,
      supabaseAnonKey: _supabaseAnonCtrl.text,
      r2WorkerUrl: _r2WorkerCtrl.text,
    );

    final res = await widget.viewModel.saveAndTestCloudConfig(candidate);
    if (!mounted) return;
    setState(() {
      _busyConfig = false;
      _statusOk = res.ok;
      _statusMessage = res.message;
    });
  }

  Future<void> _submitAuth() async {
    final cleanEmail = _emailCtrl.text.trim();
    if (cleanEmail.isEmpty || !cleanEmail.contains('@')) {
      setState(() {
        _statusOk = false;
        _statusMessage =
            'Lütfen kullanıcı adı yerine tam e-posta adresinizi (örn. huseyincanli20@gmail.com) girin.';
      });
      return;
    }
    if (_passwordCtrl.text.length < 6) {
      setState(() {
        _statusOk = false;
        _statusMessage = 'Şifreniz en az 6 karakter olmalıdır.';
      });
      return;
    }

    setState(() {
      _busyAuth = true;
      _statusMessage = null;
    });

    try {
      if (_isSignUpMode) {
        final displayName = _nameCtrl.text.trim().isEmpty
            ? cleanEmail.split('@').first
            : _nameCtrl.text.trim();
        await widget.viewModel.signUpCloud(
          cleanEmail,
          _passwordCtrl.text,
          displayName,
        );
        if (mounted) {
          setState(() {
            _statusOk = true;
            _statusMessage =
                'Hesap oluşturuldu ve oturum açıldı! Artık STL dosyalarınız doğrudan Cloudflare R2 üzerine yüklenir.';
          });
        }
      } else {
        await widget.viewModel.signInCloud(
          cleanEmail,
          _passwordCtrl.text,
        );
        if (mounted) {
          setState(() {
            _statusOk = true;
            _statusMessage =
                'Supabase oturumu açıldı, kütüphaneniz senkronize edildi.';
          });
        }
      }
    } catch (e) {
      final errText = e.toString().replaceFirst('Exception: ', '');
      if (mounted) {
        setState(() {
          if (errText.startsWith('Kayıt oluşturuldu!') ||
              errText.startsWith('Zaten kayıtlı:')) {
            _isSignUpMode = false;
            _statusOk = errText.startsWith('Kayıt oluşturuldu!');
          } else {
            _statusOk = false;
          }
          _statusMessage = errText;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busyAuth = false);
      }
    }
  }

  Future<void> _handleForgotPassword() async {
    final cleanEmail = _emailCtrl.text.trim();
    if (cleanEmail.isEmpty || !cleanEmail.contains('@')) {
      setState(() {
        _statusOk = false;
        _statusMessage =
            'Şifre sıfırlama bağlantısı göndermek için önce E-posta Adresi kutusunu doldurun.';
      });
      return;
    }
    setState(() {
      _busyAuth = true;
      _statusMessage = null;
    });
    try {
      await widget.viewModel.requestPasswordReset(cleanEmail);
      if (mounted) {
        setState(() {
          _statusOk = true;
          _statusMessage =
              '$cleanEmail adresine şifre sıfırlama bağlantısı gönderildi.';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusOk = false;
          _statusMessage = e.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busyAuth = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isConnected = widget.viewModel.isCloudConnected;
    final session = widget.viewModel.currentSession;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 920),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: (isConnected
                                ? const Color(0xFF10B981)
                                : const Color(0xFFF59E0B))
                            .withOpacity(0.18),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        isConnected
                            ? Icons.cloud_done_rounded
                            : Icons.cloud_sync_rounded,
                        color: isConnected
                            ? const Color(0xFF10B981)
                            : const Color(0xFFF59E0B),
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isConnected
                                ? 'Bulut Mimarisi Aktif: Supabase + Cloudflare R2'
                                : 'Hibrit Bulut Mimarisi: Supabase (DB/Auth) + Cloudflare R2 (STL/3MF)',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            '• Kullanıcı hesapları, beğeniler ve model meta verileri Supabase PostgreSQL üzerinde tutulur.\n'
                            '• Büyük .STL ve otomatik paketlenen .3MF dosyaları sıfır trafik ücretiyle (\$0 egress) Cloudflare R2 CDN üzerinde saklanır.',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.white70,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            if (_statusMessage != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: (_statusOk
                          ? const Color(0xFF10B981)
                          : const Color(0xFFF59E0B))
                      .withOpacity(0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: (_statusOk
                            ? const Color(0xFF10B981)
                            : const Color(0xFFF59E0B))
                        .withOpacity(0.5),
                  ),
                ),
                child: Text(
                  _statusMessage!,
                  style: const TextStyle(fontSize: 13.5),
                ),
              ),
            ],

            const SizedBox(height: 18),

            if (isConnected)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: session != null
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const CircleAvatar(
                                  backgroundColor: Color(0xFF10B981),
                                  child: Icon(
                                    Icons.verified_user_rounded,
                                    color: Colors.black,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        session.displayName,
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      Text(
                                        session.email,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          color: Colors.white60,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                OutlinedButton.icon(
                                  onPressed: widget.viewModel.refreshCatalog,
                                  icon: const Icon(Icons.sync_rounded, size: 18),
                                  label: const Text('Senkronize Et'),
                                ),
                                const SizedBox(width: 8),
                                TextButton.icon(
                                  onPressed: widget.viewModel.signOutCloud,
                                  icon: const Icon(
                                    Icons.logout_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('Çıkış'),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Oturum açık: "+ STL Ekle / Paylaş" butonundan yüklediğiniz her dosya otomatik olarak Cloudflare R2 kovasına (.stl + .3mf) aktarılır.',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: Color(0xFF34D399),
                              ),
                            ),
                          ],
                        )
                      : AutofillGroup(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    Icons.person_pin_rounded,
                                    color: Color(0xFF38BDF8),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    _isSignUpMode
                                        ? 'Yeni Maker Hesabı Oluştur (Supabase Auth)'
                                        : 'Maker Hesabına Giriş Yap (Supabase Auth)',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              TextField(
                                key: const ValueKey('auth_email_field'),
                                controller: _emailCtrl,
                                keyboardType: TextInputType.emailAddress,
                                autofillHints: const [AutofillHints.email],
                                onSubmitted: (_) => _submitAuth(),
                                decoration: const InputDecoration(
                                  labelText: 'E-posta Adresi',
                                  hintText: 'ornek@gmail.com',
                                  prefixIcon:
                                      Icon(Icons.alternate_email_rounded),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                key: const ValueKey('auth_password_field'),
                                controller: _passwordCtrl,
                                obscureText: _obscurePassword,
                                autofillHints: const [AutofillHints.password],
                                onSubmitted: (_) => _submitAuth(),
                                decoration: InputDecoration(
                                  labelText: 'Şifre (en az 6 karakter)',
                                  prefixIcon:
                                      const Icon(Icons.lock_outline_rounded),
                                  suffixIcon: IconButton(
                                    tooltip: _obscurePassword
                                        ? 'Şifreyi Göster'
                                        : 'Şifreyi Gizle',
                                    onPressed: () => setState(
                                      () =>
                                          _obscurePassword = !_obscurePassword,
                                    ),
                                    icon: Icon(
                                      _obscurePassword
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                    ),
                                  ),
                                ),
                              ),
                              if (_isSignUpMode) ...[
                                const SizedBox(height: 12),
                                TextField(
                                  key: const ValueKey('auth_display_name_field'),
                                  controller: _nameCtrl,
                                  autofillHints: const [AutofillHints.nickname],
                                  decoration: const InputDecoration(
                                    labelText:
                                        'Görünen Tasarımcı Adı (İsteğe Bağlı)',
                                    hintText: 'Örn: MakerTR',
                                    prefixIcon: Icon(Icons.badge_outlined),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 14),
                              Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      TextButton(
                                        onPressed: () => setState(
                                          () => _isSignUpMode = !_isSignUpMode,
                                        ),
                                        child: Text(
                                          _isSignUpMode
                                              ? 'Zaten hesabım var, Giriş Yap'
                                              : 'Ücretsiz Kayıt Ol',
                                        ),
                                      ),
                                      if (!_isSignUpMode)
                                        TextButton(
                                          onPressed: _busyAuth
                                              ? null
                                              : _handleForgotPassword,
                                          child: const Text('Şifremi Sıfırla'),
                                        ),
                                    ],
                                  ),
                                  FilledButton.icon(
                                    onPressed: _busyAuth ? null : _submitAuth,
                                    icon: Icon(
                                      _isSignUpMode
                                          ? Icons.person_add_alt_1_rounded
                                          : Icons.login_rounded,
                                    ),
                                    label: Text(
                                      _isSignUpMode ? 'Kayıt Ol' : 'Giriş Yap',
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                ),
              ),

            if (isConnected) const SizedBox(height: 18),

            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Altyapı Bağlantı Ayarları (Supabase + Cloudflare R2 Worker)',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Canlı Supabase ve Cloudflare R2 adresleriniz otomatik olarak tanımlanmıştır:',
                      style: TextStyle(fontSize: 12.5, color: Colors.white60),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _supabaseUrlCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Supabase Project URL',
                        prefixIcon: Icon(Icons.storage_rounded),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _supabaseAnonCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Supabase Anon (Public) Key',
                        prefixIcon: Icon(Icons.vpn_key_outlined),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _r2WorkerCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Cloudflare R2 Worker URL',
                        prefixIcon: Icon(Icons.cloud_upload_outlined),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        FilledButton.icon(
                          onPressed: _busyConfig ? null : _testAndSaveConfig,
                          icon: _busyConfig
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.black,
                                  ),
                                )
                              : const Icon(Icons.bolt_rounded),
                          label: Text(
                            _busyConfig
                                ? 'Test Ediliyor...'
                                : 'Bağlantıyı Test Et ve Kaydet',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
