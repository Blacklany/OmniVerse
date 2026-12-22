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

class _OmniVerseAppState extends State<OmniVerseApp> {
  late final AppState _state = widget.state ?? AppState();

  @override
  void initState() {
    super.initState();
    if (widget.state == null) _state.hydrate();
  }

  @override
  void dispose() {
    if (widget.state == null) _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OmniVerse',
      debugShowCheckedModeBanner: false,
      theme: AppPalette.buildBaseTheme(),
      home: _OmniVerseShell(state: _state),
    );
  }
}

class _OmniVerseShell extends StatelessWidget {
  const _OmniVerseShell({required this.state});
  final AppState state;

  void _openGlobalSearch(BuildContext context) {
    showGlobalSearchSheet(
      context,
      state,
      onOpenMovie: (m) {
        state.setSection(AppSection.movies);
        showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: const Color(0xE614141C),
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

        return Scaffold(
          body: Stack(
            children: [
              IndexedStack(
                index: state.currentSection.index,
                children: [
                  MoviesScreen(
                    state: state,
                    onOpenSearch: () => _openGlobalSearch(context),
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
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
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
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        14,
                        0,
                        14,
                        10 + MediaQuery.of(context).viewPadding.bottom * 0.4,
                      ),
                      child: LiquidGlass(
                        borderRadius: 999,
                        blur: 28,
                        tintAlpha: 0.45,
                        child: NavigationBarTheme(
                          data: NavigationBarThemeData(
                            backgroundColor: Colors.transparent,
                            surfaceTintColor: Colors.transparent,
                            indicatorColor:
                                activeAccent.withValues(alpha: 0.28),
                          labelTextStyle: WidgetStateProperty.resolveWith(
                            (states) => TextStyle(
                              fontSize: 11,
                              fontWeight: states.contains(WidgetState.selected)
                                  ? FontWeight.w800
                                  : FontWeight.w500,
                              color: states.contains(WidgetState.selected)
                                  ? activeAccent
                                  : Colors.white60,
                            ),
                          ),
                          iconTheme: WidgetStateProperty.resolveWith(
                            (states) => IconThemeData(
                              color: states.contains(WidgetState.selected)
                                  ? activeAccent
                                  : Colors.white60,
                            ),
                          ),
                        ),
                        child: NavigationBar(
                          height: 62,
                          selectedIndex: state.currentSection.index,
                          onDestinationSelected: (idx) =>
                              state.setSection(AppSection.values[idx]),
                          destinations: const [
                            NavigationDestination(
                              icon: Icon(Icons.movie_outlined),
                              selectedIcon: Icon(Icons.movie_rounded),
                              label: '影视',
                            ),
                            NavigationDestination(
                              icon: Icon(Icons.music_note_outlined),
                              selectedIcon: Icon(Icons.music_note_rounded),
                              label: '音乐',
                            ),
                            NavigationDestination(
                              icon: Icon(Icons.auto_stories_outlined),
                              selectedIcon: Icon(Icons.auto_stories_rounded),
                              label: '小说',
                            ),
                            NavigationDestination(
                              icon: Icon(Icons.live_tv_outlined),
                              selectedIcon: Icon(Icons.live_tv_rounded),
                              label: 'IPTV',
                            ),
                            NavigationDestination(
                              icon: Icon(Icons.dashboard_outlined),
                              selectedIcon: Icon(Icons.dashboard_rounded),
                              label: '中枢',
                            ),
                          ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
