import 'package:material_ui/material_ui.dart';

/// Custom theme extension holding surface, gradient, border, chip, and
/// semantic tokens for Light (White-to-Lavender) and Dark (True Black) themes.
@immutable
class AppColorsExtension extends ThemeExtension<AppColorsExtension> {
  const AppColorsExtension({
    required this.scaffoldBackgroundColor,
    required this.scaffoldGradient,
    required this.cardSurface,
    required this.cardBorder,
    required this.primaryText,
    required this.secondaryText,
    required this.accentGradient,
    required this.accentSolid,
    required this.accentForeground,
    required this.chipBackground,
    required this.chipText,
    required this.errorColor,
    required this.bottomSheetSurface,
    required this.dividerColor,
  });

  final Color scaffoldBackgroundColor;
  final LinearGradient? scaffoldGradient;
  final Color cardSurface;
  final Color cardBorder;
  final Color primaryText;
  final Color secondaryText;
  final LinearGradient accentGradient;
  final Color accentSolid;
  final Color accentForeground;
  final Color chipBackground;
  final Color chipText;
  final Color errorColor;
  final Color bottomSheetSurface;
  final Color dividerColor;

  /// Convenience getter to build full-screen scaffold decoration.
  BoxDecoration get scaffoldDecoration => BoxDecoration(
        color: scaffoldBackgroundColor,
        gradient: scaffoldGradient,
      );

  static const AppColorsExtension light = AppColorsExtension(
    scaffoldBackgroundColor: Color(0xFFFFFFFF),
    scaffoldGradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Color(0xFFFFFFFF),
        Color(0xFFF7F3FF),
        Color(0xFFEAE0FF),
      ],
      stops: [0.0, 0.55, 1.0],
    ),
    cardSurface: Color(0xF2FFFFFF), // #FFFFFF at 95% opacity
    cardBorder: Color(0xFFE5DAFC),
    primaryText: Color(0xFF1A1526),
    secondaryText: Color(0xFF665980),
    accentGradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color(0xFF8B68F4),
        Color(0xFFBFA8FF),
      ],
    ),
    accentSolid: Color(0xFF8B68F4),
    accentForeground: Color(0xFFFFFFFF),
    chipBackground: Color(0xFFF1EAFF),
    chipText: Color(0xFF6B46E5),
    errorColor: Color(0xFFD93855),
    bottomSheetSurface: Color(0xFFFFFFFF),
    dividerColor: Color(0xFFEBE2FF),
  );

  static const AppColorsExtension dark = AppColorsExtension(
    scaffoldBackgroundColor: Color(0xFF000000),
    scaffoldGradient: null,
    cardSurface: Color(0xFF0D0C12),
    cardBorder: Color(0xFF261F38),
    primaryText: Color(0xFFFFFFFF),
    secondaryText: Color(0xFFC7B8F5),
    accentGradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color(0xFF9E7BFF),
        Color(0xFFD2C2FF),
      ],
    ),
    accentSolid: Color(0xFF9E7BFF),
    accentForeground: Color(0xFF000000),
    chipBackground: Color(0xFF1C162B),
    chipText: Color(0xFFD4C4FF),
    errorColor: Color(0xFFFF6B84),
    bottomSheetSurface: Color(0xFF0D0C12),
    dividerColor: Color(0xFF261F38),
  );

  @override
  AppColorsExtension copyWith({
    Color? scaffoldBackgroundColor,
    LinearGradient? scaffoldGradient,
    Color? cardSurface,
    Color? cardBorder,
    Color? primaryText,
    Color? secondaryText,
    LinearGradient? accentGradient,
    Color? accentSolid,
    Color? accentForeground,
    Color? chipBackground,
    Color? chipText,
    Color? errorColor,
    Color? bottomSheetSurface,
    Color? dividerColor,
  }) {
    return AppColorsExtension(
      scaffoldBackgroundColor:
          scaffoldBackgroundColor ?? this.scaffoldBackgroundColor,
      scaffoldGradient: scaffoldGradient ?? this.scaffoldGradient,
      cardSurface: cardSurface ?? this.cardSurface,
      cardBorder: cardBorder ?? this.cardBorder,
      primaryText: primaryText ?? this.primaryText,
      secondaryText: secondaryText ?? this.secondaryText,
      accentGradient: accentGradient ?? this.accentGradient,
      accentSolid: accentSolid ?? this.accentSolid,
      accentForeground: accentForeground ?? this.accentForeground,
      chipBackground: chipBackground ?? this.chipBackground,
      chipText: chipText ?? this.chipText,
      errorColor: errorColor ?? this.errorColor,
      bottomSheetSurface: bottomSheetSurface ?? this.bottomSheetSurface,
      dividerColor: dividerColor ?? this.dividerColor,
    );
  }

  @override
  AppColorsExtension lerp(ThemeExtension<AppColorsExtension>? other, double t) {
    if (other is! AppColorsExtension) return this;
    return AppColorsExtension(
      scaffoldBackgroundColor: Color.lerp(
            scaffoldBackgroundColor,
            other.scaffoldBackgroundColor,
            t,
          ) ??
          scaffoldBackgroundColor,
      scaffoldGradient:
          LinearGradient.lerp(scaffoldGradient, other.scaffoldGradient, t),
      cardSurface: Color.lerp(cardSurface, other.cardSurface, t) ?? cardSurface,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t) ?? cardBorder,
      primaryText: Color.lerp(primaryText, other.primaryText, t) ?? primaryText,
      secondaryText:
          Color.lerp(secondaryText, other.secondaryText, t) ?? secondaryText,
      accentGradient: LinearGradient.lerp(
            accentGradient,
            other.accentGradient,
            t,
          ) ??
          accentGradient,
      accentSolid: Color.lerp(accentSolid, other.accentSolid, t) ?? accentSolid,
      accentForeground:
          Color.lerp(accentForeground, other.accentForeground, t) ??
              accentForeground,
      chipBackground:
          Color.lerp(chipBackground, other.chipBackground, t) ?? chipBackground,
      chipText: Color.lerp(chipText, other.chipText, t) ?? chipText,
      errorColor: Color.lerp(errorColor, other.errorColor, t) ?? errorColor,
      bottomSheetSurface:
          Color.lerp(bottomSheetSurface, other.bottomSheetSurface, t) ??
              bottomSheetSurface,
      dividerColor:
          Color.lerp(dividerColor, other.dividerColor, t) ?? dividerColor,
    );
  }
}

extension AppColorsBuildContext on BuildContext {
  AppColorsExtension get appColors =>
      Theme.of(this).extension<AppColorsExtension>() ??
      AppColorsExtension.light;
}
