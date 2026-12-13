import 'package:material_ui/material_ui.dart';

class AppTheme {
  static const Color bg = Color(0xFF0D1117);
  static const Color surface = Color(0xFF151B23);
  static const Color surface2 = Color(0xFF1E2633);
  static const Color border = Color(0xFF263042);
  static const Color ink = Color(0xFFDFE5EE);
  static const Color inkSoft = Color(0xFFB4BFD0);
  static const Color inkMuted = Color(0xFF8390A6);
  static const Color accent = Color(0xFF2DD4BF);
  static const Color accentInk = Color(0xFF071615);
  static const Color accentSoft = Color(0x1E2DD4BF);
  static const Color accentSoftInk = Color(0xFFF2F7FA);
  static const Color danger = Color(0xFFFF8A80);

  static ThemeData darkTheme() {
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: bg,
      colorScheme: const ColorScheme.dark(
        primary: accent,
        onPrimary: accentInk,
        surface: surface,
        onSurface: ink,
        error: danger,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: accent,
        inactiveTrackColor: border,
        thumbColor: accent,
        overlayColor: accent.withValues(alpha: 0.18),
        trackHeight: 4,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.all(Colors.white),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? accent : border,
        ),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
    );
  }
}
