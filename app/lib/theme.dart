import 'package:flutter/material.dart';

const Color vecnaBrandBlue = Color(0xFF2347E8);
const Color vecnaBlurple = Color(0xFF5865F2);
const Color vecnaBlurpleDark = Color(0xFF4752C4);
const Color vecnaBg = Color(0xFF1E1F22);
const Color vecnaSurface = Color(0xFF2B2D31);
const Color vecnaSurfaceHigh = Color(0xFF313338);
const Color vecnaText = Color(0xFFF2F3F5);
const Color vecnaMuted = Color(0xFFB5BAC1);
const Color vecnaGreen = Color(0xFF23A55A);
const Color vecnaRed = Color(0xFFF23F43);

ThemeData vecnaTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: vecnaBg,
    colorScheme: const ColorScheme.dark(
      primary: vecnaBlurple,
      onPrimary: Colors.white,
      secondary: vecnaGreen,
      surface: vecnaSurface,
      onSurface: vecnaText,
      error: vecnaRed,
    ),
  );

  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: vecnaText,
      displayColor: vecnaText,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFF1E1F22),
      hintStyle: const TextStyle(color: vecnaMuted),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF3A3D44)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: vecnaBlurple, width: 1.6),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: vecnaBlurple,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        textStyle: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Color(0xFF111214),
      contentTextStyle: TextStyle(color: Colors.white),
      behavior: SnackBarBehavior.floating,
    ),
  );
}
