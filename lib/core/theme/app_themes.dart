import 'package:material_ui/material_ui.dart';
import '../models/media_models.dart';

class AppPalette {
  // Netflix Cinema Dark
  static const Color cinemaBg = Color(0xFF0A0A0C);
  static const Color cinemaSurface = Color(0xFF141418);
  static const Color cinemaCard = Color(0xFF1D1D24);
  static const Color netflixRed = Color(0xFFE50914);

  // IPTV Obsidian Broadcast
  static const Color iptvBg = Color(0xFF06080D);
  static const Color iptvSurface = Color(0xFF0F141F);
  static const Color iptvAccent = Color(0xFF38BDF8);
  static const Color iptvLive = Color(0xFFEF4444);

  // Hub & Shared
  static const Color hubAccent = Color(0xFFA78BFA);
  static const Color textPrimary = Color(0xFFF5F5F7);
  static const Color textSecondary = Color(0xFF9CA3AF);
  static const Color hairline = Color(0x1FFFFFFF);

  static MusicThemeTokens forMusicStyle(MusicUiStyle style) {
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

  static ThemeData buildBaseTheme() {
    const scheme = ColorScheme.dark(
      surface: cinemaSurface,
      primary: netflixRed,
      secondary: iptvAccent,
      onSurface: textPrimary,
      onPrimary: Colors.white,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: cinemaBg,
      canvasColor: cinemaSurface,
      dividerColor: hairline,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: const Color(0xE62A2A34),
        contentTextStyle: const TextStyle(color: Colors.white, fontSize: 13),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        // Translucent so sheets read as glass over the page behind.
        backgroundColor: Color(0xE614141C),
        modalBackgroundColor: Color(0xE614141C),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: const Color(0xF018181F),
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
