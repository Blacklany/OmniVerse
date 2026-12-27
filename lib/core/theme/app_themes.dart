import 'package:material_ui/material_ui.dart';
import '../models/media_models.dart';

class AppPalette {
  /// Global light/dark switch, set from AppState before the shell
  /// builds. Backgrounds, navigation and Material theme follow it;
  /// media cards keep their dark artwork treatment in both modes.
  static bool lightMode = false;

  // Netflix Cinema Dark / light counterpart
  static Color get cinemaBg =>
      lightMode ? const Color(0xFFF4F4F6) : const Color(0xFF0A0A0C);
  static Color get cinemaSurface =>
      lightMode ? const Color(0xFFFFFFFF) : const Color(0xFF141418);
  static Color get cinemaCard =>
      lightMode ? const Color(0xFFFFFFFF) : const Color(0xFF1D1D24);
  static const Color netflixRed = Color(0xFFE50914);

  // IPTV Obsidian Broadcast
  static Color get iptvBg =>
      lightMode ? const Color(0xFFF2F6FA) : const Color(0xFF06080D);
  static Color get iptvSurface =>
      lightMode ? const Color(0xFFFFFFFF) : const Color(0xFF0F141F);
  static const Color iptvAccent = Color(0xFF38BDF8);
  static const Color iptvLive = Color(0xFFEF4444);

  // Hub & Shared
  static const Color hubAccent = Color(0xFFA78BFA);
  static Color get textPrimary =>
      lightMode ? const Color(0xFF141418) : const Color(0xFFF5F5F7);
  static Color get textSecondary =>
      lightMode ? const Color(0xFF5B6472) : const Color(0xFF9CA3AF);
  static Color get hairline =>
      lightMode ? const Color(0x1F000000) : const Color(0x1FFFFFFF);

  // Generic themed surfaces for cards/sheets/inputs. Dark values match
  // the previously hard-coded hexes so dark mode is unchanged; light
  // values pair with textPrimary/textSecondary above.
  static Color get surface => cinemaSurface;
  static Color get card => cinemaCard;
  static Color get sheetBg =>
      lightMode ? const Color(0xFFFFFFFF) : const Color(0xFF14141C);
  static Color get inputFill =>
      lightMode ? const Color(0xFFEEEEF2) : const Color(0xFF1F1F28);
  static Color get elevated =>
      lightMode ? const Color(0xFFE9E9EE) : const Color(0xFF23232C);
  static Color get dragHandle =>
      lightMode ? const Color(0x42000000) : Colors.white24;
  static Color get trackFill =>
      lightMode ? const Color(0x14000000) : Colors.white10;
  static Color get iptvCard =>
      lightMode ? const Color(0xFFE8EEF6) : const Color(0xFF151C2C);
  // Accent-as-text colors: bright accents read fine on dark but wash
  // out on light surfaces, so light mode uses darkened variants.
  static Color get warningText =>
      lightMode ? const Color(0xFFB45309) : Colors.orangeAccent;
  static Color get amberText =>
      lightMode ? const Color(0xFFB45309) : const Color(0xFFF59E0B);
  static Color get successText =>
      lightMode ? const Color(0xFF15803D) : Colors.greenAccent;
  static Color get iptvInputFill =>
      lightMode ? const Color(0xFFEEEEF2) : const Color(0xFF172033);

  // Unified plain frosted-glass tokens (v1.2.2): backdrop blur +
  // translucent fill + hairline border. Deliberately ordinary
  // frosted glass only -- no liquid-glass simulation.
  static const double frostedRadius = 16;
  static const double frostedBlur = 18;
  static Color get frostedFill => lightMode
      ? Colors.white.withValues(alpha: 0.72)
      : const Color(0xFF141418).withValues(alpha: 0.72);
  static Color get frostedFillStrong => lightMode
      ? Colors.white.withValues(alpha: 0.88)
      : const Color(0xFF1D1D24).withValues(alpha: 0.88);
  static Color get frostedBorder => hairline;

  static MusicThemeTokens forMusicStyle(MusicUiStyle style) {
    final dark = _darkMusicTokens(style);
    if (!lightMode) return dark;
    return MusicThemeTokens(
      style: dark.style,
      background: const Color(0xFFF4F4F6),
      surface: const Color(0xFFFFFFFF),
      elevatedSurface: const Color(0xFFE9E9EE),
      // Darken bright accents (Spotify green / Tidal cyan) so accent
      // text and icons stay legible on light surfaces.
      accent: Color.lerp(dark.accent, Colors.black, 0.3)!,
      accentSoft: Color.lerp(dark.accentSoft, Colors.black, 0.3)!,
      onAccent: dark.onAccent,
      textPrimary: const Color(0xFF141418),
      textSecondary: const Color(0xFF5B6472),
      cardRadius: dark.cardRadius,
      buttonRadius: dark.buttonRadius,
      badgeLabel: dark.badgeLabel,
    );
  }

