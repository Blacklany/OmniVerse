import 'dart:async';
import 'dart:math';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:audio_session/audio_session.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/app_defaults.dart';
import '../models/media_models.dart';
import 'book_source_service.dart';
import 'iptv_service.dart';
import 'music_download_service.dart';
import 'music_plugin_service.dart';
import 'novel_chart_service.dart';
import 'music_source_service.dart';
import 'playlist_import_service.dart';
import 'stremio_service.dart';
import 'tvbox_service.dart';
import 'subtitle_service.dart';
import 'tts_service.dart';

/// Result of a progressive movie search.
class MovieSearchOutcome {
  const MovieSearchOutcome(
    this.results, {
    this.timedOut = false,
    this.fromCache = false,
    this.error,
  });

  final List<MediaTitle> results;

  /// Some addons were still pending at the total-wait cap.
  final bool timedOut;
  final bool fromCache;

  /// Human-readable failure when there are no results at all.
  final String? error;
}

/// Seed/demo identifiers shipped in v1.0.0; migration strips them from
/// persisted data while keeping anything the user added themselves.
class SeedMigration {
  static const seedAddonIds = {'com.omniverse.publicdomain'};
  static const seedPluginIds = {
    'com.eclipse.hifi.demo',
    'org.spotiflac.ext.registry',
    'com.8spine.navidrome',
  };
  static const seedPlaylistIds = {'pl_daily', 'pl_apple', 'pl_tidal', 'pl_cn'};
  static const seedTrackIds = {'trk_1', 'trk_2', 'trk_3', 'trk_4', 'trk_5', 'trk_6'};
  static const seedSubtitleIds = {'zimuku', 'subhd'};
  static bool isFakeUrl(String url) =>
      url.contains('.local') ||
      url.contains('.invalid') ||
      url.contains('example.com') ||
      url.contains('example.local') ||
      url.startsWith('builtin://omniverse');

  /// [restoreDefaults] is true only for first install / v1 migration.
  /// After that, a default addon the user deleted must stay deleted
  /// across restarts; the UI offers an explicit restore action instead.
  static List<StremioAddon> cleanAddons(
    List<StremioAddon> input, {
    bool restoreDefaults = true,
  }) {
    final kept = input
        .where((a) => !seedAddonIds.contains(a.id) && !isFakeUrl(a.manifestUrl))
        .toList();
    if (restoreDefaults) {
      for (final d in AppDefaults.defaultStremioAddons()) {
        if (!kept.any((a) => a.id == d.id)) kept.add(d);
      }
    }
    return kept;
  }

  static List<MusicPlugin> cleanPlugins(
    List<MusicPlugin> input, {
    bool restoreDefaults = true,
  }) {
    final kept = input
        .where(
          (p) =>
              !seedPluginIds.contains(p.id) &&
              !(isFakeUrl(p.url) && !p.url.startsWith('builtin://')),
        )
        .toList();
    for (final d in AppDefaults.defaultMusicPlugins()) {
      final i = kept.indexWhere((p) => p.id == d.id);
      if (i == -1) {
        if (restoreDefaults) kept.add(d);
      } else {
        // Refresh builtin definition, keep the user's on/off choice.
        kept[i] = d.copyWith(enabled: kept[i].enabled);
      }
    }
    kept.sort((a, b) => a.priority.compareTo(b.priority));
    return kept;
  }

  static List<MusicPlaylist> cleanPlaylists(List<MusicPlaylist> input) {
    return input
        .where((p) => !seedPlaylistIds.contains(p.id))
        .map(
          (p) => MusicPlaylist(
            id: p.id,
            title: p.title,
            subtitle: p.subtitle,
            creator: p.creator,
            paletteStart: p.paletteStart,
            paletteEnd: p.paletteEnd,
            tracks: p.tracks
                .where((t) => !seedTrackIds.contains(t.id))
                .toList(),
            originPlatform: p.originPlatform,
            importedAt: p.importedAt,
          ),
        )
        .toList();
  }

  static List<SubtitleProvider> cleanSubtitleProviders(
    List<SubtitleProvider> input,
  ) {
    final kept = input.where((p) => !seedSubtitleIds.contains(p.id)).toList();
    for (final d in AppDefaults.defaultSubtitleProviders()) {
      final i = kept.indexWhere((p) => p.id == d.id);
      if (i == -1) {
        kept.add(d);
      } else {
        kept[i] = SubtitleProvider(
          id: d.id,
          name: d.name,
          type: d.type,
          endpoint: d.endpoint,
          description: d.description,
          languages: d.languages,
          // Keyless providers (OpenSubtitles) are always on: a stale
          // persisted enabled=false from an old version must not leave
          // the player with no subtitle source at all.
          enabled: d.requiresKey ? kept[i].enabled : true,
          requiresKey: d.requiresKey,
          apiKey: kept[i].apiKey,
          priority: d.priority,
        );
      }
    }
    kept.sort((a, b) => a.priority.compareTo(b.priority));
    return kept;
  }

  static List<LegadoBookSource> cleanBookSources(List<LegadoBookSource> input) =>
      input
          .where(
            (s) =>
                !isFakeUrl(s.bookSourceUrl) &&
                !s.bookSourceUrl.startsWith('local://'),
          )
          .toList();

  static List<BookItem> cleanBooks(List<BookItem> input) =>
      input.where((b) => !{'bk_1', 'bk_2', 'bk_3'}.contains(b.id)).toList();

  static List<IptvChannel> cleanChannels(List<IptvChannel> input) => input
      .where((c) => !c.id.startsWith('ch_') && !isFakeUrl(c.streamUrl))
      .toList();

  static List<IptvPlaylistSource> cleanIptvSources(
    List<IptvPlaylistSource> input,
  ) => input.where((s) => s.id != 'iptv_demo_builtin' && !isFakeUrl(s.url)).toList();

  static List<HistoryItem> cleanHistory(List<HistoryItem> input) => input
      .where(
        (h) => !{
          'tt2285752',
          'trk_1',
          'bk_1',
          'ch_4k_demo',
        }.contains(h.id),
      )
      .toList();
}

enum MusicRepeatMode { off, all, one }

class AppState extends ChangeNotifier {
  AppState({
    BuiltinMusicService? musicService,
    MusicPluginService? pluginService,
    StremioService? stremio,
    http.Client? httpClient,
  }) : musicSourceService = musicService ?? BuiltinMusicService(),
       musicPluginService = pluginService ?? MusicPluginService(),
       stremioService = stremio ?? StremioService(),
       _http = httpClient ?? http.Client() {
    _initDefaults();
  }

  final StremioService stremioService;
  final TvboxService tvboxService = TvboxService();
  final SubtitleService subtitleService = SubtitleService();
  final MusicPluginService musicPluginService;
  final BuiltinMusicService musicSourceService;
  final PlaylistImportService playlistImportService = PlaylistImportService();
  final MusicDownloadService musicDownloadService = MusicDownloadService();
  final NovelChartService novelChartService = NovelChartService();

  static const novelChartNames = ['起点月票榜', '起点畅销榜', '纵横月票榜'];

  Future<NovelChart> fetchNovelChart(int index) => switch (index) {
    1 => novelChartService.fetchQidian('hotsales', '畅销榜'),
    2 => novelChartService.fetchZongheng(),
    _ => novelChartService.fetchQidian('yuepiao', '月票榜'),
  };
  final BookSourceService bookSourceService = BookSourceService();
  final TtsService ttsService = TtsService();
  final IptvService iptvService = IptvService();
  final http.Client _http;

  AudioPlayer? _audioPlayer;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;
  StreamSubscription<PlayerState>? _stateSub;
  Timer? _sleepTimer;
  int _playGeneration = 0;
  bool _fallbackTried = false;
  int _musicSecondsAccum = 0;
  int _videoSecondsAccum = 0;
  bool _disposed = false;

  // Navigation & global theme
  AppSection currentSection = AppSection.movies;
  MusicUiStyle musicUiStyle = MusicUiStyle.appleMusic;
  ReaderThemeMode readerTheme = ReaderThemeMode.dark;
  double readerFontSize = 18.0;
  double readerLineHeight = 1.75;
  bool readerAutoScroll = false;
  /// Chapter list order in the TOC drawer (global preference).
  bool tocDescending = false;
  /// IPTV channel layout: false = vertical single-column list (default),
  /// true = two-column grid. Persisted user preference.
  bool iptvGridView = false;

  // Data collections (empty until the user adds / catalog loads)
  late List<StremioAddon> stremioAddons;
  late List<SubtitleProvider> subtitleProviders;
  SubtitleStyleConfig subtitleStyle = const SubtitleStyleConfig();
  List<MediaTitle> mediaCatalog = [];
  bool isLoadingCatalog = false;
  String? catalogError;
  final Set<String> movieWatchlist = {};

  late List<MusicPlugin> musicPlugins;
  List<MusicTrack> tracks = []; // current queue
  late List<MusicPlaylist> playlists;
  final Set<String> likedTrackIds = {};

