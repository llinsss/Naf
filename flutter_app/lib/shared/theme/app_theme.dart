import 'package:flutter/material.dart';

class NafColors {
  static const green       = Color(0xFF008751); // Nigerian flag green
  static const greenLight  = Color(0xFF4CAF50);
  static const greenDark   = Color(0xFF005C37);
  static const white       = Color(0xFFFFFFFF);
  static const background  = Color(0xFFF5F9F6);
  static const surface     = Color(0xFFFFFFFF);
  static const error       = Color(0xFFD32F2F);
  static const warning     = Color(0xFFF57C00);
  static const textPrimary = Color(0xFF1A1A1A);
  static const textSecond  = Color(0xFF6B7280);
  static const cardBorder  = Color(0xFFE5E7EB);
}

ThemeData nafTheme() => ThemeData(
  useMaterial3: true,
  colorScheme: ColorScheme.fromSeed(
    seedColor: NafColors.green,
    primary:   NafColors.green,
    surface:   NafColors.surface,
    error:     NafColors.error,
  ),
  scaffoldBackgroundColor: NafColors.background,
  appBarTheme: const AppBarTheme(
    backgroundColor: NafColors.green,
    foregroundColor: NafColors.white,
    elevation: 0,
    centerTitle: true,
  ),
  elevatedButtonTheme: ElevatedButtonThemeData(
    style: ElevatedButton.styleFrom(
      backgroundColor: NafColors.green,
      foregroundColor: NafColors.white,
      minimumSize: const Size.fromHeight(52),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
    ),
  ),
  cardTheme: CardTheme(
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: NafColors.cardBorder),
    ),
    color: NafColors.surface,
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: NafColors.white,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: NafColors.cardBorder),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: NafColors.cardBorder),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: NafColors.green, width: 2),
    ),
  ),
  fontFamily: 'Roboto',
);
