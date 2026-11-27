import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

class C {
  static const cream = Color(0xFFF7F3EA), card = Color(0xFFFFFDF8);
  static const green = Color(0xFF1F4D2B), green2 = Color(0xFF2E6B3A);
  static const gold = Color(0xFFC9A24A), ink = Color(0xFF1A1A1A), grey = Color(0xFF6B6B6B);
}

const greenGradient = LinearGradient(colors: [C.green, C.green2]);

ThemeData buildTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final bg = dark ? const Color(0xFF0F1A12) : C.cream;
  final fg = dark ? const Color(0xFFF2EEE3) : C.ink;
  final base = ThemeData(brightness: b);
  final text = GoogleFonts.interTextTheme(base.textTheme).apply(bodyColor: fg, displayColor: fg);
  return base.copyWith(
    scaffoldBackgroundColor: bg,
    cardColor: dark ? const Color(0xFF17251B) : C.card,
    colorScheme: ColorScheme.fromSeed(
        seedColor: C.green, brightness: b, primary: dark ? C.gold : C.green, surface: bg),
    textTheme: text,
    appBarTheme: AppBarTheme(backgroundColor: bg, elevation: 0, foregroundColor: fg),
  );
}

TextStyle serif(double size, {Color? color, FontWeight w = FontWeight.w600}) =>
    GoogleFonts.playfairDisplay(fontSize: size, fontWeight: w, color: color);
