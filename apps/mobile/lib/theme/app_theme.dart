import 'package:flutter/material.dart';

/// Colours that Material's ColorScheme has no slot for.
@immutable
class W3Colors extends ThemeExtension<W3Colors> {
  const W3Colors({
    required this.border,
    required this.textSecondary,
    required this.success,
    required this.warning,
    required this.tint,
  });

  final Color border;
  final Color textSecondary;
  final Color success;
  final Color warning;

  /// A quiet wash of the primary colour, behind icons and selected rows.
  final Color tint;

  static W3Colors of(BuildContext context) => Theme.of(context).extension<W3Colors>()!;

  @override
  W3Colors copyWith({Color? border, Color? textSecondary, Color? success, Color? warning, Color? tint}) => W3Colors(
        border: border ?? this.border,
        textSecondary: textSecondary ?? this.textSecondary,
        success: success ?? this.success,
        warning: warning ?? this.warning,
        tint: tint ?? this.tint,
      );

  @override
  W3Colors lerp(W3Colors? other, double t) {
    if (other == null) return this;
    return W3Colors(
      border: Color.lerp(border, other.border, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      tint: Color.lerp(tint, other.tint, t)!,
    );
  }
}

/// The W3Converter palette: warm paper greys and a calm teal, chosen to be easy on the
/// eyes for long reading. Every text colour meets WCAG AA on the surfaces it sits on.
class Palette {
  const Palette._({
    required this.brightness,
    required this.background,
    required this.surface,
    required this.border,
    required this.text,
    required this.textSecondary,
    required this.primary,
    required this.onPrimary,
    required this.success,
    required this.warning,
    required this.error,
    required this.tint,
  });

  final Brightness brightness;
  final Color background;
  final Color surface;
  final Color border;
  final Color text;
  final Color textSecondary;
  final Color primary;
  final Color onPrimary;
  final Color success;
  final Color warning;
  final Color error;
  final Color tint;

  static const light = Palette._(
    brightness: Brightness.light,
    background: Color(0xFFF6F4EF),
    surface: Color(0xFFFFFDF9),
    border: Color(0xFFE2DDD3),
    text: Color(0xFF1E2A32),
    textSecondary: Color(0xFF4E5D68),
    primary: Color(0xFF1F6F78),
    onPrimary: Color(0xFFFFFFFF),
    success: Color(0xFF2E7D52),
    warning: Color(0xFF9A5B13),
    error: Color(0xFFB03A32),
    tint: Color(0xFFE3EEEC),
  );

  static const dark = Palette._(
    brightness: Brightness.dark,
    background: Color(0xFF14181C),
    surface: Color(0xFF1D2228),
    border: Color(0xFF2E353D),
    text: Color(0xFFE4E1DA),
    textSecondary: Color(0xFFA2ABB3),
    primary: Color(0xFF6CC1C1),
    onPrimary: Color(0xFF0F1A1C),
    success: Color(0xFF6FC195),
    warning: Color(0xFFE0A458),
    error: Color(0xFFEE8A80),
    tint: Color(0xFF213236),
  );
}

ThemeData buildTheme(Palette p) {
  final scheme = ColorScheme(
    brightness: p.brightness,
    primary: p.primary,
    onPrimary: p.onPrimary,
    secondary: p.primary,
    onSecondary: p.onPrimary,
    error: p.error,
    onError: p.brightness == Brightness.light ? Colors.white : const Color(0xFF2A0F0C),
    surface: p.surface,
    onSurface: p.text,
    onSurfaceVariant: p.textSecondary,
    outline: p.border,
    outlineVariant: p.border,
    surfaceContainerLowest: p.surface,
    surfaceContainerLow: p.surface,
    surfaceContainer: p.surface,
    surfaceContainerHigh: p.surface,
    surfaceContainerHighest: p.tint,
    primaryContainer: p.tint,
    onPrimaryContainer: p.text,
    secondaryContainer: p.tint,
    onSecondaryContainer: p.text,
  );

  const font = 'Inter';
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: font, brightness: p.brightness);
  final text = base.textTheme.apply(bodyColor: p.text, displayColor: p.text, fontFamily: font).copyWith(
        headlineSmall: TextStyle(fontFamily: font, fontSize: 24, fontWeight: FontWeight.w600, color: p.text, height: 1.25),
        titleLarge: TextStyle(fontFamily: font, fontSize: 22, fontWeight: FontWeight.w600, color: p.text, height: 1.27),
        titleMedium: TextStyle(fontFamily: font, fontSize: 17, fontWeight: FontWeight.w600, color: p.text, height: 1.3),
        titleSmall: TextStyle(fontFamily: font, fontSize: 15, fontWeight: FontWeight.w500, color: p.text, height: 1.3),
        bodyLarge: TextStyle(fontFamily: font, fontSize: 16, fontWeight: FontWeight.w400, color: p.text, height: 1.5),
        bodyMedium: TextStyle(fontFamily: font, fontSize: 14, fontWeight: FontWeight.w400, color: p.textSecondary, height: 1.45),
        bodySmall: TextStyle(fontFamily: font, fontSize: 13, fontWeight: FontWeight.w400, color: p.textSecondary, height: 1.4),
        labelLarge: TextStyle(fontFamily: font, fontSize: 15, fontWeight: FontWeight.w600, height: 1.2),
      );

  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  return base.copyWith(
    scaffoldBackgroundColor: p.background,
    canvasColor: p.background,
    textTheme: text,
    extensions: [
      W3Colors(border: p.border, textSecondary: p.textSecondary, success: p.success, warning: p.warning, tint: p.tint),
    ],
    appBarTheme: AppBarTheme(
      backgroundColor: p.background,
      foregroundColor: p.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text.titleLarge,
    ),
    cardTheme: CardThemeData(
      color: p.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.border)),
    ),
    dividerTheme: DividerThemeData(color: p.border, thickness: 1, space: 1),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: shape,
        textStyle: text.labelLarge,
        backgroundColor: p.primary,
        foregroundColor: p.onPrimary,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: shape,
        textStyle: text.labelLarge,
        foregroundColor: p.text,
        side: BorderSide(color: p.border),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(minimumSize: const Size(48, 48), foregroundColor: p.primary, textStyle: text.labelLarge),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.border)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.border)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.primary, width: 2)),
      labelStyle: TextStyle(color: p.textSecondary),
      hintStyle: TextStyle(color: p.textSecondary),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: p.tint,
      elevation: 0,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontFamily: font,
          fontSize: 13,
          fontWeight: s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
          color: s.contains(WidgetState.selected) ? p.text : p.textSecondary,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(color: s.contains(WidgetState.selected) ? p.primary : p.textSecondary),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: WidgetStatePropertyAll(BorderSide(color: p.border)),
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.tint : p.surface),
        foregroundColor: WidgetStatePropertyAll(p.text),
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: p.text,
      contentTextStyle: TextStyle(fontFamily: font, color: p.background, fontSize: 15),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: p.primary, linearTrackColor: p.tint),
    listTileTheme: ListTileThemeData(iconColor: p.textSecondary, minVerticalPadding: 12),
  );
}
