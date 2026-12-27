import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'cached_artwork_image.dart';
import '../core/models/media_models.dart';
import '../core/services/app_state.dart';
import '../core/theme/app_themes.dart';

/// Whether the mini player / audiobook bar is currently shown above the
/// bottom navigation bar. Mirrors [GlobalMiniPlayer]'s visibility rules.
bool miniPlayerVisible(AppState state) {
  final isBook = state.isAudiobookPlaying ||
      (state.activeListeningBook != null && !state.isMusicPlaying);
  final bookBar = isBook &&
      state.activeListeningBook != null &&
      state.currentSection == AppSection.novels;
  final musicBar = state.activeTrack != null &&
      state.currentSection == AppSection.music &&
      !state.miniPlayerHidden;
  return bookBar || musicBar;
}

/// Bottom content inset for the five shell pages: the overlay navigation
/// bar (64 + safe area) plus the mini player bar (58 + 8 margin) only
/// while it is visible, plus a normal 16 content margin. Replaces the
/// fixed 150 left over from the floating glass capsule era.
/// Wide screens (iPad) use the top floating capsule nav instead of
/// the bottom bar (v1.2.2).
bool isWideShell(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= 760;

double shellBottomContentInset(BuildContext context, AppState state) {
  if (isWideShell(context)) {
    // No bottom bar on wide screens; only the mini player floats.
    return (miniPlayerVisible(state) ? 74 : 0) +
        MediaQuery.paddingOf(context).bottom +
        16;
  }
  return 64 +
      MediaQuery.paddingOf(context).bottom +
      (miniPlayerVisible(state) ? 66 : 0) +
      16;
}

/// Unified plain frosted-glass card (v1.2.2): backdrop blur +
/// translucent fill + hairline border, one radius everywhere.
/// Ordinary frosted glass only -- no liquid-glass simulation.
class FrostedCard extends StatelessWidget {
  const FrostedCard({
    super.key,
    required this.child,
    this.radius = AppPalette.frostedRadius,
    this.padding,
    this.margin,
    this.strong = false,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: AppPalette.frostedBlur,
            sigmaY: AppPalette.frostedBlur,
          ),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: strong
                  ? AppPalette.frostedFillStrong
                  : AppPalette.frostedFill,
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: AppPalette.frostedBorder),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Follow-the-finger press feedback (v1.2.2): scales down while the
/// finger is down and springs back on release. Uses a [Listener] so
/// it never steals the child's own tap/long-press gestures.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, this.scale = 0.965});

  final Widget child;
  final double scale;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => setState(() => _down = true),
      onPointerUp: (_) => setState(() => _down = false),
      onPointerCancel: (_) => setState(() => _down = false),
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: const Duration(milliseconds: 180),
        curve: const OmniSpringCurve(),
        child: widget.child,
      ),
    );
  }
}

/// Procedural cinematic poster/cover artwork that always looks crisp offline & online.
class ProceduralArtwork extends StatelessWidget {
  const ProceduralArtwork({
    super.key,
    required this.title,
    required this.paletteStart,
    required this.paletteEnd,
    this.subtitle,
    this.icon = Icons.movie_filter_rounded,
    this.imageUrl,
    this.borderRadius = 12,
    this.showTitle = true,
    this.accentHex = 0xFFE50914,
  });

  final String title;
  final String? subtitle;
  final int paletteStart;
  final int paletteEnd;
  final int accentHex;
  final IconData icon;
  final String? imageUrl;
  final double borderRadius;
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(paletteStart), Color(paletteEnd)],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            right: -24,
            top: -24,
            child: Container(
              width: 110,
              height: 110,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Color(accentHex).withValues(alpha: 0.28),
              ),
            ),
          ),
          Positioned(
            left: -18,
            bottom: -18,
            child: Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.06),
              ),
            ),
          ),
          if (showTitle)
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Icon(icon, color: Colors.white.withValues(alpha: 0.78), size: 20),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                          shadows: [
                            Shadow(color: Colors.black54, blurRadius: 8),
                          ],
                        ),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.75),
                            fontSize: 10.5,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            )
          else
            Center(
              child: Icon(
                icon,
                color: Colors.white.withValues(alpha: 0.85),
                size: 26,
              ),
            ),
        ],
      ),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: (imageUrl != null && imageUrl!.startsWith('http'))
          ? CachedArtworkImage(
              url: imageUrl,
              fit: BoxFit.cover,
              cacheWidth: 360,
              fallback: fallback,
            )
          : fallback,
    );
  }
}

