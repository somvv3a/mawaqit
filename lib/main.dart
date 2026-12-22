import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'backend.dart';
import 'theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Backend.init();
  runApp(const MawaqitApp());
}

const Map<String, String> kCityApi = {
  'القاهرة': 'Cairo',
  'الجيزة': 'Giza',
  'الإسكندرية': 'Alexandria',
  'المنصورة': 'Mansoura',
  'طنطا': 'Tanta',
  'الزقازيق': 'Zagazig',
  'بنها': 'Banha',
  'أسيوط': 'Asyut',
  'أسوان': 'Aswan',
  'بورسعيد': 'Port Said',
  'الإسماعيلية': 'Ismailia',
  'الغردقة': 'Hurghada',
  'المنيا': 'Minya',
  'دمياط': 'Damietta',
  'الأقصر': 'Luxor',
};

const Map<String, String> kMethods = {
  '5': 'الهيئة المصرية العامة للمساحة',
  '4': 'أم القرى - مكة المكرمة',
  '3': 'رابطة العالم الإسلامي',
  '2': 'الجمعية الإسلامية لأمريكا الشمالية',
};

class Prayer {
  final String name;
  final String time;
  final IconData icon;
  Prayer(this.name, this.time, this.icon);

  DateTime? asDate(DateTime day) {
    final parts = time.split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    return DateTime(day.year, day.month, day.day, h, m);
  }
}

class MawaqitApp extends StatelessWidget {
  const MawaqitApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'مواقيت',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(P.copper),
      home: AuthGate(appName: 'مواقيت', builder: (_) => const HomeScreen()),
      routes: {
        '/settings': (_) => const SettingsScreen(),
      },
      builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
    );
  }
}

class PrayerStore {
  static final PrayerStore instance = PrayerStore._();
  PrayerStore._();

  String city = 'القاهرة';
  String method = '5';
  List<Prayer> prayers = [];
  String hijri = '';
  bool loading = true;
  String? error;

  Future<void> loadPrefs() async {
    final saved = await Backend.load('mawaqit');
    if (saved != null) {
      city = (saved['city'] as String?) ?? 'القاهرة';
      method = (saved['method'] as String?) ?? '5';
      return;
    }
    final p = await SharedPreferences.getInstance();
    city = p.getString('city') ?? 'القاهرة';
    method = p.getString('method') ?? '5';
  }

  Future<void> fetch() async {
    loading = true;
    error = null;
    try {
      final apiCity = kCityApi[city] ?? 'Cairo';
      final url = Uri.parse('https://api.aladhan.com/v1/timingsByCity?city=$apiCity&country=Egypt&method=$method');
      final res = await http.get(url).timeout(const Duration(seconds: 15));
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final data = body['data'] as Map<String, dynamic>;
      final t = data['timings'] as Map<String, dynamic>;
      String cut(String k) => (t[k] as String).split(' ').first;
      prayers = [
        Prayer('الفجر', cut('Fajr'), Icons.nightlight_round),
        Prayer('الشروق', cut('Sunrise'), Icons.wb_twilight_rounded),
        Prayer('الظهر', cut('Dhuhr'), Icons.wb_sunny_rounded),
        Prayer('العصر', cut('Asr'), Icons.sunny_snowing),
        Prayer('المغرب', cut('Maghrib'), Icons.wb_twilight),
        Prayer('العشاء', cut('Isha'), Icons.dark_mode_rounded),
      ];
      final hij = data['date']['hijri'] as Map<String, dynamic>;
      hijri = '${hij['day']} ${hij['month']['ar']} ${hij['year']} هـ';
      await _cache();
    } catch (e) {
      error = 'مش قادر أجيب المواقيت دلوقتي - دي آخر مواقيت محفوظة';
      await _restore();
    }
    loading = false;
  }

