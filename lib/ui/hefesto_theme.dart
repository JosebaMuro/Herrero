import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Tema de Herrero inspirado en Hefesto, dios griego del fuego y la forja, en
/// versión sobria: casi todo negro o neutro y el bronce solo como acento. El modo
/// por defecto es el oscuro de ahorro, con fondos negro puro (#000): en pantallas
/// OLED/AMOLED los píxeles negros van apagados y así la pantalla gasta menos,
/// para compensar el consumo de los modelos de IA.
abstract final class Hefesto {
  static const bronce = Color(0xFFB07A4E);
  static const bronceSuave = Color(0xFFC9A27E);
  static const brasa = Color(0xFFC4602A);
  static const negro = Color(0xFF000000);

  /// Icono de la app (el mismo de los lanzadores), para «Acerca de».
  static const logo = 'assets/branding/hefesto-512.png';

  static ColorScheme scheme(Brightness b) {
    final base = ColorScheme.fromSeed(seedColor: bronce, brightness: b, dynamicSchemeVariant: DynamicSchemeVariant.neutral);
    return b == Brightness.light
        ? base.copyWith(
            primary: const Color(0xFF7A4A26),
            onPrimary: Colors.white,
            primaryContainer: const Color(0xFFF1E4D9),
            onPrimaryContainer: const Color(0xFF3A2210),
            secondary: const Color(0xFF6B5E54),
            onSecondary: Colors.white,
            secondaryContainer: const Color(0xFFEDE6E0),
            onSecondaryContainer: const Color(0xFF261C15),
            tertiary: const Color(0xFF4E5A61),
            onTertiary: Colors.white,
            tertiaryContainer: const Color(0xFFE2E7EA),
            onTertiaryContainer: const Color(0xFF151D22),
            surface: const Color(0xFFFAF9F8),
            onSurface: const Color(0xFF1E1B19),
            outlineVariant: const Color(0xFFE0D9D3),
          )
        : base.copyWith(
            primary: bronceSuave,
            onPrimary: const Color(0xFF1A1008),
            primaryContainer: const Color(0xFF241A12),
            onPrimaryContainer: const Color(0xFFE6CDB4),
            secondary: const Color(0xFFA89A8E),
            onSecondary: const Color(0xFF1A1410),
            secondaryContainer: const Color(0xFF1C1814),
            onSecondaryContainer: const Color(0xFFDCD1C7),
            tertiary: const Color(0xFF9AA6AD),
            onTertiary: const Color(0xFF111A1F),
            tertiaryContainer: const Color(0xFF161C20),
            onTertiaryContainer: const Color(0xFFD0DADF),
            surface: negro,
            onSurface: const Color(0xFFE4DDD7),
            onSurfaceVariant: const Color(0xFFA79D95),
            surfaceDim: negro,
            surfaceBright: const Color(0xFF1E1B18),
            surfaceContainerLowest: negro,
            surfaceContainerLow: const Color(0xFF080706),
            surfaceContainer: const Color(0xFF0D0B0A),
            surfaceContainerHigh: const Color(0xFF14120F),
            surfaceContainerHighest: const Color(0xFF1C1916),
            outline: const Color(0xFF5A514A),
            outlineVariant: const Color(0xFF2A2420),
            inverseSurface: const Color(0xFFE4DDD7),
            onInverseSurface: const Color(0xFF1E1B19),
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
      canvasColor: cs.surface,
      // Barra superior del color del fondo (negro en oscuro), letras de bronce y un filo fino.
      appBarTheme: AppBarTheme(
        backgroundColor: cs.surface,
        foregroundColor: dark ? bronceSuave : cs.primary,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
            fontFamily: 'Roboto', fontSize: 20, fontWeight: FontWeight.w700, color: dark ? bronceSuave : cs.primary),
        shape: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
      cardTheme: CardThemeData(
        margin: const EdgeInsets.symmetric(vertical: 6),
        color: dark ? negro : cs.surfaceContainerLowest,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: cs.outlineVariant),
        ),
      ),
      // En oscuro los botones rellenos van en tono oscuro: nada de grandes manchas de color encendidas.
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: dark ? cs.primaryContainer : cs.primary,
          foregroundColor: dark ? cs.onPrimaryContainer : cs.onPrimary,
          side: dark ? BorderSide(color: bronce.withValues(alpha: .6)) : null,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: cs.primaryContainer,
        foregroundColor: cs.onPrimaryContainer,
        elevation: dark ? 0 : 2,
      ),
      navigationBarTheme: NavigationBarThemeData(backgroundColor: cs.surface, indicatorColor: cs.primaryContainer),
      dialogTheme: DialogThemeData(backgroundColor: dark ? const Color(0xFF0D0B0A) : null),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: dark ? const Color(0xFF0D0B0A) : null),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: cs.primary),
      dividerTheme: DividerThemeData(color: cs.outlineVariant),
    );
  }
}

/// Aspecto de la app: oscuro de ahorro (por defecto), claro o el del sistema.
enum TemaPref { ahorro, claro, sistema }

class TemaUi extends ChangeNotifier {
  TemaUi._();
  static final instance = TemaUi._();
  static const prefKey = 'ui.tema';

  TemaPref _pref = TemaPref.ahorro;
  TemaPref get pref => _pref;

  ThemeMode get mode => switch (_pref) {
        TemaPref.ahorro => ThemeMode.dark,
        TemaPref.claro => ThemeMode.light,
        TemaPref.sistema => ThemeMode.system,
      };

  Future<void> load() async {
    try {
      final sp = await SharedPreferences.getInstance();
      _pref = TemaPref.values.firstWhere((p) => p.name == sp.getString(prefKey), orElse: () => TemaPref.ahorro);
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setPref(TemaPref p) async {
    if (p == _pref) return;
    _pref = p;
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(prefKey, p.name);
    } catch (_) {}
  }
}
