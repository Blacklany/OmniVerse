import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/seed_data.dart';
import '../models/media_models.dart';
import 'book_source_service.dart';
import 'iptv_service.dart';
import 'music_plugin_service.dart';
import 'playlist_import_service.dart';
import 'stremio_service.dart';
import 'subtitle_service.dart';
import 'tts_service.dart';

class AppState extends ChangeNotifier {
  AppState() {
    _initDefaults();
  }

  final StremioService stremioService = StremioService();
  final SubtitleService subtitleService = SubtitleService();
  final MusicPluginService musicPluginService = MusicPluginService();
  final PlaylistImportService playlistImportService = PlaylistImportService();
  final BookSourceService bookSourceService = BookSourceService();
  final TtsService ttsService = TtsService();
  final IptvService iptvService = IptvService();

  AudioPlayer? _audioPlayer;
  Timer? _audioSimTimer;
  Timer? _sleepTimer;

  // Navigation & global theme
  AppSection currentSection = AppSection.movies;
  MusicUiStyle musicUiStyle = MusicUiStyle.appleMusic;
  ReaderThemeMode readerTheme = ReaderThemeMode.dark;
  double readerFontSize = 18.0;
  double readerLineHeight = 1.75;
  bool readerAutoScroll = false;
  bool danmakuEnabled = true;

  // Data collections
  late List<StremioAddon> stremioAddons;
  late List<SubtitleProvider> subtitleProviders;
  SubtitleStyleConfig subtitleStyle = const SubtitleStyleConfig();
  late List<MediaTitle> mediaCatalog;
  final Set<String> movieWatchlist = {'tt2285752', 'tt1727587'};

  late List<MusicPlugin> musicPlugins;
  late List<MusicTrack> tracks;
  late List<MusicPlaylist> playlists;
  final Set<String> likedTrackIds = {'trk_1', 'trk_2'};

  late List<LegadoBookSource> bookSources;
  late List<BookItem> books;
  TtsConfig ttsConfig = const TtsConfig();

  late List<IptvPlaylistSource> iptvSources;
  late List<IptvChannel> iptvChannels;

  late List<HistoryItem> history;
  late List<DownloadTask> downloads;

  // Audio playback state
  MusicTrack? activeTrack;
  bool isMusicPlaying = false;
  Duration musicPosition = Duration.zero;
  Duration musicDuration = const Duration(seconds: 226);
  bool musicShuffle = false;
  bool musicRepeat = false;
  double musicSpeed = 1.0;
  int selectedEqPresetIndex = 0;
  List<double> eqBands = List<double>.from(SeedData.eqPresets.first.bands);

  // Audiobook / TTS state
  BookItem? activeListeningBook;
  int activeListeningChapterIndex = 0;
  int activeListeningParagraphIndex = 0;
  bool isAudiobookPlaying = false;
  List<String> availableVoices = const [];

  // Sleep Timer
  int sleepTimerRemainingSeconds = 0;
  bool get hasSleepTimer => sleepTimerRemainingSeconds > 0;

  // Stats (8SPINE Rewind inspired)
  int totalMusicMinutes = 1842;
  int totalVideoHours = 64;
  int totalChaptersRead = 128;

  // WebDAV config
  String webDavUrl = '';
  String webDavUser = '';

  void _initDefaults() {
    stremioAddons = List.of(SeedData.defaultStremioAddons());
    subtitleProviders = List.of(SeedData.defaultSubtitleProviders());
    mediaCatalog = List.of(SeedData.defaultMediaCatalog());
    musicPlugins = List.of(SeedData.defaultMusicPlugins());
    tracks = List.of(SeedData.defaultTracks());
    playlists = List.of(SeedData.defaultPlaylists());
    bookSources = List.of(SeedData.defaultBookSources());
    books = List.of(SeedData.defaultBooks());
    iptvSources = List.of(SeedData.defaultIptvSources());
    iptvChannels = List.of(SeedData.defaultIptvChannels());
    downloads = List.of(SeedData.defaultDownloads());
    activeTrack = tracks.first;
    history = [
      HistoryItem(
        id: 'tt2285752',
        section: AppSection.movies,
        title: '钢铁之泪 · Tears of Steel',
        subtitle: '继续观看 · 34% · 4K HDR',
        progress: 0.34,
        paletteStart: 0xFF1F2937,
        paletteEnd: 0xFF7F1D1D,
        updatedAt: DateTime.now().subtract(const Duration(hours: 2)),
      ),
      HistoryItem(
        id: 'trk_1',
        section: AppSection.music,
        title: '星海漫游 (Neon Drift)',
        subtitle: '林屿 · 24-bit/96kHz FLAC',
        progress: 0.58,
        paletteStart: 0xFF0F766E,
        paletteEnd: 0xFF0F172A,
        updatedAt: DateTime.now().subtract(const Duration(minutes: 45)),
      ),
      HistoryItem(
        id: 'bk_1',
        section: AppSection.novels,
        title: '星海灯塔守望者',
        subtitle: '第一章 · 雾霭中的蓝灯',
        progress: 0.33,
        paletteStart: 0xFF1E3A8A,
        paletteEnd: 0xFF0F172A,
        updatedAt: DateTime.now().subtract(const Duration(hours: 5)),
      ),
      HistoryItem(
        id: 'ch_4k_demo',
        section: AppSection.iptv,
        title: '4K HDR 超清演示台',
        subtitle: 'LIVE · 32ms 低延迟',
        progress: 1.0,
        paletteStart: 0xFF0284C7,
        paletteEnd: 0xFF0F172A,
        updatedAt: DateTime.now().subtract(const Duration(days: 1)),
      ),
    ];
  }