class QualityBadge extends StatelessWidget {
  const QualityBadge({
    super.key,
    required this.label,
    this.color = const Color(0xFFE50914),
    this.filled = false,
  });

  final String label;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    // Bright accent colors (amber/cyan/green) wash out as text on
    // light surfaces; darken unfilled badges in light mode.
    final ink = AppPalette.lightMode && !filled
        ? Color.lerp(color, Colors.black, 0.38)!
        : color;
    return Container(
      constraints: const BoxConstraints(maxWidth: 92),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: BoxDecoration(
        color: filled ? color : ink.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: filled ? color : ink.withValues(alpha: 0.55),
          width: 0.8,
        ),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: filled ? Colors.black : ink,
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

/// Unified poster card for all four movie ecosystems (v1.2.1,
/// Netflix-clean): 9pt-radius artwork on top, 13pt title and 11pt
/// subtitle below it (never baked into the artwork), optional corner
/// badge. Grid cells using it keep childAspectRatio 0.58 so the
/// artwork stays ~2:3 after the two text lines.
class PosterCard extends StatelessWidget {
  const PosterCard({
    super.key,
    required this.title,
    this.subtitle = '',
    this.imageUrl,
    this.paletteStart = 0xFF1E293B,
    this.paletteEnd = 0xFF0F172A,
    this.accentHex = 0xFFE50914,
    this.badgeLabel,
    this.onTap,
    this.onLongPress,
    this.heroTag,
  });

  final String title;
  final String subtitle;
  final String? imageUrl;
  final int paletteStart;
  final int paletteEnd;
  final int accentHex;
  final String? badgeLabel;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Unique-per-instance Hero tag for the poster -> detail flight.
  /// Must differ between rows showing the same title.
  final String? heroTag;

  static const double radius = 9;

  @override
  Widget build(BuildContext context) {
    final artwork = Stack(
              fit: StackFit.expand,
              children: [
                ProceduralArtwork(
                  title: title,
                  paletteStart: paletteStart,
                  paletteEnd: paletteEnd,
                  accentHex: accentHex,
                  imageUrl: imageUrl,
                  borderRadius: radius,
                  showTitle: false,
                ),
                // No-cover placeholder: big title initial over the
                // gradient (never a guessed/mismatched cover).
                if (imageUrl == null || !imageUrl!.startsWith('http'))
                  Center(
                    child: Text(
                      title.trim().isEmpty ? '影' : title.trim().characters.first,
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                if (badgeLabel != null && badgeLabel!.isNotEmpty)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: QualityBadge(
                      label: badgeLabel!,
                      color: AppPalette.netflixRed,
                      filled: true,
                    ),
                  ),
              ],
            );
    return PressScale(
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: heroTag == null
                  ? artwork
                  : Hero(tag: heroTag!, child: artwork),
            ),
            const SizedBox(height: 6),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppPalette.textPrimary,
            ),
          ),
          if (subtitle.isNotEmpty)
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: AppPalette.textSecondary,
              ),
            )
            else
              const SizedBox(height: 14),
          ],
        ),
      ),
    );
  }
}

/// Unified detail-page backdrop header for all four ecosystems
/// (v1.2.1): full-width artwork, one shared bottom gradient, badges /
/// title / meta overlaid at the bottom-left. The gradient always
/// lands on near-black so the white title stays readable in light
/// mode too (no black-on-black, no white-on-white).
class DetailBackdropHeader extends StatelessWidget {
  const DetailBackdropHeader({
    super.key,
    required this.title,
    this.subtitle = '',
    this.imageUrl,
    this.paletteStart = 0xFF1E293B,
    this.paletteEnd = 0xFF0F172A,
    this.badges = const [],
    this.onClose,
    this.height = 264,
    this.heroTag,
  });

