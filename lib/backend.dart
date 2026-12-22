import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'theme.dart';

/// Server layer for the portfolio apps.
///
/// Talks to Firebase directly over its REST API so the apps stay light:
/// email/password accounts through Identity Toolkit, and one Firestore
/// document per user per app at users/<uid>/apps/<app>, readable only by that
/// user. Everything is kept on the device too, so the app works signed out or
/// offline.
class Backend {
  // Filled in from the Firebase web app config once the project exists.
  static const String apiKey = 'AIzaSyAHLyWKnjGp97iRCzRMuwWwWptc9VzwThA';
  static const String projectId = 'somvv3a-portfolio';

  static bool get configured =>
      !apiKey.contains('FIREBASE_API_KEY') && !projectId.contains('FIREBASE_PROJECT_ID');

  static const String _authBase = 'https://identitytoolkit.googleapis.com/v1';
  static const String _tokenUrl = 'https://securetoken.googleapis.com/v1/token';
  static const String _docsBase = 'https://firestore.googleapis.com/v1';

  static String? _uid;
  static String? _idToken;
  static String? _refreshToken;

  static String? get uid => _uid;
  static bool get signedIn => _uid != null && _idToken != null;

  static Future<void> init() async {
    if (!configured) return;
    final prefs = await SharedPreferences.getInstance();
    _uid = prefs.getString('sb_uid');
    _refreshToken = prefs.getString('sb_refresh');
    if (_refreshToken != null) await _refresh();
  }

  static Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    if (_uid == null) {
      await prefs.remove('sb_uid');
      await prefs.remove('sb_refresh');
      return;
    }
    await prefs.setString('sb_uid', _uid!);
    if (_refreshToken != null) await prefs.setString('sb_refresh', _refreshToken!);
  }

  static Future<void> _refresh() async {
    if (_refreshToken == null) return;
    try {
      final res = await http.post(
        Uri.parse('$_tokenUrl?key=$apiKey'),
        headers: {'Content-Type': 'application/x-www-form-urlencoded'},
        body: {'grant_type': 'refresh_token', 'refresh_token': _refreshToken!},
      );
      if (res.statusCode == 200) {
        final j = jsonDecode(res.body) as Map<String, dynamic>;
        _idToken = j['id_token'] as String?;
        _uid = j['user_id'] as String?;
      } else {
        _uid = null;
        _idToken = null;
        _refreshToken = null;
      }
    } catch (_) {
      // keep whatever we have; a later call retries
    }
  }

  static Never _fail(String message) => throw BackendException(message);

  static String _authMessage(String body) {
    try {
      final j = jsonDecode(body) as Map<String, dynamic>;
      final code = ((j['error'] as Map?)?['message'] ?? '') as String;
      switch (code) {
        case 'EMAIL_EXISTS':
          return 'الإيميل ده متسجل قبل كده، جرّب تدخل.';
        case 'EMAIL_NOT_FOUND':
        case 'INVALID_PASSWORD':
        case 'INVALID_LOGIN_CREDENTIALS':
          return 'الإيميل أو الباسورد مش مظبوطين.';
        case 'WEAK_PASSWORD : Password should be at least 6 characters':
          return 'الباسورد لازم ٦ حروف على الأقل.';
        case 'INVALID_EMAIL':
          return 'الإيميل مش مكتوب صح.';
        case 'TOO_MANY_ATTEMPTS_TRY_LATER':
          return 'محاولات كتير، استنى شوية وجرّب تاني.';
        default:
          return 'مش قادر أكمل دلوقتي، جرّب تاني.';
      }
    } catch (_) {
      return 'مش قادر أكمل دلوقتي، جرّب تاني.';
    }
  }

  static Future<void> signUp(String email, String password) async {
    if (!configured) _fail('مفيش سيرفر متظبط');
    final res = await http.post(
      Uri.parse('$_authBase/accounts:signUp?key=$apiKey'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email.trim(), 'password': password, 'returnSecureToken': true}),
    );
    if (res.statusCode != 200) _fail(_authMessage(res.body));
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    _uid = j['localId'] as String?;
    _idToken = j['idToken'] as String?;
    _refreshToken = j['refreshToken'] as String?;
    await _persist();
  }

  static Future<void> signIn(String email, String password) async {
    if (!configured) _fail('مفيش سيرفر متظبط');
    final res = await http.post(
      Uri.parse('$_authBase/accounts:signInWithPassword?key=$apiKey'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email.trim(), 'password': password, 'returnSecureToken': true}),
    );
    if (res.statusCode != 200) _fail(_authMessage(res.body));
    final j = jsonDecode(res.body) as Map<String, dynamic>;
    _uid = j['localId'] as String?;
    _idToken = j['idToken'] as String?;
    _refreshToken = j['refreshToken'] as String?;
    await _persist();
  }

  static Future<void> signOut() async {
    _uid = null;
    _idToken = null;
    _refreshToken = null;
    await _persist();
  }

  static String _docPath(String app) =>
      '$_docsBase/projects/$projectId/databases/(default)/documents/users/$_uid/apps/$app';

  /// This user's payload for [app], from the server when signed in,
  /// otherwise from the copy on the device.
  static Future<Map<String, dynamic>?> load(String app) async {
    if (signedIn) {
      try {
        if (_idToken == null) await _refresh();
        final res = await http.get(
          Uri.parse(_docPath(app)),
          headers: {'Authorization': 'Bearer $_idToken'},
        );
        if (res.statusCode == 200) {
          final j = jsonDecode(res.body) as Map<String, dynamic>;
          final fields = j['fields'] as Map<String, dynamic>?;
          final raw = (fields?['payload'] as Map<String, dynamic>?)?['stringValue'] as String?;
          if (raw != null && raw.isNotEmpty) return jsonDecode(raw) as Map<String, dynamic>;
        }
      } catch (_) {
        // fall through to the local copy
      }
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('data_$app');
    if (raw == null || raw.isEmpty) return null;
    return jsonDecode(raw) as Map<String, dynamic>;
  }

  /// Writes to the server when signed in, and always keeps a device copy.
  static Future<void> save(String app, Map<String, dynamic> payload) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('data_$app', jsonEncode(payload));
    if (!signedIn) return;
    try {
      if (_idToken == null) await _refresh();
      await http.patch(
        Uri.parse('${_docPath(app)}?updateMask.fieldPaths=payload&updateMask.fieldPaths=updated_at'),
        headers: {'Authorization': 'Bearer $_idToken', 'Content-Type': 'application/json'},
        body: jsonEncode({
          'fields': {
            'payload': {'stringValue': jsonEncode(payload)},
            'updated_at': {'timestampValue': DateTime.now().toUtc().toIso8601String()},
          },
        }),
      );
    } catch (_) {
      // the device copy is already saved; the next save retries
    }
  }
}