  Future<void> hydrate() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      musicUiStyle = MusicUiStyle.fromId(prefs.getString('music_ui_style'));
      final readerIdx = prefs.getInt('reader_theme');
      if (readerIdx != null &&
          readerIdx >= 0 &&
          readerIdx < ReaderThemeMode.values.length) {
        readerTheme = ReaderThemeMode.values[readerIdx];
      }
      readerFontSize = prefs.getDouble('reader_font_size') ?? 18.0;
      danmakuEnabled = prefs.getBool('danmaku_enabled') ?? true;
      webDavUrl = prefs.getString('webdav_url') ?? '';
      webDavUser = prefs.getString('webdav_user') ?? '';

      final savedStremio = prefs.getString('stremio_addons');
      if (savedStremio != null) {
        final list = jsonDecode(savedStremio) as List;
        stremioAddons = list
            .whereType<Map<String, dynamic>>()
            .map(StremioAddon.fromJson)
            .toList();
      }
      final savedPlugins = prefs.getString('music_plugins');
      if (savedPlugins != null) {
        final list = jsonDecode(savedPlugins) as List;
        musicPlugins = list
            .whereType<Map<String, dynamic>>()
            .map(MusicPlugin.fromJson)
            .toList();
      }
      final savedPlaylists = prefs.getString('music_playlists');
      if (savedPlaylists != null) {
        final list = jsonDecode(savedPlaylists) as List;
        playlists = list
            .whereType<Map<String, dynamic>>()
            .map(MusicPlaylist.fromJson)
            .toList();
      }
      final savedSources = prefs.getString('book_sources');
      if (savedSources != null) {
        final list = jsonDecode(savedSources) as List;
        bookSources = list
            .whereType<Map<String, dynamic>>()
            .map(LegadoBookSource.fromJson)
            .toList();
      }
      final savedSubs = prefs.getString('subtitle_providers');
      if (savedSubs != null) {
        final list = jsonDecode(savedSubs) as List;
        subtitleProviders = list
            .whereType<Map<String, dynamic>>()
            .map(SubtitleProvider.fromJson)
            .toList();
      }
    } catch (_) {}

    availableVoices = await ttsService.fetchVoices();
    notifyListeners();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('music_ui_style', musicUiStyle.id);
      await prefs.setInt('reader_theme', readerTheme.index);
      await prefs.setDouble('reader_font_size', readerFontSize);
      await prefs.setBool('danmaku_enabled', danmakuEnabled);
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
        'subtitle_providers',
        jsonEncode(subtitleProviders.map((e) => e.toJson()).toList()),
      );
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
    notifyListeners();
  }

  void toggleReaderAutoScroll() {
    readerAutoScroll = !readerAutoScroll;
    notifyListeners();
  }

  void toggleDanmaku() {
    danmakuEnabled = !danmakuEnabled;
    _persist();
    notifyListeners();
  }

  // Movies & Stremio
  void toggleWatchlist(String mediaId) {
    if (!movieWatchlist.add(mediaId)) {
      movieWatchlist.remove(mediaId);
    }
    notifyListeners();
  }

  void addStremioAddon(StremioAddon addon) {
    stremioAddons.removeWhere((a) => a.id == addon.id);
    stremioAddons.insert(0, addon);
    _persist();
    notifyListeners();
  }

  void toggleStremioAddon(String id) {
    stremioAddons = stremioAddons
        .map((a) => a.id == id ? a.copyWith(enabled: !a.enabled) : a)
        .toList();
    _persist();
    notifyListeners();
  }

  void removeStremioAddon(String id) {
    stremioAddons.removeWhere((a) => a.id == id);
    _persist();
    notifyListeners();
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

  void recordHistory(HistoryItem item) {
    history.removeWhere((h) => h.id == item.id && h.section == item.section);
    history.insert(0, item);
    if (history.length > 20) history = history.take(20).toList();
    notifyListeners();
  }

  // Music & Plugins
  void toggleLikeTrack(String id) {
    if (!likedTrackIds.add(id)) {
      likedTrackIds.remove(id);
    }
    notifyListeners();
  }

  void addMusicPlugin(MusicPlugin plugin) {
    musicPlugins.removeWhere((p) => p.id == plugin.id);
    musicPlugins.add(plugin);
    _persist();
    notifyListeners();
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

  void applyEqPreset(int index) {
    selectedEqPresetIndex = index;
    eqBands = List<double>.from(SeedData.eqPresets[index].bands);
    notifyListeners();
  }

  void updateEqBand(int bandIndex, double value) {
    eqBands[bandIndex] = value.clamp(-6.0, 6.0);
    notifyListeners();
  }

  // Real Audio Playback with safe fallback progression timer
  Future<void> playTrack(MusicTrack track) async {
    await stopAudiobook();
    activeTrack = track;
    musicPosition = Duration.zero;
    musicDuration = Duration(seconds: track.durationSeconds);
    isMusicPlaying = true;
    totalMusicMinutes += 1;
    recordHistory(
      HistoryItem(
        id: track.id,
        section: AppSection.music,
        title: track.title,
        subtitle: '${track.artist} · ${track.qualityBadge}',
        progress: 0.1,
        paletteStart: track.paletteStart,
        paletteEnd: track.paletteEnd,
        updatedAt: DateTime.now(),
      ),
    );
    notifyListeners();

    _startSimTicker();
    try {
      _audioPlayer ??= AudioPlayer();
      if (track.streamUrl != null && track.streamUrl!.startsWith('http')) {
        await _audioPlayer!.setUrl(track.streamUrl!);
        await _audioPlayer!.setSpeed(musicSpeed);
        await _audioPlayer!.play();
      }
    } catch (_) {
      // Keep UI responsive with simulation timer if CORS/offline prevents direct stream.
    }
  }

  void _startSimTicker() {
    _audioSimTimer?.cancel();
    _audioSimTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!isMusicPlaying) return;
      final realPos = _audioPlayer?.position;
      if (realPos != null && realPos > Duration.zero && realPos < musicDuration) {
        musicPosition = realPos;
      } else {
        musicPosition += const Duration(seconds: 1);
      }
      if (musicPosition >= musicDuration) {
        if (musicRepeat && activeTrack != null) {
          musicPosition = Duration.zero;
        } else {
          skipNextTrack();
        }
      }
      notifyListeners();
    });
  }

  Future<void> toggleMusicPlayPause() async {
    if (activeTrack == null) {
      await playTrack(tracks.first);
      return;
    }
    isMusicPlaying = !isMusicPlaying;
    try {
      if (isMusicPlaying) {
        await _audioPlayer?.play();
      } else {
        await _audioPlayer?.pause();
      }
    } catch (_) {}
    notifyListeners();
  }

  void seekMusic(Duration target) {
    musicPosition = target;
    try {
      _audioPlayer?.seek(target);
    } catch (_) {}
    notifyListeners();
  }

  void setMusicSpeed(double speed) {
    musicSpeed = speed;
    try {
      _audioPlayer?.setSpeed(speed);
    } catch (_) {}
    notifyListeners();
  }

  void toggleMusicShuffle() {
    musicShuffle = !musicShuffle;
    notifyListeners();
  }

  void toggleMusicRepeat() {
    musicRepeat = !musicRepeat;
    notifyListeners();
  }

  void skipNextTrack() {
    if (tracks.isEmpty) return;
    final idx = activeTrack == null
        ? 0
        : tracks.indexWhere((t) => t.id == activeTrack!.id);
    final nextIdx = musicShuffle
        ? (idx + 2) % tracks.length
        : (idx + 1) % tracks.length;
    playTrack(tracks[nextIdx]);
  }

  void skipPreviousTrack() {
    if (tracks.isEmpty) return;
    final idx = activeTrack == null
        ? 0
        : tracks.indexWhere((t) => t.id == activeTrack!.id);
    final prevIdx = (idx - 1 + tracks.length) % tracks.length;
    playTrack(tracks[prevIdx]);
  }

  // Novels & Legado Book Sources
  void addBookSources(List<LegadoBookSource> incoming) {
    for (final src in incoming) {
      bookSources.removeWhere((s) => s.bookSourceName == src.bookSourceName);
      bookSources.insert(0, src);
    }
    _persist();
    notifyListeners();
  }

  void toggleBookSource(String name) {
    bookSources = bookSources
        .map((s) => s.bookSourceName == name ? s.copyWith(enabled: !s.enabled) : s)
        .toList();
    _persist();
    notifyListeners();
  }

  void removeBookSource(String name) {
    bookSources.removeWhere((s) => s.bookSourceName == name);
    _persist();
    notifyListeners();
  }

  void addBookToShelf(BookItem book) {
    if (!books.any((b) => b.id == book.id)) {
      books.insert(0, book.copyWith(isFavorite: true));
      notifyListeners();
    }
  }

  void updateBookProgress(String bookId, int chapterIndex) {
    books = books.map((b) {
      if (b.id != bookId) return b;
      return b.copyWith(currentChapterIndex: chapterIndex);
    }).toList();
    final updated = books.firstWhere((b) => b.id == bookId);
    totalChaptersRead += 1;
    recordHistory(
      HistoryItem(
        id: updated.id,
        section: AppSection.novels,
        title: updated.title,
        subtitle:
            updated.chapters.isNotEmpty && chapterIndex < updated.chapters.length
            ? updated.chapters[chapterIndex].title
            : '正在阅读',
        progress: updated.readProgress,
        paletteStart: updated.paletteStart,
        paletteEnd: updated.paletteEnd,
        updatedAt: DateTime.now(),
      ),
    );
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
    final chapter = book.chapters[activeListeningChapterIndex];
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
    isAudiobookPlaying = false;
    await ttsService.stop();
    notifyListeners();
  }

  // IPTV
  void toggleIptvFavorite(String channelId) {
    iptvChannels = iptvChannels
        .map((c) => c.id == channelId ? c.copyWith(isFavorite: !c.isFavorite) : c)
        .toList();
    notifyListeners();
  }

  void addIptvSource(IptvPlaylistSource source, List<IptvChannel> channels) {
    iptvSources.insert(0, source);
    iptvChannels = [...channels, ...iptvChannels];
    notifyListeners();
  }

  void updateChannelLatency(String id, int latencyMs) {
    iptvChannels = iptvChannels
        .map((c) => c.id == id ? c.copyWith(latencyMs: latencyMs) : c)
        .toList();
    notifyListeners();
  }

  // Downloads Queue
  void addDownloadTask(DownloadTask task) {
    downloads.removeWhere((d) => d.id == task.id);
    downloads.insert(0, task);
    notifyListeners();
  }

  void removeDownloadTask(String id) {
    downloads.removeWhere((d) => d.id == id);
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

  // Backup / Restore JSON Bundle
  void updateWebDav(String url, String user) {
    webDavUrl = url.trim();
    webDavUser = user.trim();
    _persist();
    notifyListeners();
  }

  String exportBackupJson() => const JsonEncoder.withIndent('  ').convert({
    'app': 'OmniVerse',
    'version': '1.0.0',
    'exportedAt': DateTime.now().toIso8601String(),
    'musicUiStyle': musicUiStyle.id,
    'stremioAddons': stremioAddons.map((e) => e.toJson()).toList(),
    'subtitleProviders': subtitleProviders.map((e) => e.toJson()).toList(),
    'musicPlugins': musicPlugins.map((e) => e.toJson()).toList(),
    'playlists': playlists.map((e) => e.toJson()).toList(),
    'bookSources': bookSources.map((e) => e.toJson()).toList(),
    'iptvSources': iptvSources.map((e) => e.toJson()).toList(),
  });

  int importBackupJson(String raw) {
    final map = jsonDecode(raw) as Map<String, dynamic>;
    var count = 0;
    if (map['stremioAddons'] is List) {
      stremioAddons = (map['stremioAddons'] as List)
          .whereType<Map<String, dynamic>>()
          .map(StremioAddon.fromJson)
          .toList();
      count += stremioAddons.length;
    }
    if (map['musicPlugins'] is List) {
      musicPlugins = (map['musicPlugins'] as List)
          .whereType<Map<String, dynamic>>()
          .map(MusicPlugin.fromJson)
          .toList();
      count += musicPlugins.length;
    }
    if (map['bookSources'] is List) {
      bookSources = (map['bookSources'] as List)
          .whereType<Map<String, dynamic>>()
          .map(LegadoBookSource.fromJson)
          .toList();
      count += bookSources.length;
    }
    _persist();
    notifyListeners();
    return count;
  }

  @override
  void dispose() {
    _audioSimTimer?.cancel();
    _sleepTimer?.cancel();
    _audioPlayer?.dispose();
    ttsService.stop();
    super.dispose();
  }
}
