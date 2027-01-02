import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'core/orientation_policy.dart';
import 'core/models/media_models.dart';
import 'core/services/app_state.dart';
import 'core/theme/app_themes.dart';
import 'features/hub/hub_screen.dart';
import 'features/iptv/iptv_screen.dart';
import 'features/movies/movie_detail_sheet.dart';
import 'features/movies/movies_screen.dart';
import 'features/movies/video_player_screen.dart';
import 'features/music/music_player_sheet.dart';
import 'features/music/music_screen.dart';
import 'features/novels/novel_reader_screen.dart';
import 'features/novels/novels_screen.dart';
import 'widgets/shared_widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  // Portrait everywhere; only the video player rotates to landscape.
  OrientationPolicy.lockPortrait();
  runApp(const OmniVerseApp());
}

class OmniVerseApp extends StatefulWidget {
  const OmniVerseApp({super.key, this.state});

  /// Injectable for tests; when null the app creates and hydrates its own.
  final AppState? state;

  @override
  State<OmniVerseApp> createState() => _OmniVerseAppState();
}

class _OmniVerseAppState extends State<OmniVerseApp>
    with WidgetsBindingObserver {
  late final AppState _state = widget.state ?? AppState();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncSystemBrightness();
    if (widget.state == null) _state.hydrate();
  }

  void _syncSystemBrightness() {
    final brightness =
        WidgetsBinding.instance.platformDispatcher.platformBrightness;
    _state.setSystemBrightness(brightness == Brightness.light);
  }

  @override
  void didChangePlatformBrightness() => _syncSystemBrightness();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.state == null) _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _state,
      builder: (context, _) {
        AppPalette.lightMode = _state.isLightTheme;
        return MaterialApp(
          title: 'OmniVerse',
          debugShowCheckedModeBanner: false,
          theme: AppPalette.buildBaseTheme(light: _state.isLightTheme),
          home: _OmniVerseShell(state: _state),
        );
      },
    );
  }
}

class _OmniVerseShell extends StatefulWidget {
  const _OmniVerseShell({required this.state});
  final AppState state;

  @override
  State<_OmniVerseShell> createState() => _OmniVerseShellState();
}

class _OmniVerseShellState extends State<_OmniVerseShell> {
  AppState get state => widget.state;

  /// Movies full-screen: bottom nav (iPad top capsule) hides while
  /// scrolling down the poster wall, returns on scroll up, at the
  /// top, or on a bottom-edge swipe up. Other sections always show
  /// it so the entry point is never lost. Drawer open also hides it
  /// so it never covers the drawer's fixed 插件中心 footer.
  bool _navVisible = true;
  bool _movieDrawerOpen = false;

  bool get _navShown =>
      state.currentSection != AppSection.movies ||
      (_navVisible && !_movieDrawerOpen);

  void _setNavVisible(bool visible) {
    if (_navVisible == visible || !mounted) return;
    setState(() => _navVisible = visible);
  }

  double _scrollAnchor = 0;

  bool _onScroll(ScrollNotification n) {
    if (state.currentSection != AppSection.movies || _movieDrawerOpen) {
      return false;
    }
    if (n.metrics.axis != Axis.vertical) return false;
    if (n is ScrollUpdateNotification) {
      final pixels = n.metrics.pixels;
      if (pixels <= 8) {
        _scrollAnchor = pixels;
        _setNavVisible(true);
      } else if (pixels - _scrollAnchor > 48) {
        // Scrolled down the wall by a clear amount: hide.
        _scrollAnchor = pixels;
        _setNavVisible(false);
      } else if (_scrollAnchor - pixels > 48) {
        _scrollAnchor = pixels;
        _setNavVisible(true);
      }
    }
    return false;
  }

  void _selectSection(int idx) {
    _setNavVisible(true);
    state.setSection(AppSection.values[idx]);
  }

