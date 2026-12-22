import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'theme.dart';

/// Server layer for the portfolio apps.
/// One Supabase project, one table: public.app_data(user_id, app, payload).
class Backend {
  static const String url = 'SUPABASE_URL';
  static const String anonKey = 'SUPABASE_ANON_KEY';

  static bool get configured => url.startsWith('https://') && !url.contains('SUPABASE_URL');

  static Future<void> init() async {
    if (!configured) return;
    await Supabase.initialize(url: url, anonKey: anonKey);
  }

  static SupabaseClient? get _c => configured ? Supabase.instance.client : null;
  static User? get user => _c?.auth.currentUser;
  static bool get signedIn => user != null;

  static Future<void> signUp(String email, String password) async {
    await _c!.auth.signUp(email: email.trim(), password: password);
  }

  static Future<void> signIn(String email, String password) async {
    await _c!.auth.signInWithPassword(email: email.trim(), password: password);
  }

  static Future<void> signOut() async => _c?.auth.signOut();

  /// Reads this user's payload for [app]. Falls back to the device copy.
  static Future<Map<String, dynamic>?> load(String app) async {
    if (signedIn) {
      try {
        final row = await _c!
            .from('app_data')
            .select('payload')
            .eq('user_id', user!.id)
            .eq('app', app)
            .maybeSingle();
        if (row != null && row['payload'] is Map) {
          return Map<String, dynamic>.from(row['payload'] as Map);
        }
        return null;
      } catch (_) {
        // fall through to the local copy
      }
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('data_$app');
    if (raw == null || raw.isEmpty) return null;
    return jsonDecode(raw) as Map<String, dynamic>;
  }

  /// Writes the payload to the server when signed in, and always to the device.
  static Future<void> save(String app, Map<String, dynamic> payload) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('data_$app', jsonEncode(payload));
    if (!signedIn) return;
    try {
      await _c!.from('app_data').upsert(
        {
          'user_id': user!.id,
          'app': app,
          'payload': payload,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        onConflict: 'user_id,app',
      );
    } catch (_) {
      // keep the local copy; the next save retries
    }
  }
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
    );
  }
}

class _AuthScreen extends StatefulWidget {
  final String appName;
  final VoidCallback? onGuest;
  const _AuthScreen({required this.appName, this.onGuest});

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
    } on AuthException catch (e) {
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
                  const Text('سجّل حسابك عشان بياناتك تتحفظ على السيرفر وتفتح من أي جهاز.', style: TextStyle(color: P.muted, fontSize: 13, height: 1.6)),
                  const SizedBox(height: 22),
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
                  if (error != null) Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(error!, style: const TextStyle(color: P.pink, fontSize: 12)),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 50,
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: P.copper, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                      onPressed: busy ? null : _submit,
                      child: Text(signup ? 'إنشاء حساب' : 'دخول', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => signup = !signup),
                    child: Text(signup ? 'عندي حساب بالفعل' : 'ماعنديش حساب، اعمل واحد', style: const TextStyle(color: P.muted)),
                  ),
                  if (widget.onGuest != null)
                    TextButton(
                      onPressed: widget.onGuest,
                      child: const Text('جرّب من غير حساب', style: TextStyle(color: P.copper, fontWeight: FontWeight.w600)),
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