class BackendException implements Exception {
  final String message;
  BackendException(this.message);
  @override
  String toString() => message;
}

/// Shows the app when signed in, otherwise a small sign-in screen.
class AuthGate extends StatefulWidget {
  final String appName;
  final WidgetBuilder builder;
  final bool allowGuest;
  const AuthGate({super.key, required this.appName, required this.builder, this.allowGuest = true});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool guest = false;

  @override
  Widget build(BuildContext context) {
    if (!Backend.configured || Backend.signedIn || guest) {
      return widget.builder(context);
    }
    return _AuthScreen(
      appName: widget.appName,
      onGuest: widget.allowGuest ? () => setState(() => guest = true) : null,
      onSignedIn: () => setState(() {}),
    );
  }
}

class _AuthScreen extends StatefulWidget {
  final String appName;
  final VoidCallback? onGuest;
  final VoidCallback? onSignedIn;
  const _AuthScreen({required this.appName, this.onGuest, this.onSignedIn});

  @override
  State<_AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<_AuthScreen> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  bool signup = false;
  bool busy = false;
  String? error;

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (signup) {
        await Backend.signUp(_email.text, _pass.text);
      } else {
        await Backend.signIn(_email.text, _pass.text);
      }
      if (mounted) widget.onSignedIn?.call();
    } on BackendException catch (e) {
      setState(() => error = e.message);
    } catch (_) {
      setState(() => error = 'مش قادر أوصل للسيرفر دلوقتي');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(widget.appName, style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  const Text('افتح التطبيق وجرّبه على طول، أو سجّل حسابك عشان بياناتك تتحفظ على السيرفر وتفتح من أي جهاز.',
                      style: TextStyle(color: P.muted, fontSize: 13, height: 1.6)),
                  const SizedBox(height: 20),
                  if (widget.onGuest != null) ...[
                    SizedBox(
                      height: 52,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: P.copper,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        onPressed: widget.onGuest,
                        child: const Text('جرّب من غير حساب', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(children: [
                      Expanded(child: Divider(color: P.line)),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text('أو بحساب', style: TextStyle(color: P.muted, fontSize: 12)),
                      ),
                      Expanded(child: Divider(color: P.line)),
                    ]),
                    const SizedBox(height: 14),
                  ],
                  Panel(
                    child: Column(
                      children: [
                        TextField(
                          controller: _email,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(labelText: 'الإيميل', border: OutlineInputBorder()),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _pass,
                          obscureText: true,
                          decoration: const InputDecoration(labelText: 'الباسورد', border: OutlineInputBorder()),
                        ),
                      ],
                    ),
                  ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(error!, style: const TextStyle(color: P.pink, fontSize: 12)),
                    ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 50,
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: P.ink,
                        side: BorderSide(color: P.line2),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: busy ? null : _submit,
                      child: busy
                          ? const SizedBox(
                              width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: P.copper))
                          : Text(signup ? 'إنشاء حساب' : 'دخول', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => signup = !signup),
                    child: Text(signup ? 'عندي حساب بالفعل' : 'ماعنديش حساب، اعمل واحد',
                        style: const TextStyle(color: P.muted)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