  List<LegadoBookSource> bookSources = [];
  List<BookItem> books = [];
  TtsConfig ttsConfig = const TtsConfig();

  List<IptvPlaylistSource> iptvSources = [];
  List<TvboxConfig> tvboxConfigs = [];
  String? activeTvboxConfigId;
  List<IptvChannel> iptvChannels = [];

  List<HistoryItem> history = [];

  // Audio playback state
  MusicTrack? activeTrack;
  bool isMusicPlaying = false;
  bool isResolvingTrack = false;

  /// Player processing state, for mutually exclusive load hints:
  /// resolving (取链中) -> buffering (缓冲中) -> playing (无提示).
  ProcessingState musicProcessingState = ProcessingState.idle;

  bool get isBufferingMusic =>
      !isResolvingTrack &&
      (musicProcessingState == ProcessingState.loading ||
          musicProcessingState == ProcessingState.buffering);

  /// User dismissed the mini player bar; it returns on next play.
  bool miniPlayerHidden = false;
  String? musicError;
  Duration musicPosition = Duration.zero;
  Duration musicDuration = Duration.zero;
  bool musicShuffle = false;
  MusicRepeatMode musicRepeatMode = MusicRepeatMode.all;
  bool get musicRepeat => musicRepeatMode != MusicRepeatMode.off;
  /// Index of the playing track inside [tracks]. Tracked separately
  /// because source fallback swaps activeTrack for a different-id
  /// track; looking the queue up by id then failed and auto-next
  /// restarted from the first song (or appeared to do nothing).
  int queueIndex = -1;
  int _completedGeneration = -1;
  double musicSpeed = 1.0;
  List<MusicLyricLine> currentLyrics = const [];

  /// Selected quality (auto = highest available, degrade tier by tier).
  MusicQuality musicQuality = MusicQuality.auto;

  /// Quality actually obtained for the current track (honest label).
  String actualQualityLabel = '';
  String? qualityNotice;

  // Downloads: finished records persisted, live progress in memory.
  Map<String, DownloadedTrack> downloadedTracks = {};
  final Map<String, double?> downloadProgress = {};
  final Map<String, TrackDownloadStatus> downloadStatuses = {};
  final Map<String, String> downloadErrors = {};

  bool isDownloaded(String trackId) => downloadedTracks.containsKey(trackId);
  TrackDownloadStatus downloadStatusOf(String trackId) =>
      downloadStatuses[trackId] ??
      (isDownloaded(trackId)
          ? TrackDownloadStatus.done
          : TrackDownloadStatus.idle);

  // Audiobook / TTS state
  BookItem? activeListeningBook;
  int activeListeningChapterIndex = 0;
  int activeListeningParagraphIndex = 0;
  bool isAudiobookPlaying = false;
  List<String> availableVoices = const [];

  int sleepTimerRemainingSeconds = 0;
  bool get hasSleepTimer => sleepTimerRemainingSeconds > 0;

  // Real accumulated stats, start at zero.
  int totalMusicMinutes = 0;
  int totalVideoHours = 0;
  int totalChaptersRead = 0;

  String webDavUrl = '';
  String webDavUser = '';

  bool get kuwoEnabled => musicPlugins.any(
    (p) => p.id == AppDefaults.kuwoPluginId && p.enabled,
  );
  bool get neteaseEnabled => musicPlugins.any(
    (p) => p.id == AppDefaults.neteasePluginId && p.enabled,
  );

  void _initDefaults() {
    stremioAddons = AppDefaults.defaultStremioAddons();
    subtitleProviders = AppDefaults.defaultSubtitleProviders();
    musicPlugins = AppDefaults.defaultMusicPlugins();
    playlists = [];
  }

  List<T> _decodeList<T>(
    String? raw,
    T Function(Map<String, dynamic>) fromJson,
  ) {
    if (raw == null) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list.whereType<Map<String, dynamic>>().map(fromJson).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> hydrate() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      musicUiStyle = MusicUiStyle.fromId(prefs.getString('music_ui_style'));
      musicQuality = MusicQuality.fromId(prefs.getString('music_quality'));
      downloadedTracks = DownloadedTrack.decodeMap(
        prefs.getString('downloaded_tracks'),
      );
      // Reconcile with the files on disk: drop records whose file is
      // gone, adopt files downloaded by older versions / copied in.
      try {
        downloadedTracks = await musicDownloadService.scanDownloads(
          downloadedTracks,
        );
      } catch (_) {}
      final readerIdx = prefs.getInt('reader_theme');
      if (readerIdx != null &&
          readerIdx >= 0 &&
          readerIdx < ReaderThemeMode.values.length) {
        readerTheme = ReaderThemeMode.values[readerIdx];
      }
      readerFontSize = prefs.getDouble('reader_font_size') ?? 18.0;
      readerLineHeight = prefs.getDouble('reader_line_height') ?? 1.75;
      tocDescending = prefs.getBool('reader_toc_descending') ?? false;
      iptvGridView = prefs.getBool('iptv_grid_view') ?? false;
      webDavUrl = prefs.getString('webdav_url') ?? '';
      webDavUser = prefs.getString('webdav_user') ?? '';
      await prefs.remove('danmaku_enabled');

      // data_version < 2 means v1.0.0 seed data may be present: clean it
      // and (re)add real defaults once. From v2 on, deletions of default
      // plugins/sources are user choices and must survive restarts.
      final isMigration = (prefs.getInt('data_version') ?? 0) < 2;
      stremioAddons = SeedMigration.cleanAddons(
        _decodeList(prefs.getString('stremio_addons'), StremioAddon.fromJson),
        restoreDefaults: isMigration,
      );
      musicPlugins = SeedMigration.cleanPlugins(
        _decodeList(prefs.getString('music_plugins'), MusicPlugin.fromJson),
        restoreDefaults: isMigration,
      );
      playlists = SeedMigration.cleanPlaylists(
        _decodeList(prefs.getString('music_playlists'), MusicPlaylist.fromJson),
      );
      bookSources = SeedMigration.cleanBookSources(
        _decodeList(prefs.getString('book_sources'), LegadoBookSource.fromJson),
      );
      books = SeedMigration.cleanBooks(
        _decodeList(prefs.getString('books'), BookItem.fromJson),
      );
      subtitleProviders = SeedMigration.cleanSubtitleProviders(
        _decodeList(
          prefs.getString('subtitle_providers'),
          SubtitleProvider.fromJson,
        ),
      );
      tvboxConfigs = _decodeList(prefs.getString('tvbox_configs'), TvboxConfig.fromJson)
        .where((c) => c.sites.isNotEmpty)
        .toList();
    activeTvboxConfigId = prefs.getString('tvbox_active');
    if (activeTvboxConfigId != null &&
        !tvboxConfigs.any((c) => c.id == activeTvboxConfigId)) {
      activeTvboxConfigId = tvboxConfigs.isEmpty ? null : tvboxConfigs.first.id;
    }
    iptvSources = SeedMigration.cleanIptvSources(
        _decodeList(prefs.getString('iptv_sources'), IptvPlaylistSource.fromJson),
      );
      iptvChannels = SeedMigration.cleanChannels(
        _decodeList(prefs.getString('iptv_channels'), IptvChannel.fromJson),
      );
      history = SeedMigration.cleanHistory(
        _decodeList(prefs.getString('history'), HistoryItem.fromJson),
      );
      likedTrackIds
        ..clear()
        ..addAll(
          (prefs.getStringList('liked_tracks') ?? const []).where(
            (id) => !SeedMigration.seedTrackIds.contains(id),
          ),
        );
      movieWatchlist
        ..clear()
        ..addAll(prefs.getStringList('movie_watchlist') ?? const []);
      // Last catalog from cache: home page renders instantly, the
      // network refresh below replaces it in the background.
      mediaCatalog = _decodeList(
        prefs.getString('movie_catalog_cache'),
        MediaTitle.fromJson,
      ).where((m) => m.id.isNotEmpty).toList();
      totalMusicMinutes = prefs.getInt('stat_music_minutes') ?? 0;
      totalVideoHours = prefs.getInt('stat_video_hours') ?? 0;
      totalChaptersRead = prefs.getInt('stat_chapters') ?? 0;
      await prefs.setInt('data_version', 2);
    } catch (_) {}

