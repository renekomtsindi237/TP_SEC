// Jetons de design. Les maquettes Stitch n'ont pas pu être lues (lien privé) : tout est ici,
// à remplacer par les valeurs exportées de Stitch sans toucher aux écrans.
import 'package:flutter/material.dart';

class Tokens {
  static const ink = Color(0xFF1B2433);
  static const accent = Color(0xFF2F6FED);
  static const surface = Color(0xFFF6F7FB);
  static const calcBg = Color(0xFF111418);
  static const calcKey = Color(0xFF23282F);
  static const calcOp = Color(0xFFE08A1E);
  static const radius = 16.0;
}

ThemeData vaultTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: Tokens.accent, brightness: Brightness.light).copyWith(surface: Tokens.surface);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Tokens.surface,
    appBarTheme: const AppBarTheme(backgroundColor: Tokens.surface, foregroundColor: Tokens.ink, elevation: 0),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Tokens.radius)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(Tokens.radius), borderSide: BorderSide.none),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Tokens.radius)),
      ),
    ),
  );
}

ThemeData calculatorTheme() => ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: Tokens.calcBg,
      colorScheme: const ColorScheme.dark(primary: Tokens.calcOp),
    );
