import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

class C {
  static const bg = Color(0xFFFFFFFF), card = Color(0xFFFFFFFF), soft = Color(0xFFF5F6FA);
  static const primary = Color(0xFF5B63EE), primary2 = Color(0xFF7A80F5), tint = Color(0xFFEEF0FF);
  static const accent = Color(0xFF8B91FA), ink = Color(0xFF15151A), grey = Color(0xFF6E7080), line = Color(0xFFE6E7EE);
}

const primaryGradient = LinearGradient(colors: [C.primary, C.primary2]);

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final bg = dark ? const Color(0xFF0E0F14) : C.bg;
  final fg = dark ? const Color(0xFFF1F1F5) : C.ink;
  final base = ThemeData(brightness: b);
  final text = GoogleFonts.plusJakartaSansTextTheme(base.textTheme).apply(bodyColor: fg, displayColor: fg);
  return base.copyWith(
    scaffoldBackgroundColor: bg,
    cardColor: dark ? const Color(0xFF181A22) : C.card,
    dividerColor: dark ? const Color(0xFF2A2C36) : C.line,
    colorScheme: ColorScheme.fromSeed(seedColor: C.primary, brightness: b, primary: C.primary, surface: bg),
    textTheme: text,
    appBarTheme: AppBarTheme(backgroundColor: bg, elevation: 0, scrolledUnderElevation: 0, foregroundColor: fg),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: dark ? const Color(0xFF181A22) : C.soft,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
    ),
  );
}

/// Clean geometric sans for headings (screens use big, light-weight titles).
TextStyle heading(double size, {Color? color, FontWeight w = FontWeight.w600}) =>
    GoogleFonts.plusJakartaSans(fontSize: size, fontWeight: w, color: color, letterSpacing: -.4);

/// Surface colours that follow light/dark mode (the fixed C.soft / C.tint are light-only: dark text on them is fine,
/// but theme-coloured text on them became unreadable in dark mode).
extension Surfaces on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
  Color get soft => isDark ? const Color(0xFF22242E) : C.soft;
  Color get tint => isDark ? const Color(0xFF262B4A) : C.tint;
  /// Indigo that stays readable on [tint] in both modes.
  Color get onTint => isDark ? C.accent : C.primary;
}