    if (_disposed) return;
    notifyListeners();
    // Background refresh; cached catalog (if any) is already on screen.
    unawaited(loadMovieCatalog(force: true));
    unawaited(_persist());
    unawaited(() async {
      availableVoices = await ttsService.fetchVoices();
      if (!_disposed) notifyListeners();
    }());
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('music_ui_style', musicUiStyle.id);
      await prefs.setString('music_quality', musicQuality.id);
      await prefs.setString(
        'downloaded_tracks',
        DownloadedTrack.encodeMap(downloadedTracks),
      );
      await prefs.setInt('reader_theme', readerTheme.index);
      await prefs.setDouble('reader_font_size', readerFontSize);
      await prefs.setDouble('reader_line_height', readerLineHeight);
      await prefs.setBool('reader_toc_descending', tocDescending);
      await prefs.setBool('iptv_grid_view', iptvGridView);
      await prefs.setString('webdav_url', webDavUrl);
      await prefs.setString('webdav_user', webDavUser);
      await prefs.setString(
        'stremio_addons',
        jsonEncode(stremioAddons.map((e) => e.toJson()).toList()),
      );
      await prefs.setString(
        'music_plugins',
        jsonEncode(musicPlugins.map((e) => e.toJson()).toList()),
      );
      await prefs.setString(
        'music_playlists',
        jsonEncode(playlists.map((e) => e.toJson()).toList()),
      );
      await prefs.setString(
        'book_sources',
        jsonEncode(bookSources.map((e) => e.toJson()).toList()),
      );
      await prefs.setString(
        'books',
        jsonEncode(books.map((e) => e.toJson()).toList()),
      );
      await prefs.setString(
        'subtitle_providers',
        jsonEncode(subtitleProviders.map((e) => e.toJson()).toList()),
      );
      await prefs.setString(
        'tvbox_configs', jsonEncode(tvboxConfigs.map((e) => e.toJson()).toList()));
    if (activeTvboxConfigId != null) {
      await prefs.setString('tvbox_active', activeTvboxConfigId!);
    } else {
      await prefs.remove('tvbox_active');
    }
    await prefs.setString(
        'iptv_sources',
        jsonEncode(iptvSources.map((e) => e.toJson()).toList()),
      );
      await prefs.setString(
        'iptv_channels',
        jsonEncode(iptvChannels.map((e) => e.toJson()).toList()),
      );
      await prefs.setString(
        'history',
        jsonEncode(history.map((e) => e.toJson()).toList()),
      );
      if (mediaCatalog.isNotEmpty) {
        await prefs.setString(
          'movie_catalog_cache',
          jsonEncode(mediaCatalog.map((e) => e.toJson()).toList()),
        );
      }
      await prefs.setStringList('liked_tracks', likedTrackIds.toList());
      await prefs.setStringList('movie_watchlist', movieWatchlist.toList());
      await prefs.setInt('stat_music_minutes', totalMusicMinutes);
      await prefs.setInt('stat_video_hours', totalVideoHours);
      await prefs.setInt('stat_chapters', totalChaptersRead);
    } catch (_) {}
  }

  // Navigation & Theme
  void setSection(AppSection section) {
    if (currentSection == section) return;
    currentSection = section;
    notifyListeners();
  }

  void setMusicUiStyle(MusicUiStyle style) {
    musicUiStyle = style;
    _persist();
    notifyListeners();
  }

  void setReaderTheme(ReaderThemeMode mode) {
    readerTheme = mode;
    _persist();
    notifyListeners();
  }

  void setReaderFontSize(double size) {
    readerFontSize = size.clamp(13.0, 28.0);
    _persist();
    notifyListeners();
  }

  void setReaderLineHeight(double height) {
    readerLineHeight = height.clamp(1.3, 2.3);
    _persist();
    notifyListeners();
  }

  void setTocDescending(bool descending) {
    tocDescending = descending;
    _persist();
    notifyListeners();
  }

  void setIptvGridView(bool grid) {
    iptvGridView = grid;
    _persist();
    notifyListeners();
  }

  void toggleReaderAutoScroll() {
    readerAutoScroll = !readerAutoScroll;
    notifyListeners();
  }

  // Movies & Stremio
  Future<void> loadMovieCatalog({bool force = false}) async {
    if (_disposed || isLoadingCatalog) return;
    if (mediaCatalog.isNotEmpty && !force) return;
    isLoadingCatalog = true;
    catalogError = null;
    notifyListeners();
    try {
      final catalogAddons = stremioAddons
          .where((a) => a.enabled && a.resources.contains('catalog'))
          .toList();
      if (catalogAddons.isEmpty) {
        catalogError = '没有启用的片库插件，请在插件中心添加 Stremio 插件';
        mediaCatalog = [];
        return;
      }
      // All addon x type catalogs in parallel (was serial: movie then
      // series then next addon), each capped at 8s so one slow addon
      // cannot hold the whole home page. Results render progressively
      // as each catalog lands.
      final merged = <String, MediaTitle>{};
      Object? lastError;
      final tasks = <Future<void>>[];
      for (final addon in catalogAddons) {
        for (final type in const ['movie', 'series']) {
          if (!addon.types.contains(type)) continue;
          tasks.add(() async {
            try {
              final items = await stremioService.fetchCatalog(
                addon,
                type: type,
                timeout: const Duration(seconds: 8),
              );
              for (final m in items) {
                merged.putIfAbsent('${m.type}:${m.id}', () => m);
              }
              if (!_disposed && merged.isNotEmpty) {
                mediaCatalog = merged.values.toList();
                notifyListeners();
              }
            } catch (e) {
              lastError = e;
            }
          }());
        }
      }
      await Future.wait(tasks);
      if (merged.isNotEmpty) {
        mediaCatalog = merged.values.toList();
        unawaited(_persist());
      } else if (mediaCatalog.isEmpty && lastError != null) {
        catalogError = '片库加载失败：$lastError';
      }
    } finally {
      isLoadingCatalog = false;
      if (!_disposed) notifyListeners();
    }
  }

  // Recent movie searches, so repeat queries render instantly.
  final Map<String, ({DateTime at, List<MediaTitle> results})>
  _movieSearchCache = {};

  /// Movie search, progressive: local catalog matches and each addon's
  /// results are pushed through [onPartial] as soon as they land
  /// instead of waiting for the slowest addon (previously the whole
  /// search blocked up to the 8s per-request timeout). Total wait is
  /// capped; [MovieSearchOutcome.timedOut] says some addons were cut.
  Future<MovieSearchOutcome> searchMovies(
    String query, {
    void Function(List<MediaTitle> partial)? onPartial,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const MovieSearchOutcome([]);
    final cached = _movieSearchCache[q.toLowerCase()];
    if (cached != null &&
        DateTime.now().difference(cached.at) < const Duration(minutes: 5)) {
      onPartial?.call(cached.results);
      return MovieSearchOutcome(cached.results, fromCache: true);
    }
    final merged = <String, MediaTitle>{};
    // Instant first paint from the already-loaded home catalog.
    final lower = q.toLowerCase();
    for (final m in mediaCatalog) {
      if (m.title.toLowerCase().contains(lower) ||
          m.originalTitle.toLowerCase().contains(lower)) {
        merged['${m.type}:${m.id}'] = m;
      }
    }
    if (merged.isNotEmpty) onPartial?.call(merged.values.toList());
    Object? lastError;
    var pending = 0;
    final tasks = <Future<void>>[];
    for (final addon in stremioAddons.where(
      (a) => a.enabled && a.resources.contains('catalog'),
    )) {
      for (final type in const ['movie', 'series']) {
        if (!addon.types.contains(type)) continue;
        pending++;
        tasks.add(() async {
          try {
            final items = await stremioService.fetchCatalog(
              addon,
              type: type,
              search: q,
              timeout: const Duration(seconds: 6),
            );
            var changed = false;
            for (final m in items) {
              if (merged.putIfAbsent('${m.type}:${m.id}', () => m) == m) {
                changed = true;
              }
            }
            if (changed) onPartial?.call(merged.values.toList());
          } catch (e) {
            lastError = e;
          } finally {
            pending--;
          }
        }());
      }
    }
    if (tasks.isEmpty) {
      return MovieSearchOutcome(
        merged.values.toList(),
        error: merged.isEmpty ? '没有启用的片库插件，请在插件中心添加' : null,
      );
    }
    var timedOut = false;
    try {
      await Future.wait(tasks).timeout(const Duration(seconds: 5));
    } on TimeoutException {
      timedOut = pending > 0;
    }
    final results = merged.values.toList();
    if (results.isNotEmpty) {
      _movieSearchCache[q.toLowerCase()] = (
        at: DateTime.now(),
        results: results,
      );
      if (_movieSearchCache.length > 30) {
        _movieSearchCache.remove(_movieSearchCache.keys.first);
      }
    }
    return MovieSearchOutcome(
      results,
      timedOut: timedOut,
      error: results.isEmpty
          ? (timedOut
                ? '搜索超时，插件没响应，检查网络或代理后重试'
                : lastError != null
                ? '搜索失败：$lastError'
                : null)
          : null,
    );
  }

  void toggleWatchlist(String mediaId) {
    if (!movieWatchlist.add(mediaId)) movieWatchlist.remove(mediaId);
    _persist();
    notifyListeners();
  }

  void addStremioAddon(StremioAddon addon) {
    stremioAddons.removeWhere(
      (a) => a.id == addon.id || a.manifestUrl == addon.manifestUrl,
    );
    stremioAddons.insert(0, addon);
    _persist();
    notifyListeners();
    unawaited(loadMovieCatalog(force: true));
  }

  void toggleStremioAddon(String id) {
    stremioAddons = stremioAddons
        .map((a) => a.id == id ? a.copyWith(enabled: !a.enabled) : a)
        .toList();
    _persist();
    notifyListeners();
    unawaited(loadMovieCatalog(force: true));
  }

  /// Every addon can be deleted, including defaults. Deleted defaults
  /// stay deleted across restarts; [restoreDefaultStremioAddons] adds
  /// back whichever defaults are missing.
  void removeStremioAddon(String id) {
    stremioAddons.removeWhere((a) => a.id == id);
    _persist();
    notifyListeners();
    unawaited(loadMovieCatalog(force: true));
  }

  int restoreDefaultStremioAddons() {
    var added = 0;
    for (final d in AppDefaults.defaultStremioAddons()) {
      if (!stremioAddons.any((a) => a.id == d.id)) {
        stremioAddons.add(d);
        added++;
      }
    }
    if (added > 0) {
      _persist();
      notifyListeners();
      unawaited(loadMovieCatalog(force: true));
    }
    return added;
  }

  void updateSubtitleProvider(String id, {bool? enabled, String? apiKey}) {
    subtitleProviders = subtitleProviders
        .map(
          (p) => p.id == id
              ? p.copyWith(enabled: enabled ?? p.enabled, apiKey: apiKey ?? p.apiKey)
              : p,
        )
        .toList();
    _persist();
    notifyListeners();
  }

  void updateSubtitleStyle(SubtitleStyleConfig next) {
    subtitleStyle = next;
    notifyListeners();
  }

  /// Identity for history dedupe. The same song played from different
  /// sources (Kuwo vs Netease) has different track ids, so music entries
  /// dedupe on normalized title + artist (subtitle is "artist · source").
  static String historyKey(HistoryItem h) {
    if (h.section == AppSection.music) {
      final artist = h.subtitle.split('·').first.trim().toLowerCase();
      return 'music|${h.title.trim().toLowerCase()}|$artist';
    }
    return '${h.section.name}|${h.id}';
  }

  /// History with same-song duplicates collapsed, newest first. Also
  /// cleans up duplicates already stored by older versions at display.
  List<HistoryItem> get dedupedHistory {
    final seen = <String>{};
    return [
      for (final h in history)
        if (seen.add(historyKey(h))) h,
    ];
  }

  void recordHistory(HistoryItem item) {
    history.removeWhere(
      (h) =>
          (h.id == item.id && h.section == item.section) ||
          historyKey(h) == historyKey(item),
    );
    history.insert(0, item);
    if (history.length > 30) history = history.take(30).toList();
    _persist();
    notifyListeners();
  }

  void addVideoWatchSeconds(int seconds) {
    if (seconds <= 0) return;
    _videoSecondsAccum += seconds;
    while (_videoSecondsAccum >= 3600) {
      _videoSecondsAccum -= 3600;
      totalVideoHours += 1;
    }
    _persist();
  }

  // Music & Plugins
  void toggleLikeTrack(String id) {
    if (!likedTrackIds.add(id)) likedTrackIds.remove(id);
    _persist();
    notifyListeners();
  }

  void addMusicPlugin(MusicPlugin plugin) {
    musicPlugins.removeWhere((p) => p.id == plugin.id || p.url == plugin.url);
    // Newly added plugin goes first: appended at the end it looked
    // like the add had failed (list not scrolled, switch off).
    musicPlugins.insert(0, plugin);
    _persist();
    notifyListeners();
  }

  /// Builtin sources can be deleted too; [restoreDefaultMusicPlugins]
  /// brings back whichever builtin sources are missing.
  void removeMusicPlugin(String id) {
    musicPlugins.removeWhere((p) => p.id == id);
    _persist();
    notifyListeners();
  }

  int restoreDefaultMusicPlugins() {
    var added = 0;
    for (final d in AppDefaults.defaultMusicPlugins()) {
      if (!musicPlugins.any((p) => p.id == d.id)) {
        musicPlugins.add(d);
        added++;
      }
    }
    if (added > 0) {
      musicPlugins.sort((a, b) => a.priority.compareTo(b.priority));
      _persist();
      notifyListeners();
    }
    return added;
  }

  void toggleMusicPlugin(String id) {
    musicPlugins = musicPlugins
        .map((p) => p.id == id ? p.copyWith(enabled: !p.enabled) : p)
        .toList();
    _persist();
    notifyListeners();
  }

  void setDefaultMusicPlugin(String id) {
    musicPlugins = musicPlugins
        .map((p) => p.copyWith(isDefaultPlayback: p.id == id))
        .toList();
    _persist();
    notifyListeners();
  }

  void updateMusicPluginSetting(String pluginId, String key, dynamic value) {
    musicPlugins = musicPlugins.map((p) {
      if (p.id != pluginId) return p;
      final nextValues = Map<String, dynamic>.from(p.settingsValues);
      nextValues[key] = value;
      return p.copyWith(settingsValues: nextValues);
    }).toList();
    _persist();
    notifyListeners();
  }

  void updateMusicPluginHealth(String id, bool healthy, int latencyMs) {
    musicPlugins = musicPlugins
        .map((p) => p.id == id ? p.copyWith(healthy: healthy, latencyMs: latencyMs) : p)
        .toList();
    _persist();
    notifyListeners();
  }

  void addPlaylist(MusicPlaylist playlist) {
    playlists.insert(0, playlist);
    _persist();
    notifyListeners();
  }

  void removePlaylist(String id) {
    playlists.removeWhere((p) => p.id == id);
    _persist();
    notifyListeners();
  }


  /// Online search: builtin Kuwo/Netease (if enabled) merged with any
  /// enabled Eclipse plugins. Throws with a readable reason when every
  /// enabled source failed; returns [] when sources answered with nothing.
  /// Charts: Apple Music CN most-played, Netease hot, QQ Music hot and
  /// Kugou TOP500 — four different sources. QQ/Kugou are chart data
  /// only; playback still matches Kuwo/Netease strictly.
  /// (Spotify charts need OAuth, intentionally not integrated.)
  Future<MusicChart> fetchChart(int index) => switch (index) {
    1 => musicSourceService.fetchNeteaseChart('3778678', '热歌榜'),
    2 => musicSourceService.fetchQqChart(),
    3 => musicSourceService.fetchKugouChart(),
    _ => musicSourceService.fetchAppleChart(),
  };

  static const chartNames = [
    'Apple Music 热门',
    '网易云热歌榜',
    'QQ音乐热歌榜',
    '酷狗 TOP500',
  ];

  /// Plays a chart entry: Netease entries directly, other entries via
  /// strict title+artist match on Kuwo/Netease. Returns an error
  /// message when nothing matched, null on success.
  Future<String?> playChartEntry(
    ChartEntry entry, {
    List<ChartEntry>? chartEntries,
  }) async {
    // Whole chart becomes the queue so finishing a song auto-advances
    // to the next chart entry instead of stopping after one track.
    final queue = (chartEntries ?? [entry])
        .map((e) => e.toQueueTrack())
        .toList();
    final target = entry.toQueueTrack();
    final ok = await playTrack(target, queue: queue);
    return ok ? null : (musicError ?? '播放失败');
  }

  Future<List<MusicTrack>> searchMusic(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final merged = <MusicTrack>[];
    final errors = <String>[];
    var anySource = false;
    if (kuwoEnabled || neteaseEnabled) {
      anySource = true;
      try {
        merged.addAll(
          await musicSourceService.searchAll(
            q,
            kuwoEnabled: kuwoEnabled,
            neteaseEnabled: neteaseEnabled,
          ),
        );
      } catch (e) {
        errors.add('$e');
      }
    }
    for (final plugin in musicPlugins.where(
      (p) => p.enabled && p.format == MusicPluginFormat.eclipse,
    )) {
      anySource = true;
      try {
        merged.addAll(await musicPluginService.searchTracks(plugin, q));
      } catch (e) {
        errors.add('${plugin.name}：$e');
      }
    }
    if (!anySource) {
      throw Exception('没有启用的音源，请在插件管理里打开酷我/网易云或添加插件');
    }
    if (merged.isEmpty && errors.isNotEmpty) {
      throw Exception(errors.join('；'));
    }
    return merged;
  }

  Future<ResolvedAudio?> _resolveTrackAudio(
    MusicTrack track, {
    MusicQuality? quality,
  }) async {
    final q = quality ?? musicQuality;
    switch (track.source) {
      case 'local':
        // Downloaded file on disk: streamUrl holds the absolute path.
        if (track.streamUrl == null || track.streamUrl!.isEmpty) return null;
        return ResolvedAudio(
          url: track.streamUrl!,
          qualityLabel: track.bitrateLabel,
          format: track.codec.toLowerCase(),
          degraded: false,
        );
      case 'kuwo':
        return musicSourceService.resolveKuwoQuality(
          track.sourceTrackId,
          quality: q,
        );
      case 'netease':
        return musicSourceService.resolveNeteaseQuality(
          track.sourceTrackId,
          quality: q,
        );
      default:
        if (track.streamUrl != null && track.streamUrl!.startsWith('http')) {
          return ResolvedAudio(
            url: track.streamUrl!,
            qualityLabel: '直链音源',
            format: audioFormatFromUrl(track.streamUrl!),
            degraded: false,
          );
        }
        final plugin = musicPlugins.where((p) => p.id == track.source).firstOrNull;
        if (plugin != null) {
          final url = await musicPluginService.resolveStreamUrl(plugin, track.id);
          if (url == null || url.isEmpty) return null;
          return ResolvedAudio(
            url: url,
            qualityLabel: '插件音源',
            format: audioFormatFromUrl(url),
            degraded: false,
          );
        }
        // Imported track without a source: strict-match on Kuwo first.
        if (kuwoEnabled) {
          final found = await musicSourceService.searchKuwo(
            '${track.title} ${track.artist}',
          );
          final match = BuiltinMusicService.strictMatch(
            found,
            track.title,
            track.artist,
          );
          if (match != null) {
            return musicSourceService.resolveKuwoQuality(
              match.sourceTrackId,
              quality: q,
            );
          }
        }
        return null;
    }
  }

  AudioSource _audioSourceFor(String url, MusicTrack track) =>
      url.startsWith('http')
      ? AudioSource.uri(Uri.parse(url), headers: _headersFor(track))
      : AudioSource.file(url);

  Map<String, String>? _headersFor(MusicTrack track) =>
      track.source == 'kuwo'
      ? BuiltinMusicService.kuwoHeaders
      : track.source == 'netease'
      ? BuiltinMusicService.neteaseHeaders
      : null;

  /// Changes quality, persists it, and re-resolves the playing track
  /// keeping the current position.
  Future<void> setMusicQuality(MusicQuality quality) async {
    if (musicQuality == quality) return;
    musicQuality = quality;
    _persist();
    notifyListeners();
    final track = activeTrack;
    if (track == null || _audioPlayer == null) return;
    final position = musicPosition;
    final wasPlaying = isMusicPlaying;
    final generation = ++_playGeneration;
    isResolvingTrack = true;
    notifyListeners();
    ResolvedAudio? audio;
    try {
      audio = await _resolveTrackAudio(track, quality: quality);
    } catch (e) {
      musicError = '切换音质取链失败：$e';
    }
    if (generation != _playGeneration) return;
    isResolvingTrack = false;
    if (audio == null) {
      musicError = '切换音质失败：当前音源没有可用链接，已保持原音质播放';
      notifyListeners();
      return;
    }
    try {
      await _audioPlayer!.setAudioSource(
        _audioSourceFor(audio.url, track),
      );
      await _audioPlayer!.setSpeed(musicSpeed);
      if (position > Duration.zero) await _audioPlayer!.seek(position);
      _applyQualityLabel(audio);
      activeTrack = track.copyWith(streamUrl: audio.url);
      if (wasPlaying) unawaited(_audioPlayer!.play().catchError((_) {}));
    } catch (e) {
      musicError = '切换音质播放失败：$e';
    }
    notifyListeners();
  }

  void _applyQualityLabel(ResolvedAudio audio) {
    actualQualityLabel = audio.qualityLabel;
    qualityNotice =
        audio.degraded && musicQuality != MusicQuality.auto
        ? '所选${musicQuality.label}不可用，已自动降档为 ${audio.qualityLabel}'
        : null;
  }

  /// Downloads a track at the selected quality (auto = highest
  /// available), with the same Kuwo -> Netease fallback as playback.
  /// Returns the record, or null with [downloadErrors] explaining why.
  Future<DownloadedTrack?> downloadTrack(MusicTrack track) async {
    final existing = downloadedTracks[track.id];
    if (existing != null) {
      final f = await musicDownloadService.fileFor(existing);
      if (await f.exists()) return existing;
      downloadedTracks.remove(track.id);
    }
    if (downloadStatuses[track.id] == TrackDownloadStatus.downloading) {
      return null;
    }
    downloadStatuses[track.id] = TrackDownloadStatus.downloading;
    downloadProgress[track.id] = 0;
    downloadErrors.remove(track.id);
    notifyListeners();
    Object? lastError;
    final attempts = <MusicTrack>[track];
    for (var i = 0; i < attempts.length; i++) {
      final attempt = attempts[i];
      try {
        final audio = await _resolveTrackAudio(attempt);
        if (audio == null) {
          throw Exception('当前音源没有可用下载链接');
        }
        final downloaded = await musicDownloadService.download(
          track: track,
          audio: audio,
          headers: _headersFor(attempt),
          onProgress: (progress) {
            downloadProgress[track.id] = progress;
            notifyListeners();
          },
        );
        downloadedTracks[track.id] = downloaded;
        downloadStatuses[track.id] = TrackDownloadStatus.done;
        downloadProgress.remove(track.id);
        _persist();
        notifyListeners();
        return downloaded;
      } catch (e) {
        lastError = e;
        if (i == 0 && (track.source == 'kuwo' || track.source == 'netease')) {
          final fallback = await _oppositeFallbackTrack(track);
          if (fallback != null) attempts.add(fallback);
        }
      }
    }
    downloadStatuses[track.id] = TrackDownloadStatus.failed;
    downloadProgress.remove(track.id);
    downloadErrors[track.id] = '下载失败：$lastError'
        '${attempts.length > 1 ? '（已尝试另一音源兜底）' : ''}';
    notifyListeners();
    return null;
  }

  Future<void> deleteDownload(String trackId) async {
    final record = downloadedTracks.remove(trackId);
    downloadStatuses.remove(trackId);
    downloadErrors.remove(trackId);
    if (record != null) await musicDownloadService.delete(record);
    _persist();
    notifyListeners();
  }

  /// Downloaded records, newest first (for the 已下载 list).
  List<DownloadedTrack> get downloadedList =>
      downloadedTracks.values.toList()
        ..sort((a, b) => b.downloadedAtMs.compareTo(a.downloadedAtMs));

  int get downloadedTotalBytes =>
      downloadedTracks.values.fold(0, (sum, d) => sum + d.bytes);

  /// Re-scan the download directory (old files, Files-app changes).
  Future<void> refreshDownloads() async {
    try {
      downloadedTracks = await musicDownloadService.scanDownloads(
        downloadedTracks,
      );
      _persist();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> clearAllDownloads() async {
    await musicDownloadService.deleteAllFiles();
    downloadedTracks = {};
    downloadStatuses.clear();
    downloadErrors.clear();
    _persist();
    notifyListeners();
  }

  MusicTrack _localTrackFor(DownloadedTrack d, String path) => MusicTrack(
    id: d.trackId,
    title: d.title,
    artist: d.artist,
    album: '已下载',
    durationSeconds: 0,
    paletteStart: 0xFF1F2937,
    paletteEnd: 0xFF09090B,
    streamUrl: path,
    codec: d.format,
    bitrateLabel: d.qualityLabel,
    sourcePluginName: '本地文件',
    source: 'local',
  );

  /// Plays a downloaded file from disk; the whole download list becomes
  /// the queue so next/previous walk local files.
  Future<bool> playDownloaded(DownloadedTrack record) async {
    final file = await musicDownloadService.fileFor(record);
    if (!await file.exists()) {
      musicError = '下载文件已不存在，请重新下载';
      notifyListeners();
      await refreshDownloads();
      return false;
    }
    final queue = <MusicTrack>[];
    for (final d in downloadedList) {
      final f = await musicDownloadService.fileFor(d);
      queue.add(_localTrackFor(d, f.path));
    }
    return playTrack(_localTrackFor(record, file.path), queue: queue);
  }

  void hideMiniPlayer() {
    miniPlayerHidden = true;
    notifyListeners();
  }

  Future<MusicTrack?> _kuwoFallbackTrack(MusicTrack track) async {
    if (!kuwoEnabled || track.source == 'kuwo') return null;
    try {
      final found = await musicSourceService.searchKuwo(
        '${track.title} ${track.artist}',
      );
      return BuiltinMusicService.strictMatch(found, track.title, track.artist);
    } catch (_) {
      return null;
    }
  }

  /// Opposite-source strict-match fallback (kuwo <-> netease).
  Future<MusicTrack?> _oppositeFallbackTrack(MusicTrack track) =>
      track.source == 'netease'
          ? _kuwoFallbackTrack(track)
          : _neteaseFallbackTrack(track);

  static String humanizePlaybackError(Object error) {
    final text = '$error';
    if (text.contains('-11850') || text.contains('-11828')) {
      return '播放链接已失效或被源站拒绝';
    }
    if (text.contains('521') || text.contains('502') || text.contains('503')) {
      return '音源接口暂时不可用';
    }
    if (text.contains('403')) return '音源拒绝了请求（可能地区或版权限制）';
    if (text.contains('404')) return '这首歌在该音源不存在或已下架';
    if (text.toLowerCase().contains('timeout')) return '连接音源超时';
    return '播放失败，请换一首或稍后再试';
  }

  Future<MusicTrack?> _neteaseFallbackTrack(MusicTrack track) async {
    if (!neteaseEnabled || track.source == 'netease') return null;
    try {
      final found = await musicSourceService.searchNetease(
        '${track.title} ${track.artist}',
      );
      return BuiltinMusicService.strictMatch(found, track.title, track.artist);
    } catch (_) {
      return null;
    }
  }

  void _ensurePlayer() {
    if (_audioPlayer != null) return;
    // Background playback: Info.plist already declares the audio
    // background mode; configure the session for music playback.
    unawaited(() async {
      try {
        final session = await AudioSession.instance;
        await session.configure(const AudioSessionConfiguration.music());
      } catch (_) {}
    }());
    final player = AudioPlayer();
    _audioPlayer = player;
    _posSub = player.positionStream.listen((pos) {
      musicPosition = pos;
      // Safety net: some streams end without a completed event.
      if (isMusicPlaying &&
          musicDuration > const Duration(seconds: 5) &&
          pos >= musicDuration - const Duration(milliseconds: 250)) {
        _onTrackCompleted();
      }
      notifyListeners();
    });
    _durSub = player.durationStream.listen((dur) {
      if (dur != null && dur > Duration.zero) {
        musicDuration = dur;
        notifyListeners();
      }
    });
    _stateSub = player.playerStateStream.listen((state) {
      isMusicPlaying = state.playing;
      musicProcessingState = state.processingState;
      if (state.playing ||
          state.processingState == ProcessingState.ready) {
        // Playback actually started: the resolving hint must clear even
        // if some awaited future is still pending.
        isResolvingTrack = false;
        if (state.playing) musicError = null;
      }
      if (state.processingState == ProcessingState.completed) {
        _onTrackCompleted();
      }
      notifyListeners();
    });
    // Accumulate real listening time once a minute of actual playback.
    Timer.periodic(const Duration(seconds: 10), (_) {
      if (isMusicPlaying) {
        _musicSecondsAccum += 10;
        if (_musicSecondsAccum >= 60) {
          _musicSecondsAccum -= 60;
          totalMusicMinutes += 1;
          _persist();
          notifyListeners();
        }
      }
    });
  }

  /// Real playback via just_audio. Kuwo first; on resolve/play failure
  /// falls back to a strict-matched Netease track. Returns success.
  Future<bool> playTrack(MusicTrack track, {List<MusicTrack>? queue}) async {
    await stopAudiobook();
    final generation = ++_playGeneration;
    _fallbackTried = false;
    if (queue != null && queue.isNotEmpty) tracks = List.of(queue);
    if (!tracks.any((t) => t.id == track.id)) tracks = [track, ...tracks];
    queueIndex = tracks.indexWhere((t) => t.id == track.id);
    activeTrack = track;
    miniPlayerHidden = false;
    musicPosition = Duration.zero;
    musicDuration = Duration(seconds: track.durationSeconds);
    musicError = null;
    isResolvingTrack = true;
    currentLyrics = track.lyrics;
    recordHistory(
      HistoryItem(
        id: track.id,
        section: AppSection.music,
        title: track.title,
        subtitle: '${track.artist} · ${track.sourcePluginName}',
        progress: 0,
        paletteStart: track.paletteStart,
        paletteEnd: track.paletteEnd,
        updatedAt: DateTime.now(),
      ),
    );
    notifyListeners();
    unawaited(_loadLyrics(track, generation));

    var toPlay = track;
    if (track.source == 'chart') {
      // Chart placeholder: strict-match to a real Kuwo/Netease track.
      try {
        final candidates = await musicSourceService.searchAll(
          '${track.title} ${track.artist}',
          kuwoEnabled: kuwoEnabled,
          neteaseEnabled: neteaseEnabled,
        );
        final match = BuiltinMusicService.strictMatch(
          candidates,
          track.title,
          track.artist,
        );
        if (match == null) {
          if (generation == _playGeneration) {
            musicError = '酷我/网易云没匹配到《${track.title}》- ${track.artist}';
            isResolvingTrack = false;
            notifyListeners();
          }
          return false;
        }
        toPlay = match;
        activeTrack = match;
        musicDuration = Duration(seconds: match.durationSeconds);
        unawaited(_loadLyrics(match, generation));
      } catch (e) {
        if (generation == _playGeneration) {
          musicError = '匹配音源失败：$e';
          isResolvingTrack = false;
          notifyListeners();
        }
        return false;
      }
    }
    final ok = await _playResolved(toPlay, generation);
    if (generation == _playGeneration) {
      isResolvingTrack = false;
      notifyListeners();
    }
    return ok;
  }

  Future<void> _loadLyrics(MusicTrack track, int generation) async {
    List<MusicLyricLine> lyrics = const [];
    try {
      if (track.source == 'kuwo') {
        lyrics = await musicSourceService.lyricsKuwo(track.sourceTrackId);
      } else if (track.source == 'netease') {
        lyrics = await musicSourceService.lyricsNetease(track.sourceTrackId);
      }
    } catch (_) {}
    if (generation == _playGeneration && activeTrack?.id == track.id) {
      currentLyrics = lyrics;
      notifyListeners();
    }
  }

  Future<bool> _playResolved(MusicTrack track, int generation) async {
    _ensurePlayer();
    ResolvedAudio? audio;
    try {
      audio = await _resolveTrackAudio(track);
    } catch (e) {
      musicError = '取链失败：${humanizePlaybackError(e)}';
    }
    if (generation != _playGeneration) return false;
    if (audio == null || audio.url.isEmpty) {
      return _tryFallback(track, generation, '当前音源没有可用播放链接');
    }
    final url = audio.url;
    try {
      await _audioPlayer!.setAudioSource(
        _audioSourceFor(url, track),
      );
      await _audioPlayer!.setSpeed(musicSpeed);
      if (generation != _playGeneration) return false;
      _applyQualityLabel(audio);
      activeTrack = track.copyWith(streamUrl: url);
      // just_audio's play() future completes only when playback pauses
      // or ends; awaiting it kept "正在取播放链接…" up for the whole
      // song. Clear resolving now and fire play without awaiting.
      isResolvingTrack = false;
      musicError = null;
      isMusicPlaying = true;
      notifyListeners();
      unawaited(
        _audioPlayer!.play().catchError((Object e) {
          if (generation == _playGeneration) {
            musicError = '播放失败：${humanizePlaybackError(e)}';
            notifyListeners();
          }
        }),
      );
      return true;
    } catch (e) {
      if (generation != _playGeneration) return false;
      return _tryFallback(track, generation, humanizePlaybackError(e));
    }
  }

  Future<bool> _tryFallback(
    MusicTrack track,
    int generation,
    String reason,
  ) async {
    if (!_fallbackTried) {
      _fallbackTried = true;
      final fallback = await _oppositeFallbackTrack(track);
      if (fallback != null && generation == _playGeneration) {
        activeTrack = fallback;
        musicDuration = Duration(seconds: fallback.durationSeconds);
        notifyListeners();
        unawaited(_loadLyrics(fallback, generation));
        final ok = await _playResolved(fallback, generation);
        if (ok) return true;
      }
    }
    if (generation == _playGeneration) {
      isMusicPlaying = false;
      musicError = '$reason（已尝试另一音源兜底，仍失败）';
      notifyListeners();
    }
    return false;
  }

  Future<void> toggleMusicPlayPause() async {
    if (activeTrack == null) {
      if (tracks.isNotEmpty) await playTrack(tracks.first);
      return;
    }
    try {
      if (isMusicPlaying) {
        await _audioPlayer?.pause();
      } else {
        miniPlayerHidden = false;
        unawaited(_audioPlayer?.play().catchError((_) {}) ?? Future.value());
      }
    } catch (e) {
      musicError = '播放失败：$e';
      notifyListeners();
    }
  }

  void seekMusic(Duration target) {
    musicPosition = target;
    _audioPlayer?.seek(target).catchError((_) {});
    notifyListeners();
  }

  void setMusicSpeed(double speed) {
    musicSpeed = speed;
    _audioPlayer?.setSpeed(speed).catchError((_) {});
    notifyListeners();
  }

  void toggleMusicShuffle() {
    musicShuffle = !musicShuffle;
    notifyListeners();
  }

  void toggleMusicRepeat() {
    musicRepeatMode = switch (musicRepeatMode) {
      MusicRepeatMode.all => MusicRepeatMode.one,
      MusicRepeatMode.one => MusicRepeatMode.off,
      MusicRepeatMode.off => MusicRepeatMode.all,
    };
    notifyListeners();
  }

  /// Pure queue-advance decision, unit-tested. Returns the next
  /// index or null to stop. Manual skip always wraps; auto-advance
  /// honours repeat-one / shuffle / repeat-all / stop-at-end.
  static int? nextQueueIndex({
    required int length,
    required int current,
    required bool shuffle,
    required MusicRepeatMode repeatMode,
    required bool manual,
    Random? random,
  }) {
    if (length <= 0) return null;
    if (length == 1) {
      return (manual || repeatMode != MusicRepeatMode.off) ? 0 : null;
    }
    if (!manual && repeatMode == MusicRepeatMode.one) {
      return current.clamp(0, length - 1);
    }
    if (shuffle) {
      final rng = random ?? Random();
      var next = rng.nextInt(length - 1);
      if (next >= current) next += 1;
      return next;
    }
    if (current + 1 < length) return current + 1;
    if (manual || repeatMode == MusicRepeatMode.all) return 0;
    return null;
  }

  void _onTrackCompleted() {
    // Completed can fire twice (state + position safety net).
    if (_completedGeneration == _playGeneration) return;
    _completedGeneration = _playGeneration;
    isMusicPlaying = false;
    if (tracks.isEmpty) return;
    final current = queueIndex >= 0
        ? queueIndex
        : tracks.indexWhere((t) => t.id == activeTrack?.id);
    final next = nextQueueIndex(
      length: tracks.length,
      current: current < 0 ? 0 : current,
      shuffle: musicShuffle,
      repeatMode: musicRepeatMode,
      manual: false,
    );
    if (next == null) {
      musicPosition = Duration.zero;
      notifyListeners();
      return;
    }
    unawaited(playTrack(tracks[next], queue: tracks));
  }

  void skipNextTrack() {
    if (tracks.isEmpty) return;
    final current = queueIndex >= 0
        ? queueIndex
        : tracks.indexWhere((t) => t.id == activeTrack?.id);
    final next = nextQueueIndex(
      length: tracks.length,
      current: current < 0 ? -1 : current,
      shuffle: musicShuffle,
      repeatMode: musicRepeatMode,
      manual: true,
    );
    if (next != null) unawaited(playTrack(tracks[next], queue: tracks));
  }

  void skipPreviousTrack() {
    if (tracks.isEmpty) return;
    final current = queueIndex >= 0 ? queueIndex : 0;
    final prevIdx = (current - 1 + tracks.length) % tracks.length;
    unawaited(playTrack(tracks[prevIdx], queue: tracks));
  }

  // Novels & Legado Book Sources
  void addBookSources(List<LegadoBookSource> incoming) {
    for (final src in incoming) {
      bookSources.removeWhere(
        (s) =>
            s.bookSourceName == src.bookSourceName &&
            s.bookSourceUrl == src.bookSourceUrl,
      );
      bookSources.insert(0, src);
    }
    _persist();
    notifyListeners();
  }

  /// Last search latency per book source; slow/failed rank last.
  final Map<String, int> _bookSourceRank = {};

  int bookSourceRank(String name) => _bookSourceRank[name] ?? 0;

  void recordBookSourceSpeed(String name, int ms, {bool failed = false}) {
    _bookSourceRank[name] = failed ? ms + 60000 : ms;
  }

  void enableAllBookSources() {
    bookSources = bookSources.map((s) => s.copyWith(enabled: true)).toList();
    _persist();
    notifyListeners();
  }

  void toggleBookSource(String name, String url) {
    bookSources = bookSources
        .map(
          (s) => s.bookSourceName == name && s.bookSourceUrl == url
              ? s.copyWith(enabled: !s.enabled)
              : s,
        )
        .toList();
    _persist();
    notifyListeners();
  }

  void removeBookSource(String name, String url) {
    bookSources.removeWhere(
      (s) => s.bookSourceName == name && s.bookSourceUrl == url,
    );
    _persist();
    notifyListeners();
  }

  LegadoBookSource? sourceForBook(BookItem book) {
    for (final s in bookSources) {
      if (s.bookSourceName == book.sourceName) return s;
    }
    return null;
  }

  void addBookToShelf(BookItem book) {
    final i = books.indexWhere((b) => b.id == book.id);
    if (i == -1) {
      books.insert(0, book.copyWith(isFavorite: true));
    } else {
      books[i] = book.copyWith(
        isFavorite: true,
        currentChapterIndex: books[i].currentChapterIndex,
      );
    }
    _persist();
    notifyListeners();
  }

  void removeBookFromShelf(String bookId) {
    books.removeWhere((b) => b.id == bookId);
    // Reading progress lives on the shelf entry; also drop its
    // history row and stop audiobook playback of the removed book.
    history.removeWhere(
      (h) => h.id == bookId && h.section == AppSection.novels,
    );
    if (activeListeningBook?.id == bookId) {
      activeListeningBook = null;
      isAudiobookPlaying = false;
      unawaited(ttsService.stop());
    }
    _persist();
    notifyListeners();
  }

  void updateBookInShelf(BookItem book) {
    final i = books.indexWhere((b) => b.id == book.id);
    if (i != -1) {
      books[i] = book;
      _persist();
      notifyListeners();
    }
  }

  void updateBookProgress(String bookId, int chapterIndex) {
    final i = books.indexWhere((b) => b.id == bookId);
    if (i == -1) return;
    final prev = books[i].currentChapterIndex;
    books[i] = books[i].copyWith(currentChapterIndex: chapterIndex);
    if (chapterIndex > prev) totalChaptersRead += chapterIndex - prev;
    final updated = books[i];
    recordHistory(
      HistoryItem(
        id: updated.id,
        section: AppSection.novels,
        title: updated.title,
        subtitle:
            updated.chapters.isNotEmpty &&
                chapterIndex < updated.chapters.length
            ? updated.chapters[chapterIndex].title
            : '正在阅读',
        progress: updated.readProgress,
        paletteStart: updated.paletteStart,
        paletteEnd: updated.paletteEnd,
        updatedAt: DateTime.now(),
      ),
    );
    _persist();
    notifyListeners();
  }

  // TTS Audiobook Controls
  void updateTtsConfig(TtsConfig config) {
    ttsConfig = config;
    ttsService.applyConfig(config);
    notifyListeners();
  }

  Future<void> startAudiobook(
    BookItem book, {
    int chapterIndex = 0,
    int paragraphIndex = 0,
  }) async {
    isMusicPlaying = false;
    try {
      await _audioPlayer?.pause();
    } catch (_) {}
    activeListeningBook = book;
    activeListeningChapterIndex = chapterIndex;
    activeListeningParagraphIndex = paragraphIndex;
    isAudiobookPlaying = true;
    notifyListeners();
    await _speakCurrentParagraph();
  }

  Future<void> _speakCurrentParagraph() async {
    final book = activeListeningBook;
    if (book == null || !isAudiobookPlaying) return;
    if (activeListeningChapterIndex >= book.chapters.length) {
      await stopAudiobook();
      return;
    }
    var chapter = book.chapters[activeListeningChapterIndex];
    if (chapter.content.trim().isEmpty) {
      final source = sourceForBook(book);
      if (source != null && (chapter.url?.isNotEmpty ?? false)) {
        try {
          final content = await bookSourceService.fetchChapterContent(
            source,
            chapter,
          );
          chapter = chapter.copyWith(content: content);
          final chapters = List<BookChapter>.of(book.chapters);
          chapters[activeListeningChapterIndex] = chapter;
          activeListeningBook = book.copyWith(chapters: chapters);
          updateBookInShelf(activeListeningBook!);
        } catch (_) {
          await stopAudiobook();
          return;
        }
      }
    }
    final paragraphs = chapter.content
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (activeListeningParagraphIndex >= paragraphs.length) {
      if (ttsConfig.autoNextChapter &&
          activeListeningChapterIndex + 1 < book.chapters.length) {
        activeListeningChapterIndex += 1;
        activeListeningParagraphIndex = 0;
        updateBookProgress(book.id, activeListeningChapterIndex);
        notifyListeners();
        await _speakCurrentParagraph();
      } else {
        await stopAudiobook();
      }
      return;
    }
    await ttsService.speakParagraph(
      paragraphs[activeListeningParagraphIndex],
      config: ttsConfig,
      onComplete: () {
        if (!isAudiobookPlaying) return;
        activeListeningParagraphIndex += 1;
        notifyListeners();
        _speakCurrentParagraph();
      },
      onError: () {
        isAudiobookPlaying = false;
        notifyListeners();
      },
    );
  }

  Future<void> toggleAudiobookPlayPause() async {
    if (activeListeningBook == null) return;
    if (isAudiobookPlaying) {
      isAudiobookPlaying = false;
      await ttsService.stop();
    } else {
      isAudiobookPlaying = true;
      await _speakCurrentParagraph();
    }
    notifyListeners();
  }

  Future<void> stopAudiobook() async {
    if (!isAudiobookPlaying && activeListeningBook == null) return;
    isAudiobookPlaying = false;
    await ttsService.stop();
    notifyListeners();
  }

  // IPTV
  void toggleIptvFavorite(String channelId) {
    iptvChannels = iptvChannels
        .map((c) => c.id == channelId ? c.copyWith(isFavorite: !c.isFavorite) : c)
        .toList();
    _persist();
    notifyListeners();
  }

  TvboxConfig? get activeTvboxConfig {
    for (final c in tvboxConfigs) {
      if (c.id == activeTvboxConfigId) return c;
    }
    return tvboxConfigs.isEmpty ? null : tvboxConfigs.first;
  }

  void addTvboxConfig(TvboxConfig config) {
    tvboxConfigs.removeWhere((c) => c.id == config.id);
    tvboxConfigs.insert(0, config);
    activeTvboxConfigId = config.id;
    _persist();
    notifyListeners();
  }

  void removeTvboxConfig(String id) {
    tvboxConfigs.removeWhere((c) => c.id == id);
    if (activeTvboxConfigId == id) {
      activeTvboxConfigId = tvboxConfigs.isEmpty ? null : tvboxConfigs.first.id;
    }
    _persist();
    notifyListeners();
  }

  void setActiveTvboxConfig(String id) {
    activeTvboxConfigId = id;
    _persist();
    notifyListeners();
  }

  void addIptvSource(IptvPlaylistSource source, List<IptvChannel> channels) {
    iptvSources.removeWhere((s) => s.id == source.id || s.url == source.url);
    iptvSources.insert(0, source);
    // Re-adding a source replaces its old channels instead of duplicating.
    final kept = iptvChannels.where((c) => c.sourceId != source.id).toList();
    final existingUrls = kept.map((c) => c.streamUrl).toSet();
    iptvChannels = [
      ...channels
          .where((c) => !existingUrls.contains(c.streamUrl))
          .map((c) => c.copyWith(sourceId: source.id)),
      ...kept,
    ];
    _persist();
    notifyListeners();
  }

  /// Deleting a source also deletes the channels that came from it.
  void removeIptvSource(String sourceId) {
    iptvSources.removeWhere((s) => s.id == sourceId);
    iptvChannels.removeWhere((c) => c.sourceId == sourceId);
    _persist();
    notifyListeners();
  }

  void setIptvChannels(List<IptvChannel> channels) {
    iptvChannels = channels;
    _persist();
    notifyListeners();
  }

  void updateChannelLatency(String id, int latencyMs) {
    iptvChannels = iptvChannels
        .map((c) => c.id == id ? c.copyWith(latencyMs: latencyMs) : c)
        .toList();
    notifyListeners();
  }


  // Sleep Timer
  void setSleepTimerMinutes(int minutes) {
    _sleepTimer?.cancel();
    if (minutes <= 0) {
      sleepTimerRemainingSeconds = 0;
      notifyListeners();
      return;
    }
    sleepTimerRemainingSeconds = minutes * 60;
    notifyListeners();
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (sleepTimerRemainingSeconds <= 1) {
        t.cancel();
        sleepTimerRemainingSeconds = 0;
        if (isMusicPlaying) toggleMusicPlayPause();
        if (isAudiobookPlaying) stopAudiobook();
      } else {
        sleepTimerRemainingSeconds -= 1;
      }
      notifyListeners();
    });
  }

  // Backup / Restore / WebDAV
  void updateWebDav(String url, String user) {
    webDavUrl = url.trim();
    webDavUser = user.trim();
    _persist();
    notifyListeners();
  }

  String exportBackupJson() => const JsonEncoder.withIndent('  ').convert({
    'app': 'OmniVerse',
    'version': '1.0.3',
    'exportedAt': DateTime.now().toIso8601String(),
    'musicUiStyle': musicUiStyle.id,
    'stremioAddons': stremioAddons.map((e) => e.toJson()).toList(),
    'subtitleProviders': subtitleProviders.map((e) => e.toJson()).toList(),
    'musicPlugins': musicPlugins.map((e) => e.toJson()).toList(),
    'playlists': playlists.map((e) => e.toJson()).toList(),
    'bookSources': bookSources.map((e) => e.toJson()).toList(),
    'books': books.map((e) => e.toJson()).toList(),
    'iptvSources': iptvSources.map((e) => e.toJson()).toList(),
    'tvboxConfigs': tvboxConfigs.map((e) => e.toJson()).toList(),
    'iptvChannels': iptvChannels.map((e) => e.toJson()).toList(),
    'likedTrackIds': likedTrackIds.toList(),
    'movieWatchlist': movieWatchlist.toList(),
    'stats': {
      'musicMinutes': totalMusicMinutes,
      'videoHours': totalVideoHours,
      'chapters': totalChaptersRead,
    },
  });

  int importBackupJson(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('备份文件不是有效的 JSON 对象');
    }
    final map = decoded;
    var count = 0;
    List<T> listOf<T>(String key, T Function(Map<String, dynamic>) f) =>
        (map[key] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map(f)
            .toList() ??
        [];
    if (map.containsKey('stremioAddons')) {
      stremioAddons = SeedMigration.cleanAddons(
        listOf('stremioAddons', StremioAddon.fromJson),
        restoreDefaults: false,
      );
      count += stremioAddons.length;
    }
    if (map.containsKey('musicPlugins')) {
      musicPlugins = SeedMigration.cleanPlugins(
        listOf('musicPlugins', MusicPlugin.fromJson),
        restoreDefaults: false,
      );
      count += musicPlugins.length;
    }
    if (map.containsKey('subtitleProviders')) {
      subtitleProviders = SeedMigration.cleanSubtitleProviders(
        listOf('subtitleProviders', SubtitleProvider.fromJson),
      );
      count += subtitleProviders.length;
    }
    if (map.containsKey('playlists')) {
      playlists = SeedMigration.cleanPlaylists(
        listOf('playlists', MusicPlaylist.fromJson),
      );
      count += playlists.length;
    }
    if (map.containsKey('bookSources')) {
      bookSources = SeedMigration.cleanBookSources(
        listOf('bookSources', LegadoBookSource.fromJson),
      );
      count += bookSources.length;
    }
    if (map.containsKey('books')) {
      books = SeedMigration.cleanBooks(listOf('books', BookItem.fromJson));
      count += books.length;
    }
    if (map['tvboxConfigs'] is List) {
      tvboxConfigs = (map['tvboxConfigs'] as List)
          .whereType<Map>()
          .map((e) => TvboxConfig.fromJson(Map<String, dynamic>.from(e)))
          .where((c) => c.sites.isNotEmpty)
          .toList();
      activeTvboxConfigId = tvboxConfigs.isEmpty ? null : tvboxConfigs.first.id;
      count += tvboxConfigs.length;
    }
    if (map.containsKey('iptvSources')) {
      iptvSources = SeedMigration.cleanIptvSources(
        listOf('iptvSources', IptvPlaylistSource.fromJson),
      );
      count += iptvSources.length;
    }
    if (map.containsKey('iptvChannels')) {
      iptvChannels = SeedMigration.cleanChannels(
        listOf('iptvChannels', IptvChannel.fromJson),
      );
      count += iptvChannels.length;
    }
    if (map['likedTrackIds'] is List) {
      likedTrackIds
        ..clear()
        ..addAll((map['likedTrackIds'] as List).map((e) => e.toString()));
    }
    if (map['movieWatchlist'] is List) {
      movieWatchlist
        ..clear()
        ..addAll((map['movieWatchlist'] as List).map((e) => e.toString()));
    }
    if (count == 0) {
      throw const FormatException('备份里没有可恢复的数据');
    }
    _persist();
    notifyListeners();
    unawaited(loadMovieCatalog(force: true));
    return count;
  }

  String _webDavFileUrl() {
    final base = webDavUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) throw Exception('请先填写 WebDAV 地址');
    return base.endsWith('.json') ? base : '$base/omniverse-backup.json';
  }

  Map<String, String> _webDavHeaders(String password) => {
    'Authorization':
        'Basic ${base64Encode(utf8.encode('$webDavUser:$password'))}',
    'Content-Type': 'application/json; charset=utf-8',
  };

  Future<void> uploadBackupToWebDav(String password) async {
    final res = await _http
        .put(
          Uri.parse(_webDavFileUrl()),
          headers: _webDavHeaders(password),
          body: exportBackupJson(),
        )
        .timeout(const Duration(seconds: 20));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('WebDAV 上传失败：HTTP ${res.statusCode}');
    }
  }

  Future<int> downloadBackupFromWebDav(String password) async {
    final res = await _http
        .get(Uri.parse(_webDavFileUrl()), headers: _webDavHeaders(password))
        .timeout(const Duration(seconds: 20));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('WebDAV 下载失败：HTTP ${res.statusCode}');
    }
    return importBackupJson(utf8.decode(res.bodyBytes));
  }

  @override
  void dispose() {
    _disposed = true;
    _sleepTimer?.cancel();
    _posSub?.cancel();
    _durSub?.cancel();
    _stateSub?.cancel();
    _audioPlayer?.dispose();
    ttsService.stop();
    super.dispose();
  }
}

extension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
