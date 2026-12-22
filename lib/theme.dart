import 'package:flutter/material.dart';

class P {
  static const paper = Color(0xFFF6F6F4);
  static const paper2 = Color(0xFFEFEFEC);
  static const card = Color(0xFFFFFFFF);
  static const dark = Color(0xFF0F1113);
  static const ink = Color(0xFF0F1113);
  static const ink2 = Color(0xFF1A1D20);
  static const muted = Color(0xFF5C6066);
  static const line = Color(0xFFDFDFDB);
  static const line2 = Color(0xFFC6C6C0);
  static const copper = Color(0xFFB4552A);
  static const copper2 = Color(0xFF8E4220);
  static const wash = Color(0xFFF3E7E0);
  static const onDark = Color(0xFFEDEDEA);
  static const onDarkMuted = Color(0xFF9EA3A8);

  static const teal = Color(0xFF2F6B4F);
  static const purple = Color(0xFF4E4A7A);
  static const pink = Color(0xFFA8493F);
  static const amber = Color(0xFF9A6B22);
  static const blue = Color(0xFF33607F);

  static const lime = wash;
  static const bg = paper;
  static const panel = card;
  static const text = ink;
}

ThemeData buildTheme(Color accent) {
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    fontFamily: 'IBM',
    scaffoldBackgroundColor: P.paper,
    colorScheme: ColorScheme.fromSeed(
      seedColor: accent,
      brightness: Brightness.light,
      primary: P.copper,
      onPrimary: Colors.white,
      secondary: P.wash,
      onSecondary: P.ink,
      surface: P.card,
      onSurface: P.ink,
      error: P.pink,
    ),
    dividerColor: P.line,
    textTheme: const TextTheme(
      headlineLarge: TextStyle(fontWeight: FontWeight.w700, color: P.ink, height: 1.25),
      headlineMedium: TextStyle(fontWeight: FontWeight.w700, color: P.ink, height: 1.25),
      titleLarge: TextStyle(fontWeight: FontWeight.w700, color: P.ink),
      titleMedium: TextStyle(fontWeight: FontWeight.w600, color: P.ink),
      bodyLarge: TextStyle(color: P.ink, height: 1.6),
      bodyMedium: TextStyle(color: P.ink, height: 1.6),
      bodySmall: TextStyle(color: P.muted, height: 1.5),
      labelLarge: TextStyle(fontWeight: FontWeight.w600),
    ),
    pageTransitionsTheme: PageTransitionsTheme(builders: {
      for (final p in TargetPlatform.values) p: const FadeSlideTransitionsBuilder(),
    }),
    appBarTheme: const AppBarTheme(
      backgroundColor: P.paper,
      foregroundColor: P.ink,
      elevation: 0,
      centerTitle: false,
    ),
  );
}

class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? accent;
  final double radius;
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(18), this.accent, this.radius = 10});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: P.card,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: accent ?? P.line),
      ),
      child: child,
    );
  }
}

class TopBar extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool back;
  const TopBar({super.key, required this.title, this.subtitle, this.trailing, this.back = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
      child: Row(
        children: [
          if (back)
            Padding(
              padding: const EdgeInsets.only(left: 10),
              child: IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_forward_rounded, color: P.ink),
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: P.ink)),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(subtitle!, style: const TextStyle(fontSize: 13, color: P.muted)),
                  ),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

String money(num v) {
  final s = v.round().toString();
  final b = StringBuffer();
  for (int i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

class FadeSlideTransitionsBuilder extends PageTransitionsBuilder {
  const FadeSlideTransitionsBuilder();
  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, 0.035), end: Offset.zero).animate(curved),
        child: child,
      ),
    );
  }
}