  static MusicThemeTokens _darkMusicTokens(MusicUiStyle style) {
    switch (style) {
      case MusicUiStyle.spotify:
        return const MusicThemeTokens(
          style: MusicUiStyle.spotify,
          background: Color(0xFF121212),
          surface: Color(0xFF181818),
          elevatedSurface: Color(0xFF282828),
          accent: Color(0xFF1DB954),
          accentSoft: Color(0xFF1ED760),
          onAccent: Color(0xFF000000),
          textPrimary: Color(0xFFFFFFFF),
          textSecondary: Color(0xFFB3B3B3),
          cardRadius: 8,
          buttonRadius: 999,
          badgeLabel: 'Spotify 风格',
        );
      case MusicUiStyle.appleMusic:
        return const MusicThemeTokens(
          style: MusicUiStyle.appleMusic,
          background: Color(0xFF000000),
          surface: Color(0xFF1C1C1E),
          elevatedSurface: Color(0xFF2C2C2E),
          accent: Color(0xFFFA243C),
          accentSoft: Color(0xFFFF4D61),
          onAccent: Color(0xFFFFFFFF),
          textPrimary: Color(0xFFFFFFFF),
          textSecondary: Color(0xFF98989F),
          cardRadius: 14,
          buttonRadius: 14,
          badgeLabel: 'Apple Music 风格',
        );
      case MusicUiStyle.tidal:
        return const MusicThemeTokens(
          style: MusicUiStyle.tidal,
          background: Color(0xFF000000),
          surface: Color(0xFF101012),
          elevatedSurface: Color(0xFF1A1A1E),
          accent: Color(0xFF00FFFF),
          accentSoft: Color(0xFF5CF2F2),
          onAccent: Color(0xFF000000),
          textPrimary: Color(0xFFFFFFFF),
          textSecondary: Color(0xFF8C8C94),
          cardRadius: 4,
          buttonRadius: 6,
          badgeLabel: 'Tidal Hi-Fi 风格',
        );
    }
  }

  static ThemeData buildBaseTheme({bool light = false}) {
    final scheme = light
        ? const ColorScheme.light(
            surface: Color(0xFFFFFFFF),
            primary: netflixRed,
            secondary: iptvAccent,
            onSurface: Color(0xFF141418),
            onPrimary: Colors.white,
          )
        : ColorScheme.dark(
            surface: cinemaSurface,
            primary: netflixRed,
            secondary: iptvAccent,
            onSurface: textPrimary,
            onPrimary: Colors.white,
          );
    return ThemeData(
      useMaterial3: true,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.iOS: OmniPageTransitionsBuilder(),
          TargetPlatform.android: OmniPageTransitionsBuilder(),
          TargetPlatform.macOS: OmniPageTransitionsBuilder(),
        },
      ),
      brightness: light ? Brightness.light : Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: light ? const Color(0xFFF4F4F6) : cinemaBg,
      canvasColor: light ? const Color(0xFFFFFFFF) : cinemaSurface,
      dividerColor: hairline,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: light ? const Color(0xFF141418) : textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: const Color(0xFF2A2A34),
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: light ? const Color(0xFFFFFFFF) : const Color(0xFF14141C),
        modalBackgroundColor:
            light ? const Color(0xFFFFFFFF) : const Color(0xFF14141C),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor:
            light ? const Color(0xFFFFFFFF) : const Color(0xFF18181F),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
    );
  }
}

class MusicThemeTokens {
  const MusicThemeTokens({
    required this.style,
    required this.background,
    required this.surface,
    required this.elevatedSurface,
    required this.accent,
    required this.accentSoft,
    required this.onAccent,
    required this.textPrimary,
    required this.textSecondary,
    required this.cardRadius,
    required this.buttonRadius,
    required this.badgeLabel,
  });

  final MusicUiStyle style;
  final Color background;
  final Color surface;
  final Color elevatedSurface;
  final Color accent;
  final Color accentSoft;
  final Color onAccent;
  final Color textPrimary;
  final Color textSecondary;
  final double cardRadius;
  final double buttonRadius;
  final String badgeLabel;
}

/// Gentle spring curve (v1.2.2): ease-out with a small overshoot so
/// motion settles like a spring instead of stopping dead. Output may
/// exceed 1 slightly -- use for offsets/scales, clamp for opacity.
class OmniSpringCurve extends Curve {
  const OmniSpringCurve();

  @override
  double transformInternal(double t) {
    // easeOutBack with a restrained overshoot (c1 = 1.2).
    const c1 = 1.2;
    const c3 = c1 + 1;
    final u = t - 1;
    return 1 + c3 * u * u * u + c1 * u * u;
  }
}

/// App-wide page transition (v1.2.2): fade + slight rise + settle
/// scale on a spring curve, calmer than the default Cupertino slide.
class OmniPageTransitionsBuilder extends PageTransitionsBuilder {
  const OmniPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final fade = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final spring = CurvedAnimation(
      parent: animation,
      curve: const OmniSpringCurve(),
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: fade,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.03),
          end: Offset.zero,
        ).animate(spring),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.985, end: 1).animate(spring),
          child: child,
        ),
      ),
    );
  }
}