  final String title;
  final String subtitle;
  final String? imageUrl;
  final int paletteStart;
  final int paletteEnd;

  /// (label, color, filled) badge tuples shown above the title.
  final List<(String, Color, bool)> badges;
  final VoidCallback? onClose;
  final double height;

  /// Matching [PosterCard.heroTag] for the poster -> detail flight.
  final String? heroTag;

  @override
  Widget build(BuildContext context) {
    final header = Container(
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(paletteStart), Color(paletteEnd)],
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          if (imageUrl != null && imageUrl!.startsWith('http'))
            Positioned.fill(
              child: CachedArtworkImage(
                url: imageUrl,
                fit: BoxFit.cover,
                cacheWidth: 900,
                fallback: const SizedBox.shrink(),
              ),
            )
          else
            Positioned(
              right: 18,
              top: 18,
              child: Icon(
                Icons.movie_rounded,
                size: 64,
                color: Colors.white.withValues(alpha: 0.22),
              ),
            ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.35),
                    const Color(0xF20A0A0C),
                  ],
                  stops: const [0.35, 0.72, 1.0],
                ),
              ),
            ),
          ),
          if (onClose != null)
            Positioned(
              right: 16,
              top: 14,
              child: IconButton.filledTonal(
                onPressed: onClose,
                icon: const Icon(Icons.close_rounded),
              ),
            ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (badges.isNotEmpty) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final (label, color, filled) in badges)
                        if (label.isNotEmpty)
                          QualityBadge(
                            label: label,
                            color: color,
                            filled: filled,
                          ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    height: 1.15,
                    color: Colors.white,
                  ),
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.78),
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
    if (heroTag == null) return header;
    return Hero(tag: heroTag!, child: header);
  }
}

/// Floating mini-player bar. The music bar only shows inside the music
/// section and the audiobook bar only inside novels — playback keeps
/// running in the background, the bar just does not follow the user
/// across every page.
class GlobalMiniPlayer extends StatelessWidget {
  const GlobalMiniPlayer({
    super.key,
    required this.state,
    required this.onTapMusic,
    required this.onTapBook,
  });

  final AppState state;
  final VoidCallback onTapMusic;
  final VoidCallback onTapBook;

  @override
  Widget build(BuildContext context) {
    final isBook = state.isAudiobookPlaying ||
        (state.activeListeningBook != null && !state.isMusicPlaying);
    final tokens = AppPalette.forMusicStyle(state.musicUiStyle);

    if (isBook &&
        state.activeListeningBook != null &&
        state.currentSection == AppSection.novels) {
      final book = state.activeListeningBook!;
      final chapTitle = book.chapters.isNotEmpty &&
              state.activeListeningChapterIndex < book.chapters.length
          ? book.chapters[state.activeListeningChapterIndex].title
          : '听书中';
      return _buildBar(
        context,
        title: book.title,
        subtitle: '听书 · $chapTitle',
        paletteStart: book.paletteStart,
        paletteEnd: book.paletteEnd,
        accent: const Color(0xFFF59E0B),
        isPlaying: state.isAudiobookPlaying,
        progress: book.readProgress,
        icon: Icons.headphones_rounded,
        onTap: onTapBook,
        onPlayPause: state.toggleAudiobookPlayPause,
        onTrailing: state.dismissAudiobook,
        trailingIcon: Icons.close_rounded,
      );
    }

    final track = state.activeTrack;
    if (track == null ||
        state.currentSection != AppSection.music ||
        state.miniPlayerHidden) {
      return const SizedBox.shrink();
    }
    final progress = state.musicDuration.inSeconds > 0
        ? (state.musicPosition.inSeconds / state.musicDuration.inSeconds)
              .clamp(0.0, 1.0)
        : 0.0;

    return _buildBar(
      context,
      title: track.title,
      subtitle: '${track.artist} · ${state.actualQualityLabel.isEmpty ? track.sourcePluginName : state.actualQualityLabel}',
      paletteStart: track.paletteStart,
      paletteEnd: track.paletteEnd,
      accent: tokens.accent,
      isPlaying: state.isMusicPlaying,
      progress: progress,
      icon: Icons.music_note_rounded,
      onTap: onTapMusic,
      onPlayPause: state.toggleMusicPlayPause,
      onTrailing: state.skipNextTrack,
      trailingIcon: Icons.skip_next_rounded,
      onClose: state.hideMiniPlayer,
    );
  }