  void _openGlobalSearch(BuildContext context) {
    showGlobalSearchSheet(
      context,
      state,
      onOpenMovie: (m) {
        state.setSection(AppSection.movies);
        showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: AppPalette.sheetBg,
          builder: (_) => MovieDetailSheet(state: state, media: m),
        );
      },
      onOpenTrack: (t) {
        state.setSection(AppSection.music);
        state.playTrack(t);
        showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (_) => MusicPlayerSheet(state: state),
        );
      },
      onOpenBook: (b) {
        state.setSection(AppSection.novels);
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => NovelReaderScreen(state: state, book: b),
          ),
        );
      },
      onOpenChannel: (c) {
        state.setSection(AppSection.iptv);
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => VideoPlayerScreen(
              state: state,
              title: c.name,
              stream: StremioStream(
                id: c.id,
                name: c.name,
                title: c.group,
                url: c.streamUrl,
                quality: c.resolution.isEmpty ? '直播' : c.resolution,
                addonName: 'IPTV',
              ),
              availableStreams: const [],
              accentHex: c.accentHex,
              httpHeaders: {
                if (c.userAgent != null && c.userAgent!.isNotEmpty)
                  'User-Agent': c.userAgent!,
                if (c.referrer != null && c.referrer!.isNotEmpty)
                  'Referer': c.referrer!,
              },
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final musicTokens = AppPalette.forMusicStyle(state.musicUiStyle);
        final activeAccent = switch (state.currentSection) {
          AppSection.movies => AppPalette.netflixRed,
          AppSection.music => musicTokens.accent,
          AppSection.novels => const Color(0xFFF59E0B),
          AppSection.iptv => AppPalette.iptvAccent,
          AppSection.hub => AppPalette.hubAccent,
        };

        // Keyboard up: hide the bottom bar + mini player so search
        // fields are not pushed/crowded by the overlay navigation.
        final keyboardUp = MediaQuery.viewInsetsOf(context).bottom > 0;
        // Wide screens (iPad): top floating capsule nav, no bottom bar.
        final wide = isWideShell(context);
        return Scaffold(
          resizeToAvoidBottomInset: false,
          body: Stack(
            children: [
              NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: IndexedStack(
                index: state.currentSection.index,
                children: [
                  MoviesScreen(
                    state: state,
                    onOpenSearch: () => _openGlobalSearch(context),
                    onDrawerChanged: (open) {
                      if (_movieDrawerOpen != open && mounted) {
                        setState(() => _movieDrawerOpen = open);
                      }
                    },
                  ),
                  MusicScreen(
                    state: state,
                    onOpenSearch: () => _openGlobalSearch(context),
                  ),
                  NovelsScreen(
                    state: state,
                    onOpenSearch: () => _openGlobalSearch(context),
                  ),
                  IptvScreen(
                    state: state,
                    onOpenSearch: () => _openGlobalSearch(context),
                  ),
                  HubScreen(
                    state: state,
                    onOpenSearch: () => _openGlobalSearch(context),
                    onNavigate: state.setSection,
                  ),
                ],
                ),
              ),
              if (wide)
                Positioned(
                  top: MediaQuery.paddingOf(context).top + 4,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: AnimatedSlide(
                      offset: _navShown ? Offset.zero : const Offset(0, -1.6),
                      duration: const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      child: AnimatedOpacity(
                        opacity: _navShown ? 1 : 0,
                        duration: const Duration(milliseconds: 200),
                        child: IgnorePointer(
                          ignoring: !_navShown,
                          child: OmniTopCapsuleNav(
                            selectedIndex: state.currentSection.index,
                            accent: activeAccent,
                            onDestinationSelected: _selectSection,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (!keyboardUp)
                Positioned(
                left: 0,
                right: 0,
                bottom: wide ? MediaQuery.paddingOf(context).bottom : 0,
                child: AnimatedSlide(
                  // Slide the nav (and mini player column) off the
                  // bottom on the movies wall; mini player only
                  // shows on music/novels where nav stays visible.
                  offset: _navShown ? Offset.zero : const Offset(0, 1.2),
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutCubic,
                  child: AnimatedOpacity(
                    opacity: _navShown ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: IgnorePointer(
                      ignoring: !_navShown,
                      child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GlobalMiniPlayer(
                      state: state,
                      onTapMusic: () => showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        backgroundColor: Colors.transparent,
                        builder: (_) => MusicPlayerSheet(state: state),
                      ),
                      onTapBook: () {
                        final book = state.activeListeningBook;
                        if (book == null) return;
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => NovelReaderScreen(
                              state: state,
                              book: book,
                            ),
                          ),
                        );
                      },
                    ),
                    if (!wide)
                      OmniBottomNavBar(
                        selectedIndex: state.currentSection.index,
                        accent: activeAccent,
                        onDestinationSelected: _selectSection,
                      ),
                      ],
                      ),
                    ),
                  ),
                ),
              ),
              // Bottom-edge swipe up brings the nav back while it is
              // hidden on the movies wall (thin strip, only then).
              if (!_navShown &&
                  state.currentSection == AppSection.movies &&
                  !_movieDrawerOpen)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 28 + MediaQuery.paddingOf(context).bottom,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onVerticalDragUpdate: (d) {
                      if (d.delta.dy < -4) _setNavVisible(true);
                    },
                    onVerticalDragEnd: (d) {
                      if ((d.primaryVelocity ?? 0) < -120) {
                        _setNavVisible(true);
                      }
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