  Future<void> _cache() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('cache_$city', jsonEncode({
      'p': prayers.map((e) => [e.name, e.time]).toList(),
      'h': hijri,
    }));
  }

  Future<void> _restore() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('cache_$city');
    if (raw == null) return;
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final icons = [Icons.nightlight_round, Icons.wb_twilight_rounded, Icons.wb_sunny_rounded, Icons.sunny_snowing, Icons.wb_twilight, Icons.dark_mode_rounded];
    prayers = (j['p'] as List).asMap().entries.map((e) {
      final row = e.value as List;
      return Prayer(row[0] as String, row[1] as String, icons[e.key]);
    }).toList();
    hijri = j['h'] as String;
  }

  Prayer? get next {
    final now = DateTime.now();
    for (final p in prayers) {
      final d = p.asDate(now);
      if (d != null && d.isAfter(now)) return p;
    }
    return prayers.isEmpty ? null : prayers.first;
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final store = PrayerStore.instance;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _boot();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _boot() async {
    await store.loadPrefs();
    await store.fetch();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  String get _countdown {
    final n = store.next;
    if (n == null) return '--:--:--';
    final now = DateTime.now();
    var target = n.asDate(now);
    if (target == null) return '--:--:--';
    if (!target.isAfter(now)) target = target.add(const Duration(days: 1));
    final d = target.difference(now);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: store.loading
            ? const Center(child: CircularProgressIndicator(color: P.purple))
            : ListView(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('مواقيت الصلاة', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                            Text(store.hijri.isEmpty ? ' ' : store.hijri, style: const TextStyle(color: P.muted, fontSize: 13)),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(color: P.panel, borderRadius: BorderRadius.circular(12), border: Border.all(color: P.line)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.location_on_rounded, size: 16, color: P.purple),
                            const SizedBox(width: 4),
                            Text(store.city, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () async {
                          await Navigator.of(context).pushNamed('/settings');
                          await _boot();
                        },
                        icon: const Icon(Icons.tune_rounded, color: P.muted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  NextCard(countdown: _countdown, next: store.next),
                  const SizedBox(height: 18),
                  ...store.prayers.map((p) => _row(p)),
                  if (store.error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(store.error!, style: const TextStyle(color: P.amber, fontSize: 12)),
                    ),
                  const SizedBox(height: 12),
                  Panel(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline_rounded, size: 16, color: P.muted),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'طريقة الحساب: ${kMethods[store.method] ?? kMethods['5']}',
                            style: const TextStyle(color: P.muted, fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _row(Prayer p) {
    final isNext = store.next?.name == p.name;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: isNext ? P.wash : P.panel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: isNext ? P.copper : P.line, width: isNext ? 1.4 : 1),
        ),
        child: Row(
          children: [
            Icon(p.icon, size: 19, color: isNext ? P.copper : P.muted),
            const SizedBox(width: 12),
            Text(p.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            const Spacer(),
            Text(p.time, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: isNext ? P.copper2 : P.text)),
            if (isNext) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: P.copper, borderRadius: BorderRadius.circular(99)),
                child: const Text('القادمة', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFF06101C))),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class NextCard extends StatelessWidget {
  final String countdown;
  final Prayer? next;
  const NextCard({super.key, required this.countdown, required this.next});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          colors: [P.wash, P.paper2],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        border: Border.all(color: P.line2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('الصلاة القادمة', style: TextStyle(color: P.muted, fontSize: 13)),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(next?.name ?? '-', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, height: 1.1)),
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(next?.time ?? '', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: P.purple)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(color: P.bg.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(14)),
            child: Row(
              children: [
                const Icon(Icons.timer_outlined, size: 18, color: P.teal),
                const SizedBox(width: 8),
                const Text('باقي', style: TextStyle(color: P.muted, fontSize: 13)),
                const SizedBox(width: 8),
                Text(countdown, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 1.2)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String city = PrayerStore.instance.city;
  String method = PrayerStore.instance.method;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: P.bg,
        title: const Text('الإعدادات', style: TextStyle(fontWeight: FontWeight.w800)),
        leading: IconButton(icon: const Icon(Icons.arrow_forward_rounded), onPressed: () => Navigator.of(context).maybePop()),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
        children: [
          const Text('المدينة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: kCityApi.keys.map((c) {
              final on = c == city;
              return GestureDetector(
                onTap: () => setState(() => city = c),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: BoxDecoration(
                    color: on ? P.wash : P.panel,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: on ? P.copper : P.line),
                  ),
                  child: Text(c, style: TextStyle(fontWeight: FontWeight.w700, color: on ? P.text : P.muted)),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 24),
          const Text('طريقة الحساب', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          ...kMethods.entries.map((e) {
            final on = e.key == method;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GestureDetector(
                onTap: () => setState(() => method = e.key),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  decoration: BoxDecoration(
                    color: on ? P.wash : P.panel,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: on ? P.copper : P.line),
                  ),
                  child: Row(
                    children: [
                      Icon(on ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, size: 18, color: on ? P.copper : P.muted),
                      const SizedBox(width: 10),
                      Expanded(child: Text(e.value, style: TextStyle(fontWeight: FontWeight.w600, color: on ? P.text : P.muted))),
                    ],
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 20),
          SizedBox(
            height: 50,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: P.copper, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              onPressed: () async {
                await Backend.save('mawaqit', {'city': city, 'method': method});
                PrayerStore.instance.city = city;
                PrayerStore.instance.method = method;
                if (mounted) Navigator.of(context).pop();
              },
              child: const Text('حفظ', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ),
          ),
        ],
      ),
    );
  }
}