  Widget _buildBar(
    BuildContext context, {
    required String title,
    required String subtitle,
    required int paletteStart,
    required int paletteEnd,
    required Color accent,
    required bool isPlaying,
    required double progress,
    required IconData icon,
    required VoidCallback onTap,
    required VoidCallback onPlayPause,
    required VoidCallback onTrailing,
    required IconData trailingIcon,
    VoidCallback? onClose,
  }) {
    return PressScale(
      scale: 0.985,
      child: GestureDetector(
        onTap: onTap,
        child: FrostedCard(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          strong: true,
          child: SizedBox(
            height: 58,
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 2.2,
                      backgroundColor: AppPalette.trackFill,
                      valueColor: AlwaysStoppedAnimation<Color>(accent),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 40,
                          height: 40,
                          child: ProceduralArtwork(
                            title: title,
                            paletteStart: paletteStart,
                            paletteEnd: paletteEnd,
                            icon: icon,
                            borderRadius: 9,
                            showTitle: false,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppPalette.textPrimary,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: AppPalette.textSecondary,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (state.hasSleepTimer)
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: Icon(
                              Icons.bedtime_rounded,
                              size: 16,
                              color: accent,
                            ),
                          ),
                        IconButton(
                          onPressed: onPlayPause,
                          icon: state.isBufferingMusic && !isPlaying
                              ? SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.4,
                                    color: accent,
                                  ),
                                )
                              : Icon(
                                  isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  color: AppPalette.textPrimary,
                                  size: 26,
                                ),
                        ),
                        IconButton(
                          onPressed: onTrailing,
                          icon: Icon(trailingIcon, color: AppPalette.textSecondary, size: 24),
                        ),
                        if (onClose != null)
                          IconButton(
                            tooltip: '隐藏播放条',
                            onPressed: onClose,
                            icon: Icon(
                              Icons.close_rounded,
                              color: AppPalette.textSecondary,
                              size: 20,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
          ),
        ),
      ),
    );
  }
}

void showSleepTimerSheet(BuildContext context, AppState state) {
  const options = [0, 15, 30, 45, 60, 90];
  showModalBottomSheet<void>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.bedtime_rounded, color: AppPalette.lightMode ? const Color(0xFF7C3AED) : const Color(0xFFA78BFA)),
                const SizedBox(width: 8),
                const Text(
                  '定时关闭（音乐 / 听书）',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                if (state.hasSleepTimer)
                  Text(
                    '剩余 ${(state.sleepTimerRemainingSeconds / 60).ceil()} 分钟',
                    style: TextStyle(color: AppPalette.lightMode ? const Color(0xFF7C3AED) : const Color(0xFFA78BFA), fontSize: 12),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: options.map((min) {
                final label = min == 0 ? '关闭定时' : '$min 分钟';
                return ChoiceChip(
                  label: Text(label),
                  selected: min == 0 ? !state.hasSleepTimer : state.sleepTimerMinutes == min,
                  onSelected: (_) {
                    state.setSleepTimerMinutes(min);
                    Navigator.pop(ctx);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          min == 0 ? '已关闭睡眠定时' : '将在 $min 分钟后自动暂停播放',
                        ),
                      ),
                    );
                  },
                );
              }).toList(),
            ),
          ],
        ),
      ),
    ),
  );
}

