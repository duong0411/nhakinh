import 'package:flutter/material.dart';

/// Bảng màu: nền sáng dịu, xanh lá đậm làm màu chính, hổ phách làm điểm nhấn.
class AppColors {
  static const mistTop = Color(0xFFE3F0EC);
  static const mistBottom = Color(0xFFF5F8F7);
  static const ink = Color(0xFF14212B);
  static const inkSoft = Color(0xFF4A5A64);
  static const sage = Color(0xFF17695F);
  static const sageDeep = Color(0xFF0F4F48);
  static const amber = Color(0xFFB4610F);
  static const surface = Colors.white;
  static const line = Color(0x1F14212B);
  static const danger = Color(0xFFB42318);
  static const ok = Color(0xFF17744A);
}

class AppTheme {
  /// Font có đủ dấu tiếng Việt, đóng gói trong assets/fonts.
  static const fontFamily = 'BeVietnamPro';

  static ThemeData light() {
    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      fontFamily: fontFamily,
      scaffoldBackgroundColor: AppColors.mistBottom,
      colorScheme: const ColorScheme.light(
        primary: AppColors.sage,
        onPrimary: Colors.white,
        secondary: AppColors.amber,
        onSecondary: Colors.white,
        surface: Colors.white,
        onSurface: AppColors.ink,
        error: AppColors.danger,
      ),
    );

    TextStyle style(double size, FontWeight weight, double height) => TextStyle(
      fontFamily: fontFamily,
      fontSize: size,
      fontWeight: weight,
      height: height,
      letterSpacing: 0,
      color: AppColors.ink,
    );

    // Chiều cao dòng rộng để dấu tiếng Việt không chạm nhau.
    final text = base.textTheme.copyWith(
      displayLarge: style(38, FontWeight.w800, 1.25),
      headlineMedium: style(26, FontWeight.w700, 1.3),
      titleLarge: style(20, FontWeight.w700, 1.35),
      titleMedium: style(17, FontWeight.w600, 1.4),
      titleSmall: style(15, FontWeight.w600, 1.4),
      bodyLarge: style(16, FontWeight.w400, 1.5),
      bodyMedium: style(15, FontWeight.w400, 1.5),
      bodySmall: style(13.5, FontWeight.w400, 1.45),
      labelLarge: style(16, FontWeight.w600, 1.3),
    );

    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: color, width: width),
        );
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );
    const buttonText = TextStyle(
      fontFamily: fontFamily,
      fontWeight: FontWeight.w600,
      fontSize: 16,
    );

    return base.copyWith(
      textTheme: text,
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        errorMaxLines: 2,
        helperMaxLines: 2,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 17,
        ),
        border: border(AppColors.line),
        enabledBorder: border(const Color(0x3D14212B)),
        focusedBorder: border(AppColors.sage, 1.8),
        errorBorder: border(AppColors.danger),
        focusedErrorBorder: border(AppColors.danger, 1.8),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.sage,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(64, 54),
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.sageDeep,
          backgroundColor: Colors.white,
          side: const BorderSide(color: Color(0x5917695F)),
          minimumSize: const Size(64, 54),
          shape: buttonShape,
          textStyle: buttonText,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.sage,
          minimumSize: const Size(48, 48),
          textStyle: buttonText.copyWith(fontSize: 15),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      sliderTheme: const SliderThemeData(
        inactiveTrackColor: Color(0xFFCFE0DB),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.ink,
        contentTextStyle: text.bodyMedium?.copyWith(color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
