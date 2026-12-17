import 'package:material_ui/material_ui.dart';

/// Tema de Herrero inspirado en Hefesto, dios griego del fuego, la forja y los
/// herreros: bronce del yunque, oro de las chispas, fuego de la fragua, acero
/// del martillo y el carbón de la fragua en la barra superior.
abstract final class Hefesto {
  static const bronce = Color(0xFFB4642A);
  static const bronceClaro = Color(0xFFF0B467);
  static const bronceOscuro = Color(0xFF6E3A16);
  static const oro = Color(0xFFE0A458);
  static const fuego = Color(0xFFE8480C);
  static const brasa = Color(0xFFFFC93C);
  static const acero = Color(0xFF5E6A72);
  static const carbon = Color(0xFF1E130E);
  static const ceniza = Color(0xFF2B1B14);

  /// Icono de la app (el mismo de los lanzadores), para «Acerca de».
  static const logo = 'assets/branding/hefesto-512.png';

  static ColorScheme scheme(Brightness b) {
    final base = ColorScheme.fromSeed(seedColor: bronce, brightness: b);
    return b == Brightness.light
        ? base.copyWith(
            primary: const Color(0xFF9A4A12),
            onPrimary: Colors.white,
            primaryContainer: const Color(0xFFFFDCC2),
            onPrimaryContainer: const Color(0xFF3A1600),
            secondary: const Color(0xFF7C5A10),
            onSecondary: Colors.white,
            secondaryContainer: const Color(0xFFFFE3A6),
            onSecondaryContainer: const Color(0xFF281900),
            tertiary: const Color(0xFF45555E),
            onTertiary: Colors.white,
            tertiaryContainer: const Color(0xFFD5E3EC),
            onTertiaryContainer: const Color(0xFF0F1D24),
            surface: const Color(0xFFFFF8F3),
          )
        : base.copyWith(
            primary: const Color(0xFFFFB68A),
            onPrimary: const Color(0xFF552100),
            primaryContainer: const Color(0xFF7A3410),
            onPrimaryContainer: const Color(0xFFFFDCC2),
            secondary: oro,
            onSecondary: const Color(0xFF402D00),
            secondaryContainer: const Color(0xFF5C430A),
            onSecondaryContainer: const Color(0xFFFFE3A6),
            tertiary: const Color(0xFFB9C8D1),
            onTertiary: const Color(0xFF23323A),
            tertiaryContainer: const Color(0xFF3B4A52),
            onTertiaryContainer: const Color(0xFFD5E3EC),
            surface: const Color(0xFF17100C),
            surfaceContainerLowest: const Color(0xFF110B08),
            surfaceContainerLow: const Color(0xFF1F1612),
            surfaceContainer: const Color(0xFF241A15),
            surfaceContainerHigh: const Color(0xFF2E231D),
            surfaceContainerHighest: const Color(0xFF3A2D26),
          );
  }

  static ThemeData theme(Brightness b) {
    final cs = scheme(b);
    final dark = b == Brightness.dark;
    return ThemeData(
      colorScheme: cs,
      useMaterial3: true,
      fontFamily: 'Roboto',
      visualDensity: VisualDensity.standard,
      scaffoldBackgroundColor: cs.surface,
      // Barra superior: el carbón de la fragua con letras de bronce y una línea de brasa.
      appBarTheme: AppBarTheme(
        backgroundColor: dark ? const Color(0xFF120B08) : carbon,
        foregroundColor: bronceClaro,
        surfaceTintColor: Colors.transparent,
        iconTheme: const IconThemeData(color: bronceClaro),
        actionsIconTheme: const IconThemeData(color: bronceClaro),
        titleTextStyle: const TextStyle(
            fontFamily: 'Roboto', fontSize: 20, fontWeight: FontWeight.w700, color: bronceClaro, letterSpacing: .3),
        shape: const Border(bottom: BorderSide(color: fuego, width: 2)),
      ),
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
      cardTheme: CardThemeData(
        margin: const EdgeInsets.symmetric(vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: (dark ? oro : bronce).withValues(alpha: .28)),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: dark ? const Color(0xFFC2410C) : fuego,
        foregroundColor: Colors.white,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: dark ? brasa : fuego),
      dividerTheme: DividerThemeData(color: (dark ? oro : bronce).withValues(alpha: .25)),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: ceniza,
        contentTextStyle: TextStyle(color: Color(0xFFF6E3C8)),
        actionTextColor: brasa,
      ),
    );
  }
}