void showGlobalSearchSheet(
  BuildContext context,
  AppState state, {
  required void Function(MediaTitle) onOpenMovie,
  required void Function(MusicTrack) onOpenTrack,
  required void Function(BookItem) onOpenBook,
  required void Function(IptvChannel) onOpenChannel,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _GlobalSearchSheet(
      state: state,
      onOpenMovie: onOpenMovie,
      onOpenTrack: onOpenTrack,
      onOpenBook: onOpenBook,
      onOpenChannel: onOpenChannel,
    ),
  );
}

class _GlobalSearchSheet extends StatefulWidget {
  const _GlobalSearchSheet({
    required this.state,
    required this.onOpenMovie,
    required this.onOpenTrack,
    required this.onOpenBook,
    required this.onOpenChannel,
  });

  final AppState state;
  final void Function(MediaTitle) onOpenMovie;
  final void Function(MusicTrack) onOpenTrack;
  final void Function(BookItem) onOpenBook;
  final void Function(IptvChannel) onOpenChannel;

  @override
  State<_GlobalSearchSheet> createState() => _GlobalSearchSheetState();
}

class _GlobalSearchSheetState extends State<_GlobalSearchSheet> {
  String _q = '';
  List<MediaTitle> _onlineMovies = const [];
  List<MusicTrack> _onlineTracks = const [];
  bool _searchingOnline = false;
  String? _onlineError;

