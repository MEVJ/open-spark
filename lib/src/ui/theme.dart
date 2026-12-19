import 'package:material_ui/material_ui.dart';

/// Neutral surfaces separated by thin lines rather than tints or shadows, and
/// a single accent kept for things that are chosen or can be acted on.
ThemeData appTheme(Brightness brightness) {
  final scheme = brightness == Brightness.light ? _light : _dark;
  final ink = scheme.onSurface;
  final quiet = scheme.onSurfaceVariant;

  TextStyle type(
    double size, {
    FontWeight weight = FontWeight.w400,
    double height = 1.4,
    double spacing = 0,
    Color? color,
  }) => TextStyle(
    fontFamily: 'Inter',
    fontSize: size,
    fontWeight: weight,
    height: height,
    letterSpacing: spacing,
    color: color ?? ink,
  );
  final strong = type(15, weight: FontWeight.w500);

  RoundedRectangleBorder rounded(double radius, [Color? line]) =>
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: line == null ? BorderSide.none : BorderSide(color: line),
      );
  OutlineInputBorder field(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: color, width: width),
      );

  return ThemeData(
    colorScheme: scheme,
    fontFamily: 'Inter',
    scaffoldBackgroundColor: scheme.surface,
    splashFactory: InkRipple.splashFactory,
    textTheme: TextTheme(
      headlineMedium: type(
        26,
        weight: FontWeight.w600,
        height: 1.25,
        spacing: -0.5,
      ),
      titleLarge: type(18, weight: FontWeight.w600, spacing: -0.2),
      titleMedium: type(16, weight: FontWeight.w600, spacing: -0.1),
      titleSmall: strong,
      bodyLarge: type(16, height: 1.55),
      bodyMedium: type(15),
      bodySmall: type(13, color: quiet),
      labelLarge: strong,
      labelMedium: type(13, weight: FontWeight.w500, color: quiet),
      labelSmall: type(12, weight: FontWeight.w500, color: quiet),
    ),
    iconTheme: IconThemeData(size: 22, color: ink),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleSpacing: 4,
      titleTextStyle: type(16, weight: FontWeight.w600, spacing: -0.1),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
    listTileTheme: ListTileThemeData(
      titleTextStyle: strong,
      subtitleTextStyle: type(13, color: quiet),
      iconColor: quiet,
      selectedColor: ink,
      horizontalTitleGap: 12,
      minLeadingWidth: 22,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerLow,
      hintStyle: type(15, color: scheme.outline),
      contentPadding: const EdgeInsets.all(14),
      border: field(scheme.outlineVariant),
      enabledBorder: field(scheme.outlineVariant),
      focusedBorder: field(scheme.primary, 1.5),
      errorBorder: field(scheme.error),
      focusedErrorBorder: field(scheme.error, 1.5),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: rounded(12),
        minimumSize: const Size(64, 48),
        textStyle: type(15, weight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ink,
        shape: rounded(12),
        side: BorderSide(color: scheme.outlineVariant),
        minimumSize: const Size(64, 46),
        textStyle: strong,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: rounded(10),
        textStyle: type(14, weight: FontWeight.w500),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: brightness == Brightness.light
          ? scheme.surfaceContainerLow
          : scheme.surface,
      selectedColor: scheme.primaryContainer,
      side: WidgetStateBorderSide.resolveWith(
        (states) => BorderSide(
          color: states.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.outlineVariant,
        ),
      ),
      shape: rounded(10),
      showCheckmark: false,
      labelStyle: type(14, weight: FontWeight.w500),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
    ),
    switchTheme: SwitchThemeData(
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      // Keeps the thumb the same size on and off.
      thumbIcon: const WidgetStatePropertyAll(
        Icon(Icons.circle, color: Colors.transparent),
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected) ? _accent : scheme.outline,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: scheme.outlineVariant,
      dragHandleSize: const Size(36, 4),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: rounded(18, scheme.outlineVariant),
      titleTextStyle: type(18, weight: FontWeight.w600, spacing: -0.2),
    ),
    drawerTheme: DrawerThemeData(
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(),
      width: 312,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: scheme.inverseSurface,
      contentTextStyle: type(14, color: scheme.onInverseSurface),
      shape: rounded(12),
    ),
  );
}

const _accent = Color(0xFF0F766E);

const _light = ColorScheme(
  brightness: Brightness.light,
  primary: _accent,
  onPrimary: Color(0xFFFFFFFF),
  primaryContainer: Color(0xFFE3F3F0),
  onPrimaryContainer: Color(0xFF0B4F4A),
  secondary: Color(0xFF15191B),
  onSecondary: Color(0xFFFFFFFF),
  error: Color(0xFFB42318),
  onError: Color(0xFFFFFFFF),
  errorContainer: Color(0xFFFDECEA),
  onErrorContainer: Color(0xFF8A1C13),
  surface: Color(0xFFF5F6F5),
  onSurface: Color(0xFF15191B),
  onSurfaceVariant: Color(0xFF596266),
  surfaceContainerLowest: Color(0xFFFFFFFF),
  // Inputs and cards: white, to stand out from the background.
  surfaceContainerLow: Color(0xFFFFFFFF),
  surfaceContainer: Color(0xFFEBEEED),
  surfaceContainerHigh: Color(0xFFE3E8E7),
  surfaceContainerHighest: Color(0xFFDAE0DF),
  outline: Color(0xFF6B7579),
  outlineVariant: Color(0xFFCDD4D3),
  inverseSurface: Color(0xFF23292B),
  onInverseSurface: Color(0xFFF3F5F5),
);

const _dark = ColorScheme(
  brightness: Brightness.dark,
  primary: Color(0xFF5CC8BA),
  onPrimary: Color(0xFF06302C),
  primaryContainer: Color(0xFF143834),
  onPrimaryContainer: Color(0xFFB5EBE3),
  secondary: Color(0xFFECEFEF),
  onSecondary: Color(0xFF15191B),
  error: Color(0xFFFF8A7E),
  onError: Color(0xFF4A0D07),
  errorContainer: Color(0xFF3F1915),
  onErrorContainer: Color(0xFFFFC9C2),
  surface: Color(0xFF101314),
  onSurface: Color(0xFFECEFEF),
  onSurfaceVariant: Color(0xFFA1ABAE),
  surfaceContainerLowest: Color(0xFF0B0D0E),
  surfaceContainerLow: Color(0xFF16191B),
  surfaceContainer: Color(0xFF1B1F21),
  surfaceContainerHigh: Color(0xFF24292B),
  surfaceContainerHighest: Color(0xFF2D3336),
  outline: Color(0xFF788286),
  outlineVariant: Color(0xFF2B3134),
  inverseSurface: Color(0xFFECEFEF),
  onInverseSurface: Color(0xFF15191B),
);
