import 'package:flutter/material.dart';

/// Spacing scale used throughout the UI.
abstract final class Insets {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;
}

/// Corner radii used throughout the UI.
abstract final class Radii {
  static const sm = 10.0;
  static const md = 14.0;
  static const lg = 20.0;
  static const xl = 28.0;
  static const pill = 999.0;
}

/// Layout constants.
abstract final class Layout {
  /// Material 3 "expanded" window class: show the permanent side panel.
  static const expandedBreakpoint = 840.0;
  static const sidePanelWidth = 300.0;
  static const sourcesPanelBreakpoint = 1240.0;
  static const sourcesPanelWidth = 320.0;

  /// Readable line length for the conversation column.
  static const contentMaxWidth = 760.0;
}

/// Dark, Gotham-inspired theme: near-black surfaces, gunmetal greys, and a
/// bat-signal yellow accent.
class AppTheme {
  static const signal = Color(0xFFF5C518);
  static const onSignal = Color(0xFF0A0A0A);
  static const night = Color(0xFF08090B);

  /// Kept for call sites that tint shadows/glows with the brand colour.
  static const seed = signal;

  /// Bat-signal beam gradient used for the user bubble and primary actions.
  static const gradient = LinearGradient(
    colors: [Color(0xFFFFE45C), Color(0xFFF5C518), Color(0xFFD9A400)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  /// Night-sky gradient for headers and hero areas.
  static const nightGradient = LinearGradient(
    colors: [Color(0xFF1B1F27), Color(0xFF0E1015), night],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  static ThemeData dark() {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: signal,
          brightness: Brightness.dark,
        ).copyWith(
          primary: signal,
          onPrimary: onSignal,
          primaryContainer: const Color(0xFF3A3010),
          onPrimaryContainer: const Color(0xFFFFE27A),
          secondary: const Color(0xFF9AA4B1),
          onSecondary: onSignal,
          secondaryContainer: const Color(0xFF262A31),
          onSecondaryContainer: const Color(0xFFC9D1DB),
          tertiary: const Color(0xFF7FA7C9),
          surface: night,
          onSurface: const Color(0xFFE6E6E6),
          onSurfaceVariant: const Color(0xFF9CA1AA),
          surfaceContainerLowest: const Color(0xFF050506),
          surfaceContainerLow: const Color(0xFF111317),
          surfaceContainer: const Color(0xFF16181D),
          surfaceContainerHigh: const Color(0xFF1C1F25),
          surfaceContainerHighest: const Color(0xFF262A31),
          outline: const Color(0xFF4A4F58),
          outlineVariant: const Color(0xFF2A2E35),
          error: const Color(0xFFFF5A5F),
          errorContainer: const Color(0xFF4A1518),
          onErrorContainer: const Color(0xFFFFB3B5),
        );
    final base = Typography.material2021(platform: TargetPlatform.android).white
        .apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);
    final textTheme = base.copyWith(
      headlineMedium: base.headlineMedium?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
      ),
      titleLarge: base.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: base.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      titleSmall: base.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      bodyLarge: base.bodyLarge?.copyWith(height: 1.5),
      bodyMedium: base.bodyMedium?.copyWith(fontSize: 15, height: 1.5),
      labelSmall: base.labelSmall?.copyWith(letterSpacing: 0.4),
    );
    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: scheme.outlineVariant),
    );
    return ThemeData(
      colorScheme: scheme,
      brightness: Brightness.dark,
      textTheme: textTheme,
      visualDensity: VisualDensity.standard,
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: TextStyle(color: scheme.onSurface, fontSize: 12),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.onSurface,
          side: BorderSide(color: scheme.outline),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: signal),
      ),
      scaffoldBackgroundColor: night,
      canvasColor: night,
      appBarTheme: const AppBarTheme(
        backgroundColor: night,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      drawerTheme: DrawerThemeData(backgroundColor: scheme.surfaceContainerLow),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainer,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHigh,
        border: fieldBorder,
        enabledBorder: fieldBorder,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: signal, width: 1.2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: signal,
          foregroundColor: onSignal,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? onSignal : null,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? signal : null,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.surfaceContainerHighest,
        contentTextStyle: TextStyle(color: scheme.onSurface),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        selectedColor: signal,
      ),
    );
  }
}