  Future<void> _searchOnline() async {
    final q = _q.trim();
    if (q.isEmpty) return;
    setState(() { _searchingOnline = true; _onlineError = null; });
    final errors = <String>[];
    var movies = const <MediaTitle>[];
    var tracks = const <MusicTrack>[];
    await Future.wait([
      () async {
        try {
          final outcome = await widget.state.searchMovies(q);
          movies = outcome.results;
          if (outcome.error != null) errors.add('影视：${outcome.error}');
        } catch (e) {
          errors.add('影视：$e');
        }
      }(),
      () async {
        try {
          tracks = await widget.state.searchMusic(q);
        } catch (e) {
          errors.add('音乐：$e');
        }
      }(),
    ]);
    if (!mounted) return;
    setState(() {
      _searchingOnline = false;
      _onlineMovies = movies;
      _onlineTracks = tracks;
      _onlineError = errors.isEmpty ? null : errors.join('；');
    });
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final localMovies = widget.state.mediaCatalog.where(
      (m) =>
          q.isNotEmpty &&
          (m.title.toLowerCase().contains(q) ||
              m.originalTitle.toLowerCase().contains(q)),
    );
    final movies = <String, MediaTitle>{
      for (final m in _onlineMovies) m.id: m,
      for (final m in localMovies) m.id: m,
    }.values.toList();
    final playlistTracks = widget.state.playlists.expand((p) => p.tracks);
    final localTracks = [...widget.state.tracks, ...playlistTracks].where(
      (t) =>
          q.isNotEmpty &&
          (t.title.toLowerCase().contains(q) ||
              t.artist.toLowerCase().contains(q)),
    );
    final tracks = <String, MusicTrack>{
      for (final t in _onlineTracks) t.id: t,
      for (final t in localTracks) t.id: t,
    }.values.toList();
    final books = widget.state.books.where(
      (b) =>
          q.isNotEmpty &&
          (b.title.toLowerCase().contains(q) ||
              b.author.toLowerCase().contains(q)),
    );
    final channels = widget.state.iptvChannels.where(
      (c) =>
          q.isNotEmpty &&
          (c.name.toLowerCase().contains(q) ||
              c.group.toLowerCase().contains(q)),
    );

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.84,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _q = v),
              onSubmitted: (_) => _searchOnline(),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: '搜索影视/音乐（在线）与书架/频道（本地），回车在线搜索…',
                prefixIcon: const Icon(Icons.search_rounded),
                filled: true,
                fillColor: AppPalette.inputFill,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              children: [
                if (_q.trim().isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      '输入关键词后回车：影视走你添加的片库插件在线搜索，音乐走你添加的音乐插件在线搜索；书架与 IPTV 频道搜本地已添加内容。没加插件时先到各页插件管理添加。',
                      style: TextStyle(color: AppPalette.textSecondary, height: 1.55),
                    ),
                  ),
                if (_searchingOnline)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Row(children: [
                      const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 10),
                      Text('在线搜索中…', style: TextStyle(color: AppPalette.textSecondary)),
                    ]),
                  ),
                if (_onlineError != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(_onlineError!,
                        style: TextStyle(color: AppPalette.warningText, height: 1.45, fontSize: 12)),
                  ),
                if (_q.trim().isNotEmpty &&
                    !_searchingOnline &&
                    movies.isEmpty &&
                    tracks.isEmpty &&
                    books.isEmpty &&
                    channels.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Text('没有结果。按回车可在线搜影视与音乐；小说需先导入书源，频道需先添加 IPTV 订阅。',
                        style: TextStyle(color: AppPalette.textSecondary, height: 1.5)),
                  ),
                if (movies.isNotEmpty) ...[
                  _sectionLabel('影视 (${movies.length})', AppPalette.netflixRed),
                  ...movies.take(4).map(
                    (m) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: SizedBox(
                        width: 44,
                        height: 44,
                        child: ProceduralArtwork(
                          title: m.title,
                          paletteStart: m.paletteStart,
                          paletteEnd: m.paletteEnd,
                          showTitle: false,
                          icon: Icons.movie_rounded,
                        ),
                      ),
                      title: Text(m.title),
                      subtitle: Text('${m.year > 0 ? m.year : ''} ${m.isSeries ? '剧集' : '电影'} · ${m.sourceAddon}'),
                      onTap: () {
                        Navigator.pop(context);
                        widget.onOpenMovie(m);
                      },
                    ),
                  ),
                ],
                if (tracks.isNotEmpty) ...[
                  _sectionLabel('音乐 (${tracks.length})', AppPalette.successText),
                  ...tracks.take(4).map(
                    (t) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: SizedBox(
                        width: 44,
                        height: 44,
                        child: ProceduralArtwork(
                          title: t.title,
                          paletteStart: t.paletteStart,
                          paletteEnd: t.paletteEnd,
                          showTitle: false,
                          icon: Icons.music_note_rounded,
                        ),
                      ),
                      title: Text(t.title),
                      subtitle: Text('${t.artist} · ${t.sourcePluginName}'),
                      onTap: () {
                        Navigator.pop(context);
                        widget.onOpenTrack(t);
                      },
                    ),
                  ),
                ],
                if (books.isNotEmpty) ...[
                  _sectionLabel('小说 (${books.length})', AppPalette.amberText),
                  ...books.take(3).map(
                    (b) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: SizedBox(
                        width: 44,
                        height: 44,
                        child: ProceduralArtwork(
                          title: b.title,
                          paletteStart: b.paletteStart,
                          paletteEnd: b.paletteEnd,
                          showTitle: false,
                          icon: Icons.menu_book_rounded,
                        ),
                      ),
                      title: Text(b.title),
                      subtitle: Text('${b.author} · ${b.category}'),
                      onTap: () {
                        Navigator.pop(context);
                        widget.onOpenBook(b);
                      },
                    ),
                  ),
                ],
                if (channels.isNotEmpty) ...[
                  _sectionLabel('IPTV 直播 (${channels.length})', AppPalette.iptvAccent),
                  ...channels.take(4).map(
                    (c) => ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: SizedBox(
                        width: 44,
                        height: 44,
                        child: ProceduralArtwork(
                          title: c.name,
                          paletteStart: c.paletteStart,
                          paletteEnd: c.paletteEnd,
                          showTitle: false,
                          icon: Icons.live_tv_rounded,
                        ),
                      ),
                      title: Text(c.name),
                      subtitle: Text(c.group),
                      onTap: () {
                        Navigator.pop(context);
                        widget.onOpenChannel(c);
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionLabel(String text, Color color) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 4),
    child: Text(
      text,
      style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
    ),
  );
}

/// Bottom navigation bar with a deterministic height: exactly 64 plus
/// the bottom safe-area inset. The stock NavigationBar expanded well
/// beyond its configured height on device (tall empty bar, icons stuck
/// to the bottom), so the shell uses this fixed-height row instead.
class OmniBottomNavBar extends StatelessWidget {
  const OmniBottomNavBar({
    super.key,
    required this.selectedIndex,
    required this.accent,
    required this.onDestinationSelected,
  });

  final int selectedIndex;
  final Color accent;
  final ValueChanged<int> onDestinationSelected;

  static const double barHeight = 64;

  static const _items = <(IconData, IconData, String)>[
    (Icons.movie_outlined, Icons.movie_rounded, '影视'),
    (Icons.music_note_outlined, Icons.music_note_rounded, '音乐'),
    (Icons.auto_stories_outlined, Icons.auto_stories_rounded, '小说'),
    (Icons.live_tv_outlined, Icons.live_tv_rounded, 'IPTV'),
    (Icons.dashboard_outlined, Icons.dashboard_rounded, '中枢'),
  ];

  @override
  Widget build(BuildContext context) {
    // Plain frosted glass: backdrop blur + translucent fill,
    // dark/light aware. Deliberately not liquid glass.
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: AppPalette.frostedBlur,
          sigmaY: AppPalette.frostedBlur,
        ),
        child: Container(
          key: const ValueKey('omni-bottom-nav-bar'),
          decoration: BoxDecoration(
            color: AppPalette.frostedFill,
            border: Border(top: BorderSide(color: AppPalette.frostedBorder)),
          ),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: barHeight,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final itemWidth = constraints.maxWidth / _items.length;
                  return Stack(
                    children: [
                      // Sliding selection pill (spring settle).
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 420),
                        curve: const OmniSpringCurve(),
                        left: selectedIndex * itemWidth +
                            (itemWidth - 56) / 2,
                        top: 7,
                        width: 56,
                        height: 30,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.20),
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          for (var i = 0; i < _items.length; i++)
                            Expanded(
                              child: PressScale(
                                scale: 0.92,
                                child: InkWell(
                                  onTap: () => onDestinationSelected(i),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      SizedBox(
                                        height: 30,
                                        child: Icon(
                                          i == selectedIndex
                                              ? _items[i].$2
                                              : _items[i].$1,
                                          size: 24,
                                          color: i == selectedIndex
                                              ? accent
                                              : AppPalette.textSecondary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        _items[i].$3,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: i == selectedIndex
                                              ? FontWeight.w800
                                              : FontWeight.w500,
                                          color: i == selectedIndex
                                              ? accent
                                              : AppPalette.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Wide-screen top floating capsule navigation (v1.2.2): plain
/// frosted capsule centered over the app bar area on iPad-width
/// screens, replacing the bottom bar. Same destinations/accent.
class OmniTopCapsuleNav extends StatelessWidget {
  const OmniTopCapsuleNav({
    super.key,
    required this.selectedIndex,
    required this.accent,
    required this.onDestinationSelected,
  });

  final int selectedIndex;
  final Color accent;
  final ValueChanged<int> onDestinationSelected;

  static const double capsuleHeight = 52;
  static const double _itemWidth = 76;

  @override
  Widget build(BuildContext context) {
    const items = OmniBottomNavBar._items;
    return FrostedCard(
      key: const ValueKey('omni-top-capsule-nav'),
      radius: 999,
      strong: true,
      child: SizedBox(
        height: capsuleHeight,
        width: _itemWidth * items.length + 8,
        child: Stack(
          children: [
            AnimatedPositioned(
              duration: const Duration(milliseconds: 420),
              curve: const OmniSpringCurve(),
              left: 4 + selectedIndex * _itemWidth,
              top: 6,
              width: _itemWidth,
              height: capsuleHeight - 12,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.20),
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            Row(
              children: [
                const SizedBox(width: 4),
                for (var i = 0; i < items.length; i++)
                  SizedBox(
                    width: _itemWidth,
                    child: PressScale(
                      scale: 0.92,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: () => onDestinationSelected(i),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              i == selectedIndex ? items[i].$2 : items[i].$1,
                              size: 20,
                              color: i == selectedIndex
                                  ? accent
                                  : AppPalette.textSecondary,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              items[i].$3,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: i == selectedIndex
                                    ? FontWeight.w800
                                    : FontWeight.w500,
                                color: i == selectedIndex
                                    ? accent
                                    : AppPalette.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 4),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// List-entrance animation (v1.2.2): fade + 14px rise + settle
/// scale on a spring curve, staggered by [index] (capped so long
/// lists never lag). Runs once per mount; scrolling re-mounts replay
/// it briefly, which reads as a soft cascade rather than a hard pop.
class FadeSlideIn extends StatelessWidget {
  const FadeSlideIn({super.key, required this.child, this.index = 0});

  final Widget child;
  final int index;

  @override
  Widget build(BuildContext context) {
    final delayMs = (index.clamp(0, 11)) * 28;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 380 + delayMs),
      curve: const OmniSpringCurve(),
      builder: (context, t, child) {
        // Hold at 0 during the stagger delay portion.
        final start = delayMs / (380 + delayMs);
        final v = t <= start ? 0.0 : (t - start) / (1 - start);
        return Opacity(
          opacity: v.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, 14 * (1 - v)),
            child: Transform.scale(
              scale: 0.97 + 0.03 * v,
              child: child,
            ),
          ),
        );
      },
      child: child,
    );
  }
}

/// Progress slider with smooth drag preview (v1.2.2): while
/// scrubbing, only the thumb + a frosted time bubble follow the
/// finger -- the player is seeked once, on release, instead of on
/// every drag tick (which stuttered badly on network streams).
class ScrubSlider extends StatefulWidget {
  const ScrubSlider({
    super.key,
    required this.value,
    required this.max,
    required this.onSeek,
    this.activeColor,
    this.formatLabel,
  });

  /// Current position and duration, same unit (seconds or ms).
  final double value;
  final double max;
  final ValueChanged<double> onSeek;
  final Color? activeColor;

  /// Formats a position value for the preview bubble.
  final String Function(double value)? formatLabel;

  @override
  State<ScrubSlider> createState() => _ScrubSliderState();
}

class _ScrubSliderState extends State<ScrubSlider> {
  double? _scrub;

  String _label(double v) {
    if (widget.formatLabel != null) return widget.formatLabel!(v);
    final s = v.round();
    final m = (s ~/ 60).toString().padLeft(2, '0');
    final sec = (s % 60).toString().padLeft(2, '0');
    return '$m:$sec';
  }

  @override
  Widget build(BuildContext context) {
    final max = widget.max <= 0 ? 1.0 : widget.max;
    final value = (_scrub ?? widget.value).clamp(0.0, max);
    final scrubbing = _scrub != null;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: scrubbing ? 5 : 3.5,
            thumbShape: RoundSliderThumbShape(
              enabledThumbRadius: scrubbing ? 10 : 7,
            ),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
          ),
          child: Slider(
            activeColor: widget.activeColor,
            value: value,
            min: 0,
            max: max,
            onChangeStart: (v) => setState(() => _scrub = v),
            onChanged: (v) => setState(() => _scrub = v),
            onChangeEnd: (v) {
              setState(() => _scrub = null);
              widget.onSeek(v);
            },
          ),
        ),
        if (scrubbing)
          Positioned(
            // Bubble follows the thumb across the track.
            left: 0,
            right: 0,
            top: -34,
            child: Align(
              alignment: Alignment((value / max) * 2 - 1, 0),
              child: FrostedCard(
                radius: 999,
                strong: true,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                child: Text(
                  _label(value),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
