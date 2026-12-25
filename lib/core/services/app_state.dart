import 'dart:async';
import 'dart:math';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:audio_session/audio_session.dart';
import 'package:http/http.dart' as http;
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/app_defaults.dart';
import '../models/media_models.dart';
import '../catalog_organizer.dart';
import 'book_source_service.dart';
import 'catpaw_service.dart';
import 'iptv_service.dart';
import 'music_download_service.dart';
import 'music_plugin_service.dart';
import 'novel_chart_service.dart';
import 'p2p_cache_service.dart';
import 'music_source_service.dart';
import 'playlist_import_service.dart';
import 'stremio_service.dart';
import 'tvbox_service.dart';
import 'webox_service.dart';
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
        // Refresh builtin definition, keep the user's on/off choice,
        // default-playback flag and every settings value they set.
        kept[i] = d.copyWith(
          enabled: kept[i].enabled,
          isDefaultPlayback: kept[i].isDefaultPlayback,
          settingsValues: kept[i].settingsValues,
        );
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

  /// [restoreDefaults] false = a default library the user deleted
  /// stays deleted (backup restore / normal restart). Only first
  /// install / v1 migration re-adds missing defaults.
  static List<SubtitleProvider> cleanSubtitleProviders(
    List<SubtitleProvider> input, {
    bool restoreDefaults = true,
  }) {
    final kept = input.where((p) => !seedSubtitleIds.contains(p.id)).toList();
    for (final d in AppDefaults.defaultSubtitleProviders()) {
      final i = kept.indexWhere((p) => p.id == d.id);
      if (i == -1) {
        if (restoreDefaults) kept.add(d);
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


/// Fully parsed + validated backup, produced before anything is
/// applied. Import is atomic: parsing/validation happens entirely on
/// this object (in an isolate for large files); a failure anywhere
/// leaves current data untouched. Null field = not in backup or an
/// empty array (empty arrays never clear existing data).
class BackupData {
  BackupData({
    this.version,
    this.counts = const {},
    this.dropped = const {},
    this.skippedEmpty = const [],
    this.stremioAddons,
    this.subtitleProviders,
    this.musicPlugins,
    this.playlists,
    this.bookSources,
    this.books,
    this.tvboxConfigs,
    this.activeTvboxConfigId,
    this.weboxSources,
    this.catpawSources,
    this.activeCatpawSourceId,
    this.iptvSources,
    this.iptvChannels,
    this.history,
    this.musicHistoryTracks,
    this.likedTracks,
    this.likedTrackIds,
    this.movieWatchlist,
    this.searchHistories,
    this.musicUiStyle,
    this.musicQuality,
    this.isLightTheme,
    this.themeMode,
    this.videoSpeed,
    this.skipPrefs,
    this.p2pCacheLimitMb,
    this.readerThemeIndex,
    this.readerFontSize,
    this.readerLineHeight,
    this.tocDescending,
    this.iptvGridView,
    this.webDavUrl,
    this.webDavUser,
    this.stats,
  });

  final String? version;
  final Map<String, int> counts;
  final Map<String, int> dropped;
  final List<String> skippedEmpty;
  final List<StremioAddon>? stremioAddons;
  final List<SubtitleProvider>? subtitleProviders;
  final List<MusicPlugin>? musicPlugins;
  final List<MusicPlaylist>? playlists;
  final List<LegadoBookSource>? bookSources;
  final List<BookItem>? books;
  final List<TvboxConfig>? tvboxConfigs;
  final String? activeTvboxConfigId;
  final List<WeboxSource>? weboxSources;
  final List<CatpawSource>? catpawSources;
  final String? activeCatpawSourceId;
  final List<IptvPlaylistSource>? iptvSources;
  final List<IptvChannel>? iptvChannels;
  final List<HistoryItem>? history;
  final List<MusicTrack>? musicHistoryTracks;
  final List<MusicTrack>? likedTracks;
  final List<String>? likedTrackIds;
  final List<String>? movieWatchlist;
  final Map<String, List<String>>? searchHistories;
  final MusicUiStyle? musicUiStyle;
  final MusicQuality? musicQuality;
  final bool? isLightTheme;
  final AppThemeMode? themeMode;
  final double? videoSpeed;

  /// Per-series skip intro/outro seconds: key -> [intro, outro].
  final Map<String, List<int>>? skipPrefs;
  final int? p2pCacheLimitMb;
  final int? readerThemeIndex;
  final double? readerFontSize;
  final double? readerLineHeight;
  final bool? tocDescending;
  final bool? iptvGridView;
  final String? webDavUrl;
  final String? webDavUser;
  final Map<String, int>? stats;

  int get totalCount => counts.values.fold(0, (a, b) => a + b);
  int get totalDropped => dropped.values.fold(0, (a, b) => a + b);

  static const _labels = {
    'stremioAddons': 'Stremio 插件',
    'subtitleProviders': '字幕库',
    'musicPlugins': '音乐插件',
    'playlists': '歌单',
    'bookSources': '书源',
    'books': '书架书籍',
    'tvboxConfigs': 'TVBox 配置',
    'weboxSources': 'WeBox 源',
    'catpawSources': '猫爪源',
    'iptvSources': 'IPTV 订阅',
    'iptvChannels': 'IPTV 频道',
    'history': '播放/阅读历史',
    'musicHistoryTracks': '音乐播放历史',
    'likedTracks': '收藏歌曲',
    'likedTrackIds': '收藏标记',
    'movieWatchlist': '影视片单',
    'searchHistories': '搜索历史',
    'settings': '偏好设置',
    'stats': '使用统计',
  };

  /// One line per category for the overwrite-confirmation dialog.
  List<String> get summaryLines => [
    for (final e in counts.entries)
      if (e.value > 0) '${_labels[e.key] ?? e.key}：${e.value} 项',
    if (totalDropped > 0)
      '另有 $totalDropped 项无效/种子数据会被过滤丢弃（'
          '${dropped.entries.where((e) => e.value > 0).map((e) => '${_labels[e.key] ?? e.key} ${e.value}').join('、')}）',
    if (skippedEmpty.isNotEmpty)
      '备份中为空的类别不会清空现有数据：'
          '${skippedEmpty.map((k) => _labels[k] ?? k).join('、')}',
  ];
}

class BackupImportResult {
  const BackupImportResult({
    required this.count,
    required this.dropped,
    required this.summaryLines,
  });
  final int count;
  final int dropped;
  final List<String> summaryLines;
}

String _encodeBackupMap(Map<String, dynamic> map) => jsonEncode(map);

BackupData _parseBackupRaw(String raw) {
  Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException catch (e) {
    throw FormatException('备份不是有效的 JSON：${e.message}');
  }
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('备份文件不是有效的 JSON 对象');
  }
  final map = decoded;
  final app = map['app']?.toString();
  if (app != null && app.isNotEmpty && app != 'OmniVerse') {
    throw FormatException('这不是 OmniVerse 备份（app=$app）');
  }
  final version = map['version']?.toString();
  if (version != null && version.isNotEmpty) {
    final major = int.tryParse(version.split('.').first);
    if (major == null) {
      throw FormatException('备份版本号无法识别：$version');
    }
    if (major > 1) {
      throw FormatException(
        '备份来自更新的版本（$version），当前 ${AppState.appVersion} 无法恢复，请先升级 App',
      );
    }
  }

  final counts = <String, int>{};
  final dropped = <String, int>{};
  final skippedEmpty = <String>[];

  List<T>? listOf<T>(
    String key,
    T Function(Map<String, dynamic>) fromJson,
    List<T> Function(List<T>) clean,
  ) {
    if (!map.containsKey(key) || map[key] == null) return null;
    final rawList = map[key];
    if (rawList is! List) {
      throw FormatException('备份字段 $key 格式不对（应为数组），已取消恢复，现有数据未改动');
    }
    if (rawList.isEmpty) {
      skippedEmpty.add(key);
      return null;
    }
    final maps = rawList.whereType<Map>().toList();
    var drop = rawList.length - maps.length;
    final parsed = <T>[];
    for (final m in maps) {
      try {
        parsed.add(fromJson(Map<String, dynamic>.from(m)));
      } catch (_) {
        drop++;
      }
    }
    final cleaned = clean(parsed);
    drop += parsed.length - cleaned.length;
    if (drop > 0) dropped[key] = drop;
    if (cleaned.isEmpty) {
      skippedEmpty.add(key);
      return null;
    }
    counts[key] = cleaned.length;
    return cleaned;
  }

  List<String>? stringListOf(String key, {bool dropSeeds = false}) {
    if (!map.containsKey(key) || map[key] == null) return null;
    final rawList = map[key];
    if (rawList is! List) {
      throw FormatException('备份字段 $key 格式不对（应为数组），已取消恢复，现有数据未改动');
    }
    if (rawList.isEmpty) {
      skippedEmpty.add(key);
      return null;
    }
    final seen = <String>{};
    final out = <String>[];
    var drop = 0;
    for (final e in rawList) {
      final v = e.toString();
      if (v.isEmpty || !seen.add(v)) {
        drop++;
      } else if (dropSeeds && SeedMigration.seedTrackIds.contains(v)) {
        drop++;
      } else {
        out.add(v);
      }
    }
    if (drop > 0) dropped[key] = drop;
    if (out.isEmpty) {
      skippedEmpty.add(key);
      return null;
    }
    counts[key] = out.length;
    return out;
  }

  final addons = listOf(
    'stremioAddons',
    StremioAddon.fromJson,
    (l) => SeedMigration.cleanAddons(l, restoreDefaults: false),
  );
  final plugins = listOf(
    'musicPlugins',
    MusicPlugin.fromJson,
    (l) => SeedMigration.cleanPlugins(l, restoreDefaults: false),
  );
  final subtitles = listOf(
    'subtitleProviders',
    SubtitleProvider.fromJson,
    (l) => SeedMigration.cleanSubtitleProviders(l, restoreDefaults: false),
  );
  final playlists = listOf(
    'playlists',
    MusicPlaylist.fromJson,
    SeedMigration.cleanPlaylists,
  );
  final bookSources = listOf(
    'bookSources',
    LegadoBookSource.fromJson,
    SeedMigration.cleanBookSources,
  );
  final books = listOf('books', BookItem.fromJson, SeedMigration.cleanBooks);
  final tvbox = listOf(
    'tvboxConfigs',
    TvboxConfig.fromJson,
    (l) => l.where((c) => c.sites.isNotEmpty).toList(),
  );
  final weboxSources = listOf(
    'weboxSources',
    WeboxSource.fromJson,
    (l) => l.where((w) => w.id.isNotEmpty && w.script.isNotEmpty).toList(),
  );
  final catpawSources = listOf(
    'catpawSources',
    CatpawSource.fromJson,
    (l) => l
        .where(
          (c) =>
              RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(c.id) &&
              (c.md5Url.startsWith('http://') ||
                  c.md5Url.startsWith('https://')),
        )
        .toList(),
  );
  final iptvSources = listOf(
    'iptvSources',
    IptvPlaylistSource.fromJson,
    SeedMigration.cleanIptvSources,
  );
  final iptvChannels = listOf(
    'iptvChannels',
    IptvChannel.fromJson,
    SeedMigration.cleanChannels,
  );
  final history = listOf(
    'history',
    HistoryItem.fromJson,
    SeedMigration.cleanHistory,
  );
  final musicHistory = listOf(
    'musicHistoryTracks',
    MusicTrack.fromJson,
    (l) => l.where((t) => t.id.isNotEmpty).toList(),
  );
  final likedTracks = listOf(
    'likedTracks',
    MusicTrack.fromJson,
    (l) => l.where((t) => t.id.isNotEmpty).toList(),
  );
  final likedIds = stringListOf('likedTrackIds', dropSeeds: true);
  final watchlist = stringListOf('movieWatchlist');

  Map<String, List<String>>? searchHistories;
  if (map['searchHistories'] is Map) {
    final sh = map['searchHistories'] as Map;
    List<String> strs(Object? v) =>
        v is List ? v.map((e) => e.toString()).where((e) => e.isNotEmpty).toList() : [];
    searchHistories = {
      'movies': strs(sh['movies']),
      'music': strs(sh['music']),
      'novels': strs(sh['novels']),
    };
    final n = searchHistories.values.fold(0, (a, b) => a + b.length);
    if (n == 0) {
      searchHistories = null;
      skippedEmpty.add('searchHistories');
    } else {
      counts['searchHistories'] = n;
    }
  }

  var settingsCount = 0;
  MusicUiStyle? uiStyle;
  final uiRaw = map['musicUiStyle']?.toString();
  if (uiRaw != null && MusicUiStyle.values.any((e) => e.id == uiRaw)) {
    uiStyle = MusicUiStyle.fromId(uiRaw);
    settingsCount++;
  }
  MusicQuality? quality;
  final qRaw = map['musicQuality']?.toString();
  if (qRaw != null && MusicQuality.values.any((e) => e.id == qRaw)) {
    quality = MusicQuality.fromId(qRaw);
    settingsCount++;
  }
  bool? lightTheme;
  if (map['isLightTheme'] is bool) {
    lightTheme = map['isLightTheme'] as bool;
    settingsCount++;
  }
  AppThemeMode? themeMode;
  final tmRaw = map['themeMode']?.toString();
  if (tmRaw != null && AppThemeMode.values.any((e) => e.name == tmRaw)) {
    themeMode = AppThemeMode.fromId(tmRaw);
    settingsCount++;
  }
  double? videoSpeed;
  final vsRaw = (map['videoSpeed'] as num?)?.toDouble();
  if (vsRaw != null && vsRaw >= 0.5 && vsRaw <= 3.0) {
    videoSpeed = vsRaw;
    settingsCount++;
  }
  Map<String, List<int>>? skipPrefs;
  if (map['skipPrefs'] is Map) {
    final parsed = <String, List<int>>{};
    (map['skipPrefs'] as Map).forEach((k, v) {
      if (v is List && v.length >= 2) {
        final intro = (v[0] as num?)?.toInt() ?? 0;
        final outro = (v[1] as num?)?.toInt() ?? 0;
        if (intro > 0 || outro > 0) {
          parsed[k.toString()] = [
            intro.clamp(0, 600),
            outro.clamp(0, 600),
          ];
        }
      }
    });
    if (parsed.isNotEmpty) {
      skipPrefs = parsed;
      settingsCount++;
    }
  }
  int? p2pCacheMb;
  final p2pRaw = (map['p2pCacheLimitMb'] as num?)?.toInt();
  if (p2pRaw != null && [500, 1024, 2048].contains(p2pRaw)) {
    p2pCacheMb = p2pRaw;
    settingsCount++;
  }
  int? readerThemeIndex;
  double? readerFontSize;
  double? readerLineHeight;
  bool? tocDescending;
  if (map['reader'] is Map) {
    final r = map['reader'] as Map;
    final ti = (r['theme'] as num?)?.toInt();
    if (ti != null && ti >= 0 && ti < ReaderThemeMode.values.length) {
      readerThemeIndex = ti;
      settingsCount++;
    }
    final fs = (r['fontSize'] as num?)?.toDouble();
    if (fs != null) {
      readerFontSize = fs.clamp(13.0, 28.0);
      settingsCount++;
    }
    final lh = (r['lineHeight'] as num?)?.toDouble();
    if (lh != null) {
      readerLineHeight = lh.clamp(1.3, 2.3);
      settingsCount++;
    }
    if (r['tocDescending'] is bool) {
      tocDescending = r['tocDescending'] as bool;
      settingsCount++;
    }
  }
  bool? iptvGrid;
  if (map['iptvGridView'] is bool) {
    iptvGrid = map['iptvGridView'] as bool;
    settingsCount++;
  }
  String? davUrl;
  String? davUser;
  if (map['webDav'] is Map) {
    final d = map['webDav'] as Map;
    if (d['url'] != null) {
      davUrl = d['url'].toString();
      settingsCount++;
    }
    if (d['user'] != null) {
      davUser = d['user'].toString();
      settingsCount++;
    }
  }
  String? activeCatpawId;
  if (map['activeCatpawSourceId'] != null) {
    activeCatpawId = map['activeCatpawSourceId'].toString();
    settingsCount++;
  }
  String? activeTvboxId;
  if (map['activeTvboxConfigId'] != null) {
    activeTvboxId = map['activeTvboxConfigId'].toString();
    settingsCount++;
  }
  if (settingsCount > 0) counts['settings'] = settingsCount;

  Map<String, int>? stats;
  if (map['stats'] is Map) {
    final st = map['stats'] as Map;
    int nonNeg(Object? v) {
      final n = (v as num?)?.toInt() ?? 0;
      return n < 0 ? 0 : n;
    }

    stats = {
      'musicMinutes': nonNeg(st['musicMinutes']),
      'videoHours': nonNeg(st['videoHours']),
      'chapters': nonNeg(st['chapters']),
    };
    counts['stats'] = 1;
  }

  final data = BackupData(
    version: version,
    counts: counts,
    dropped: dropped,
    skippedEmpty: skippedEmpty,
    stremioAddons: addons,
    subtitleProviders: subtitles,
    musicPlugins: plugins,
    playlists: playlists,
    bookSources: bookSources,
    books: books,
    tvboxConfigs: tvbox,
    activeTvboxConfigId: activeTvboxId,
    weboxSources: weboxSources,
    catpawSources: catpawSources,
    activeCatpawSourceId: activeCatpawId,
    iptvSources: iptvSources,
    iptvChannels: iptvChannels,
    history: history,
    musicHistoryTracks: musicHistory,
    likedTracks: likedTracks,
    likedTrackIds: likedIds,
    movieWatchlist: watchlist,
    searchHistories: searchHistories,
    musicUiStyle: uiStyle,
    musicQuality: quality,
    isLightTheme: lightTheme,
    themeMode: themeMode,
    videoSpeed: videoSpeed,
    skipPrefs: skipPrefs,
    p2pCacheLimitMb: p2pCacheMb,
    readerThemeIndex: readerThemeIndex,
    readerFontSize: readerFontSize,
    readerLineHeight: readerLineHeight,
    tocDescending: tocDescending,
    iptvGridView: iptvGrid,
    webDavUrl: davUrl,
    webDavUser: davUser,
    stats: stats,
  );
  if (data.totalCount == 0) {
    throw const FormatException('备份里没有可恢复的数据，现有数据未改动');
  }
  return data;
}

class AppState extends ChangeNotifier {
  static const String appVersion = '1.2.0';
  static const int appBuildNumber = 24;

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
  final WeboxService weboxService = WeboxService();
  final CatpawService catpawService = CatpawService();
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
  final P2pCacheService p2pCacheService = P2pCacheService();

  /// P2P streaming cache cap in MB (500 / 1024 / 2048), persisted and
  /// passed to the engine as maxCacheBytes.
  int p2pCacheLimitMb = 500;

  void setP2pCacheLimitMb(int mb) {
    if (![500, 1024, 2048].contains(mb)) return;
    p2pCacheLimitMb = mb;
    _persist(only: {'p2p_cache_limit_mb'});
    notifyListeners();
  }

  /// Movie home ecosystem: 'stremio' | 'tvbox' | 'webox' | 'catpaw',
  /// persisted.
  String movieEcosystem = 'stremio';

  void setMovieEcosystem(String v) {
    if (!['stremio', 'tvbox', 'webox', 'catpaw'].contains(v)) return;
    if (movieEcosystem == v) return;
    movieEcosystem = v;
    _persist(only: {'movie_ecosystem'});
    notifyListeners();
  }

  /// Trakt sync needs the user's own Trakt API app (Client ID/Secret
  /// from trakt.tv/oauth/applications); OmniVerse ships no shared key.
  /// v1.2.0 stores the Client ID and explains the setup; OAuth device
  /// flow + scrobble land once a key is present in a later version.
  String traktClientId = '';

  void setTraktClientId(String id) {
    traktClientId = id.trim();
    _persist(only: {'trakt_client_id'});
    notifyListeners();
  }
  final TtsService ttsService = TtsService();
  final IptvService iptvService = IptvService();
  final http.Client _http;

  AudioPlayer? _audioPlayer;

  /// Lock screen / Dynamic Island Now Playing, implemented natively
  /// (MPNowPlayingInfoCenter + MPRemoteCommandCenter in AppDelegate).
  /// Equivalent to just_audio_background without a second audio stack
  /// or a version conflict with audio_session.
  static const _nowPlayingChannel = MethodChannel('omniverse/now_playing');
  bool _nowPlayingHandlerSet = false;
  DateTime _lastNowPlayingPush = DateTime.fromMillisecondsSinceEpoch(0);
  String _lastNowPlayingTrackId = '';

  void _setupNowPlayingCommands() {
    if (_nowPlayingHandlerSet) return;
    _nowPlayingHandlerSet = true;
    _nowPlayingChannel.setMethodCallHandler((call) async {
      if (call.method != 'command') return null;
      final args = (call.arguments as Map?) ?? const {};
      switch (args['action']) {
        case 'play':
          if (!isMusicPlaying) await toggleMusicPlayPause();
        case 'pause':
          if (isMusicPlaying) await toggleMusicPlayPause();
        case 'toggle':
          await toggleMusicPlayPause();
        case 'next':
          skipNextTrack();
        case 'previous':
          skipPreviousTrack();
        case 'seek':
          final ms = (args['positionMs'] as num?)?.toInt();
          if (ms != null) seekMusic(Duration(milliseconds: ms));
      }
      return null;
    });
  }

  void _pushNowPlaying({bool force = false}) {
    final track = activeTrack;
    if (track == null) return;
    final now = DateTime.now();
    final trackChanged = track.id != _lastNowPlayingTrackId;
    if (!force &&
        !trackChanged &&
        now.difference(_lastNowPlayingPush) < const Duration(seconds: 5)) {
      return;
    }
    _lastNowPlayingPush = now;
    _lastNowPlayingTrackId = track.id;
    _nowPlayingChannel.invokeMethod<void>('set', {
      'title': track.title,
      'artist': track.artist,
      'album': track.album,
      'artworkUrl': track.artworkUrl ?? '',
      'durationMs': musicDuration.inMilliseconds,
      'positionMs': musicPosition.inMilliseconds,
      'playing': isMusicPlaying,
      'rate': musicSpeed,
    }).catchError((_) {});
  }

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

  /// Appearance preference (v1.1.1): system / light / dark. The
  /// effective brightness is [isLightTheme]; main.dart feeds the
  /// system brightness in via [setSystemBrightness].
  AppThemeMode themeMode = AppThemeMode.dark;
  bool _systemIsLight = false;

  bool get isLightTheme => switch (themeMode) {
    AppThemeMode.system => _systemIsLight,
    AppThemeMode.light => true,
    AppThemeMode.dark => false,
  };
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

  /// Remembered video playback speed (倍速记忆), shared by the
  /// direct-stream player across sessions.
  double videoSpeed = 1.0;

  /// Per-series skip intro/outro seconds, keyed by series id/name:
  /// key -> [introSeconds, outroSeconds]. 0 = not set.
  final Map<String, List<int>> skipPrefs = {};

  ({int intro, int outro}) skipPrefFor(String? seriesKey) {
    if (seriesKey == null || seriesKey.isEmpty) {
      return (intro: 0, outro: 0);
    }
    final v = skipPrefs[seriesKey];
    if (v == null || v.length < 2) return (intro: 0, outro: 0);
    return (intro: v[0], outro: v[1]);
  }

  void setSkipPref(String seriesKey, {int? intro, int? outro}) {
    if (seriesKey.isEmpty) return;
    final cur = skipPrefFor(seriesKey);
    final next = [
      (intro ?? cur.intro).clamp(0, 600),
      (outro ?? cur.outro).clamp(0, 600),
    ];
    if (next[0] == 0 && next[1] == 0) {
      skipPrefs.remove(seriesKey);
    } else {
      skipPrefs[seriesKey] = next;
    }
    _persist(only: {'skip_prefs'});
    notifyListeners();
  }

  void setVideoSpeed(double speed) {
    final v = speed.clamp(0.5, 3.0);
    if (videoSpeed == v) return;
    videoSpeed = v;
    _persist(only: {'video_speed'});
    notifyListeners();
  }

  /// Lyric font scale in the player (1.0 = default 17/22pt).
  double lyricFontScale = 1.0;

  /// Last successful backup export/upload on this device, if any.
  /// Drives the restrained novel-progress backup hint.
  DateTime? lastBackupAt;
  bool backupHintDismissed = false;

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

  /// Full track objects for the favorites playlist and play history,
  /// so both can be replayed (ids alone cannot reconstruct a track).
  List<MusicTrack> likedTracks = [];
  List<MusicTrack> musicHistoryTracks = [];

  /// Per-section search history (newest first, deduped, capped).
  List<String> movieSearchHistory = [];
  List<String> musicSearchHistory = [];
  List<String> novelSearchHistory = [];

  List<String> searchHistoryFor(AppSection section) => switch (section) {
    AppSection.movies => movieSearchHistory,
    AppSection.music => musicSearchHistory,
    AppSection.novels => novelSearchHistory,
    _ => const [],
  };

  void recordSearchHistory(AppSection section, String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    List<String> next(List<String> cur) =>
        [q, ...cur.where((e) => e.toLowerCase() != q.toLowerCase())]
            .take(20)
            .toList();
    switch (section) {
      case AppSection.movies:
        movieSearchHistory = next(movieSearchHistory);
      case AppSection.music:
        musicSearchHistory = next(musicSearchHistory);
      case AppSection.novels:
        novelSearchHistory = next(novelSearchHistory);
      default:
        return;
    }
    _persist(only: {'search_histories'});
    notifyListeners();
  }

  void removeSearchHistory(AppSection section, String query) {
    switch (section) {
      case AppSection.movies:
        movieSearchHistory = movieSearchHistory.where((e) => e != query).toList();
      case AppSection.music:
        musicSearchHistory = musicSearchHistory.where((e) => e != query).toList();
      case AppSection.novels:
        novelSearchHistory = novelSearchHistory.where((e) => e != query).toList();
      default:
        return;
    }
    _persist(only: {'search_histories'});
    notifyListeners();
  }

  void clearSearchHistory(AppSection section) {
    switch (section) {
      case AppSection.movies:
        movieSearchHistory = [];
      case AppSection.music:
        musicSearchHistory = [];
      case AppSection.novels:
        novelSearchHistory = [];
      default:
        return;
    }
    _persist(only: {'search_histories'});
    notifyListeners();
  }


  List<LegadoBookSource> bookSources = [];
  List<BookItem> books = [];
  TtsConfig ttsConfig = const TtsConfig();

  List<IptvPlaylistSource> iptvSources = [];
  List<TvboxConfig> tvboxConfigs = [];
  List<WeboxSource> weboxSources = [];
  List<CatpawSource> catpawSources = [];
  String? activeCatpawSourceId;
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
  int sleepTimerMinutes = 0;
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
      final savedThemeMode = prefs.getString('app_theme_mode');
      if (savedThemeMode != null) {
        themeMode = AppThemeMode.fromId(savedThemeMode);
      } else if (prefs.getBool('app_theme_light') ?? false) {
        // Pre-v1.1.1 installs only had the light/dark switch.
        themeMode = AppThemeMode.light;
      }
      videoSpeed = (prefs.getDouble('video_speed') ?? 1.0).clamp(0.5, 3.0);
      final savedTtsRate = prefs.getDouble('tts_rate');
      if (savedTtsRate != null) {
        ttsConfig = ttsConfig.copyWith(rate: savedTtsRate.clamp(0.2, 1.0));
      }
      try {
        final rawSkip = jsonDecode(prefs.getString('skip_prefs') ?? '{}');
        if (rawSkip is Map) {
          rawSkip.forEach((k, v) {
            if (v is List && v.length >= 2) {
              skipPrefs[k.toString()] = [
                ((v[0] as num?)?.toInt() ?? 0).clamp(0, 600),
                ((v[1] as num?)?.toInt() ?? 0).clamp(0, 600),
              ];
            }
          });
        }
      } catch (_) {}
      final cacheMb = prefs.getInt('p2p_cache_limit_mb') ?? 500;
      p2pCacheLimitMb = [500, 1024, 2048].contains(cacheMb) ? cacheMb : 500;
      traktClientId = prefs.getString('trakt_client_id') ?? '';
      // Force-kill residue: no torrent can be running at startup.
      unawaited(p2pCacheService.cleanupOnStartup().catchError((_) => 0));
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
      final eco = prefs.getString('movie_ecosystem');
      if (eco != null &&
          ['stremio', 'tvbox', 'webox', 'catpaw'].contains(eco)) {
        movieEcosystem = eco;
      }
      lyricFontScale =
          (prefs.getDouble('lyric_font_scale') ?? 1.0).clamp(0.8, 1.5);
      final lastBackupMs = prefs.getInt('last_backup_at_ms');
      lastBackupAt = lastBackupMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(lastBackupMs);
      backupHintDismissed = prefs.getBool('backup_hint_dismissed') ?? false;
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
        restoreDefaults: isMigration,
      );
      tvboxConfigs = _decodeList(prefs.getString('tvbox_configs'), TvboxConfig.fromJson)
        .where((c) => c.sites.isNotEmpty)
        .map((c) => c.url.isEmpty
            ? c
            : TvboxConfig(
                id: c.id,
                name: c.name,
                url: c.url,
                sites: c.sites
                    .map((s) => s.baseUrl.isEmpty
                        ? s.copyWith(baseUrl: c.url)
                        : s)
                    .toList(),
                parses: c.parses,
                lives: c.lives,
                flags: c.flags,
                skippedEntries: c.skippedEntries,
              ))
        .toList();
    weboxSources = _decodeList(prefs.getString('webox_sources'), WeboxSource.fromJson)
        .where((w) => w.id.isNotEmpty && w.script.isNotEmpty)
        .toList();
    catpawSources =
        _decodeList(prefs.getString('catpaw_sources'), CatpawSource.fromJson)
            .where((c) => c.id.isNotEmpty && c.md5Url.isNotEmpty)
            .toList();
    activeCatpawSourceId = prefs.getString('catpaw_active');
    if (activeCatpawSourceId != null &&
        !catpawSources.any((c) => c.id == activeCatpawSourceId)) {
      activeCatpawSourceId =
          catpawSources.isEmpty ? null : catpawSources.first.id;
    }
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
      likedTracks = _decodeList(
        prefs.getString('liked_tracks_full'),
        MusicTrack.fromJson,
      ).where((t) => likedTrackIds.contains(t.id)).toList();
      musicHistoryTracks = _decodeList(
        prefs.getString('music_history_tracks'),
        MusicTrack.fromJson,
      );
      try {
        final sh = jsonDecode(prefs.getString('search_histories') ?? '{}');
        if (sh is Map) {
          List<String> strs(Object? v) =>
              v is List ? v.map((e) => e.toString()).toList() : [];
          movieSearchHistory = strs(sh['movies']);
          musicSearchHistory = strs(sh['music']);
          novelSearchHistory = strs(sh['novels']);
        }
      } catch (_) {}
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

  /// Last value actually written per prefs key; unchanged values are
  /// skipped so a one-field change does not rewrite every collection.
  final Map<String, Object?> _persistCache = {};
  Future<void>? _persistInFlight;

  Map<String, Object?> _persistValues({Set<String>? only}) {
    bool want(String k) => only == null || only.contains(k);
    String enc<T>(List<T> list, Map<String, dynamic> Function(T) f) =>
        jsonEncode(list.map(f).toList());
    return {
      if (want('app_theme_light')) 'app_theme_light': isLightTheme,
      if (want('app_theme_mode')) 'app_theme_mode': themeMode.name,
      if (want('video_speed')) 'video_speed': videoSpeed,
      if (want('skip_prefs')) 'skip_prefs': jsonEncode(skipPrefs),
      if (want('p2p_cache_limit_mb'))
        'p2p_cache_limit_mb': p2pCacheLimitMb,
      if (want('trakt_client_id')) 'trakt_client_id': traktClientId,
      if (want('music_ui_style')) 'music_ui_style': musicUiStyle.id,
      if (want('music_quality')) 'music_quality': musicQuality.id,
      if (want('downloaded_tracks'))
        'downloaded_tracks': DownloadedTrack.encodeMap(downloadedTracks),
      if (want('reader_theme')) 'reader_theme': readerTheme.index,
      if (want('reader_font_size')) 'reader_font_size': readerFontSize,
      if (want('reader_line_height')) 'reader_line_height': readerLineHeight,
      if (want('reader_toc_descending'))
        'reader_toc_descending': tocDescending,
      if (want('iptv_grid_view')) 'iptv_grid_view': iptvGridView,
      if (want('movie_ecosystem')) 'movie_ecosystem': movieEcosystem,
      if (want('lyric_font_scale')) 'lyric_font_scale': lyricFontScale,
      if (want('last_backup_at_ms'))
        'last_backup_at_ms': lastBackupAt?.millisecondsSinceEpoch,
      if (want('backup_hint_dismissed'))
        'backup_hint_dismissed': backupHintDismissed,
      if (want('webdav_url')) 'webdav_url': webDavUrl,
      if (want('webdav_user')) 'webdav_user': webDavUser,
      if (want('stremio_addons'))
        'stremio_addons': enc(stremioAddons, (e) => e.toJson()),
      if (want('music_plugins'))
        'music_plugins': enc(musicPlugins, (e) => e.toJson()),
      if (want('music_playlists'))
        'music_playlists': enc(playlists, (e) => e.toJson()),
      if (want('book_sources'))
        'book_sources': enc(bookSources, (e) => e.toJson()),
      if (want('books')) 'books': enc(books, (e) => e.toJson()),
      if (want('subtitle_providers'))
        'subtitle_providers': enc(subtitleProviders, (e) => e.toJson()),
      if (want('tvbox_configs'))
        'tvbox_configs': enc(tvboxConfigs, (e) => e.toJson()),
      if (want('tvbox_active')) 'tvbox_active': activeTvboxConfigId,
      if (want('webox_sources'))
        'webox_sources': enc(weboxSources, (e) => e.toJson()),
      if (want('catpaw_sources'))
        'catpaw_sources': enc(catpawSources, (e) => e.toJson()),
      if (want('catpaw_active')) 'catpaw_active': activeCatpawSourceId,
      if (want('iptv_sources'))
        'iptv_sources': enc(iptvSources, (e) => e.toJson()),
      if (want('iptv_channels'))
        'iptv_channels': enc(iptvChannels, (e) => e.toJson()),
      if (want('history')) 'history': enc(history, (e) => e.toJson()),
      if (want('movie_catalog_cache') && mediaCatalog.isNotEmpty)
        'movie_catalog_cache': enc(mediaCatalog, (e) => e.toJson()),
      if (want('liked_tracks')) 'liked_tracks': likedTrackIds.toList(),
      if (want('liked_tracks_full'))
        'liked_tracks_full': enc(likedTracks, (e) => e.toJson()),
      if (want('music_history_tracks'))
        'music_history_tracks': enc(musicHistoryTracks, (e) => e.toJson()),
      if (want('search_histories'))
        'search_histories': jsonEncode({
          'movies': movieSearchHistory,
          'music': musicSearchHistory,
          'novels': novelSearchHistory,
        }),
      if (want('movie_watchlist'))
        'movie_watchlist': movieWatchlist.toList(),
      if (want('stat_music_minutes'))
        'stat_music_minutes': totalMusicMinutes,
      if (want('stat_video_hours')) 'stat_video_hours': totalVideoHours,
      if (want('stat_chapters')) 'stat_chapters': totalChaptersRead,
    };
  }

  static bool _persistValueEquals(Object? a, Object? b) {
    if (a is List && b is List) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (a[i] != b[i]) return false;
      }
      return true;
    }
    return a == b;
  }

  /// Persist changed keys only, in one parallel batch. Pass [only] to
  /// limit encoding work to the collections that actually changed.
  /// Await the returned future when the caller must not report success
  /// before the write lands (backup restore). Errors are rethrown to
  /// awaiters; fire-and-forget callers get them via [onPersistError].
  void Function(Object error)? onPersistError;

  Future<void> _persist({Set<String>? only}) {
    final run = () async {
      final values = _persistValues(only: only);
      final changed = <String, Object?>{};
      values.forEach((k, v) {
        if (!_persistValueEquals(_persistCache[k], v)) changed[k] = v;
      });
      if (changed.isEmpty) return;
      final prefs = await SharedPreferences.getInstance();
      await Future.wait([
        for (final e in changed.entries)
          switch (e.value) {
            null => prefs.remove(e.key),
            bool v => prefs.setBool(e.key, v),
            int v => prefs.setInt(e.key, v),
            double v => prefs.setDouble(e.key, v),
            List<String> v => prefs.setStringList(e.key, v),
            _ => prefs.setString(e.key, e.value.toString()),
          },
      ]);
      _persistCache.addAll(changed);
    }();
    _persistInFlight = run;
    run.catchError((Object e) {
      onPersistError?.call(e);
      // Keep the cache honest: a failed write must be retried next time.
      _persistCache.clear();
    });
    return run;
  }

  /// Wait for the most recent persist to land (backup success path).
  Future<void> flushPersist() async {
    await _persistInFlight;
  }

  // Navigation & Theme
  void setSection(AppSection section) {
    if (currentSection == section) return;
    currentSection = section;
    notifyListeners();
  }

  void setThemeMode(AppThemeMode mode) {
    if (themeMode == mode) return;
    themeMode = mode;
    _persist(only: {'app_theme_mode', 'app_theme_light'});
    notifyListeners();
  }

  /// Legacy light/dark switch: pins the mode explicitly.
  void setLightTheme(bool light) =>
      setThemeMode(light ? AppThemeMode.light : AppThemeMode.dark);

  /// Fed by main.dart from the platform brightness; only matters
  /// when [themeMode] is system.
  void setSystemBrightness(bool isLight) {
    if (_systemIsLight == isLight) return;
    _systemIsLight = isLight;
    if (themeMode == AppThemeMode.system) notifyListeners();
  }

  void setMusicUiStyle(MusicUiStyle style) {
    musicUiStyle = style;
    _persist(only: {'music_ui_style'});
    notifyListeners();
  }

  void setReaderTheme(ReaderThemeMode mode) {
    readerTheme = mode;
    _persist(only: {'reader_theme'});
    notifyListeners();
  }

  void setReaderFontSize(double size) {
    readerFontSize = size.clamp(13.0, 28.0);
    _persist(only: {'reader_font_size'});
    notifyListeners();
  }

  void setReaderLineHeight(double height) {
    readerLineHeight = height.clamp(1.3, 2.3);
    _persist(only: {'reader_line_height'});
    notifyListeners();
  }

  void setTocDescending(bool descending) {
    tocDescending = descending;
    _persist(only: {'reader_toc_descending'});
    notifyListeners();
  }

  void setLyricFontScale(double scale) {
    lyricFontScale = scale.clamp(0.8, 1.5);
    _persist(only: {'lyric_font_scale'});
    notifyListeners();
  }

  /// Record a successful backup export/upload (JSON copy or WebDAV).
  void markBackupDone() {
    lastBackupAt = DateTime.now();
    _persist(only: {'last_backup_at_ms'});
    notifyListeners();
  }

  void dismissBackupHint() {
    backupHintDismissed = true;
    _persist(only: {'backup_hint_dismissed'});
    notifyListeners();
  }

  void setIptvGridView(bool grid) {
    iptvGridView = grid;
    _persist(only: {'iptv_grid_view'});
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
      // All addon x type catalogs in parallel, each capped at 8s so
      // one slow addon cannot hold the whole home page. Results render
      // progressively, but merging is deterministic: catalogs are
      // folded in addon/type order (not arrival order) and duplicates
      // (same IMDb id across addons) merge into the richer copy, so
      // the home page layout is stable between loads.
      final slots = <int, List<MediaTitle>>{};
      Object? lastError;
      final tasks = <Future<void>>[];
      var slotIndex = 0;
      List<MediaTitle> mergedSoFar() => CatalogOrganizer.dedupe([
        for (var i = 0; i < slotIndex; i++) ...?slots[i],
      ]);
      for (final addon in catalogAddons) {
        for (final type in const ['movie', 'series']) {
          if (!addon.types.contains(type)) continue;
          final slot = slotIndex++;
          tasks.add(() async {
            try {
              slots[slot] = await stremioService.fetchCatalog(
                addon,
                type: type,
                timeout: const Duration(seconds: 8),
              );
              if (!_disposed && slots.isNotEmpty) {
                mediaCatalog = mergedSoFar();
                notifyListeners();
              }
            } catch (e) {
              lastError = e;
            }
          }());
        }
      }
      await Future.wait(tasks);
      final merged = mergedSoFar();
      if (merged.isNotEmpty) {
        mediaCatalog = merged;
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
    final collected = <MediaTitle>[];
    // Instant first paint from the already-loaded home catalog.
    final lower = q.toLowerCase();
    for (final m in mediaCatalog) {
      if (m.title.toLowerCase().contains(lower) ||
          m.originalTitle.toLowerCase().contains(lower)) {
        collected.add(m);
      }
    }
    if (collected.isNotEmpty) {
      onPartial?.call(CatalogOrganizer.dedupe(collected));
    }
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
            if (items.isNotEmpty) {
              collected.addAll(items);
              onPartial?.call(CatalogOrganizer.dedupe(collected));
            }
          } catch (e) {
            lastError = e;
          } finally {
            pending--;
          }
        }());
      }
    }
    if (tasks.isEmpty) {
      final local = CatalogOrganizer.dedupe(collected);
      return MovieSearchOutcome(
        local,
        error: local.isEmpty ? '没有启用的片库插件，请在插件中心添加' : null,
      );
    }
    var timedOut = false;
    try {
      await Future.wait(tasks).timeout(const Duration(seconds: 5));
    } on TimeoutException {
      timedOut = pending > 0;
    }
    final results = CatalogOrganizer.dedupe(collected);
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
    if (history.length > 60) history = history.take(60).toList();
    _persist(only: {'history'});
    notifyListeners();
  }

  void removeHistoryItem(HistoryItem item) {
    history.removeWhere(
      (h) =>
          (h.id == item.id && h.section == item.section) ||
          historyKey(h) == historyKey(item),
    );
    _persist(only: {'history'});
    notifyListeners();
  }

  void clearHistory({AppSection? section}) {
    if (section == null) {
      history = [];
    } else {
      history = history.where((h) => h.section != section).toList();
    }
    _persist(only: {'history'});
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
    if (!likedTrackIds.add(id)) {
      likedTrackIds.remove(id);
      likedTracks = likedTracks.where((t) => t.id != id).toList();
    }
    _persist(only: {'liked_tracks', 'liked_tracks_full'});
    notifyListeners();
  }

  /// Favorite/unfavorite keeping the full track for the favorites
  /// playlist. UI entry points use this; [toggleLikeTrack] remains
  /// for id-only callers.
  void toggleLikeTrackObject(MusicTrack track) {
    if (likedTrackIds.contains(track.id)) {
      likedTrackIds.remove(track.id);
      likedTracks = likedTracks.where((t) => t.id != track.id).toList();
    } else {
      likedTrackIds.add(track.id);
      likedTracks = [
        track,
        ...likedTracks.where((t) => t.id != track.id),
      ];
    }
    _persist(only: {'liked_tracks', 'liked_tracks_full'});
    notifyListeners();
  }

  bool isLiked(String trackId) => likedTrackIds.contains(trackId);

  void removeLikedTrack(String trackId) {
    likedTrackIds.remove(trackId);
    likedTracks = likedTracks.where((t) => t.id != trackId).toList();
    _persist(only: {'liked_tracks', 'liked_tracks_full'});
    notifyListeners();
  }

  /// Batch-remove favorites (multi-select management).
  void removeLikedTracks(Set<String> trackIds) {
    if (trackIds.isEmpty) return;
    likedTrackIds.removeAll(trackIds);
    likedTracks = likedTracks.where((t) => !trackIds.contains(t.id)).toList();
    _persist(only: {'liked_tracks', 'liked_tracks_full'});
    notifyListeners();
  }

  void clearLikedTracks() {
    likedTrackIds.clear();
    likedTracks = [];
    _persist(only: {'liked_tracks', 'liked_tracks_full'});
    notifyListeners();
  }

  void recordMusicHistoryTrack(MusicTrack track) {
    musicHistoryTracks = [
      track,
      ...musicHistoryTracks.where(
        (t) =>
            t.id != track.id &&
            !(t.title.toLowerCase() == track.title.toLowerCase() &&
                t.artist.toLowerCase() == track.artist.toLowerCase()),
      ),
    ].take(100).toList();
    _persist(only: {'music_history_tracks'});
  }

  void removeMusicHistoryTrack(String trackId) {
    musicHistoryTracks =
        musicHistoryTracks.where((t) => t.id != trackId).toList();
    _persist(only: {'music_history_tracks'});
    notifyListeners();
  }

  /// Batch-remove play-history entries (multi-select management).
  void removeMusicHistoryTracks(Set<String> trackIds) {
    if (trackIds.isEmpty) return;
    musicHistoryTracks =
        musicHistoryTracks.where((t) => !trackIds.contains(t.id)).toList();
    _persist(only: {'music_history_tracks'});
    notifyListeners();
  }

  void clearMusicHistory() {
    musicHistoryTracks = [];
    _persist(only: {'music_history_tracks'});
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
    _setupNowPlayingCommands();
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
      _pushNowPlaying();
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
      _pushNowPlaying(force: true);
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
    recordMusicHistoryTrack(track);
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
        shelfGroup: books[i].shelfGroup,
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

  /// Shelf groups present on the shelf, 未分组 last.
  List<String> get shelfGroups {
    final groups = <String>{};
    for (final b in books) {
      groups.add(b.shelfGroup);
    }
    final sorted = groups.toList()..sort();
    sorted.remove(BookItem.defaultShelfGroup);
    if (groups.contains(BookItem.defaultShelfGroup)) {
      sorted.add(BookItem.defaultShelfGroup);
    }
    return sorted;
  }

  void setBookShelfGroup(String bookId, String group) {
    final g = group.trim().isEmpty ? BookItem.defaultShelfGroup : group.trim();
    var changed = false;
    books = books.map((b) {
      if (b.id != bookId || b.shelfGroup == g) return b;
      changed = true;
      return b.copyWith(shelfGroup: g);
    }).toList();
    if (!changed) return;
    _persist(only: {'books'});
    notifyListeners();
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
    // Persist the speech rate (v1.1.2: previously reset every launch).
    SharedPreferences.getInstance()
        .then((prefs) => prefs.setDouble('tts_rate', config.rate))
        .catchError((_) => false);
    notifyListeners();
  }

  /// Speech-rate multiplier shown in UI. flutter_tts rate 0.52 = 1.0x
  /// (the historical default); iOS AVSpeech rate caps at 1.0, so the
  /// honest ceiling is ~1.9x.
  double get ttsRateMultiplier =>
      ((ttsConfig.rate / 0.52) * 10).round() / 10;

  void setTtsRateMultiplier(double multiplier) {
    final m = multiplier.clamp(0.5, 1.9);
    updateTtsConfig(ttsConfig.copyWith(rate: (m * 0.52).clamp(0.2, 1.0)));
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

  /// Close (X) on the audiobook mini bar: stop TTS and clear the
  /// active book so the bar actually disappears. stopAudiobook alone
  /// only pauses — the bar visibility keys off activeListeningBook,
  /// so the bar stayed on screen (v1.1.2 device feedback).
  Future<void> dismissAudiobook() async {
    isAudiobookPlaying = false;
    activeListeningBook = null;
    notifyListeners();
    await ttsService.stop();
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

  void addWeboxSource(WeboxSource source) {
    weboxSources.removeWhere((w) => w.id == source.id);
    weboxSources.insert(0, source);
    weboxService.clearCache(source.id);
    _persist();
    notifyListeners();
  }

  void removeWeboxSource(String id) {
    weboxSources.removeWhere((w) => w.id == id);
    weboxService.clearCache(id);
    _persist();
    notifyListeners();
  }

  void updateWeboxSettings(String id, Map<String, Object?> settings) {
    final i = weboxSources.indexWhere((w) => w.id == id);
    if (i < 0) return;
    final old = weboxSources[i];
    weboxSources[i] = old.copyWith(
      settings: settings,
      generation: old.generation + 1,
    );
    weboxService.clearCache(id);
    _persist();
    notifyListeners();
  }

  CatpawSource? get activeCatpawSource {
    for (final c in catpawSources) {
      if (c.id == activeCatpawSourceId) return c;
    }
    return catpawSources.isEmpty ? null : catpawSources.first;
  }

  /// Add (or update, when re-importing the same address) a CatPaw
  /// source and select it. Selecting a source while the embedded
  /// Node already runs another one only takes effect after an app
  /// restart; the UI must say so (see CatpawService.ensureStarted).
  void addCatpawSource(CatpawSource source, {bool setActive = true}) {
    final existing = catpawSources.where((c) => c.id == source.id).firstOrNull;
    catpawSources.removeWhere((c) => c.id == source.id);
    catpawSources.insert(
      0,
      existing == null
          ? source
          : source.copyWith(addedAt: existing.addedAt),
    );
    if (setActive) activeCatpawSourceId = source.id;
    _persist(only: {'catpaw_sources', 'catpaw_active'});
    notifyListeners();
  }

  void removeCatpawSource(String id) {
    final removed = catpawSources.where((c) => c.id == id).firstOrNull;
    catpawSources.removeWhere((c) => c.id == id);
    if (activeCatpawSourceId == id) {
      activeCatpawSourceId =
          catpawSources.isEmpty ? null : catpawSources.first.id;
    }
    if (removed != null) {
      // Best effort; skipped by the service while this source is
      // the one running in the embedded Node.
      unawaited(catpawService.deleteFiles(removed));
    }
    _persist(only: {'catpaw_sources', 'catpaw_active'});
    notifyListeners();
  }

  void setActiveCatpawSource(String id) {
    if (!catpawSources.any((c) => c.id == id)) return;
    if (activeCatpawSourceId == id) return;
    activeCatpawSourceId = id;
    _persist(only: {'catpaw_active'});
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
    sleepTimerMinutes = minutes <= 0 ? 0 : minutes;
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
        sleepTimerMinutes = 0;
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
    _persist(only: {'webdav_url', 'webdav_user'});
    notifyListeners();
  }

  Map<String, dynamic> _backupMap({
    bool includeBookContent = false,
    bool includeEpg = false,
  }) {
    Map<String, dynamic> bookJson(BookItem b) {
      final j = b.toJson();
      if (!includeBookContent) {
        // Chapter bodies are re-fetchable from the source and can be
        // megabytes; keep the table of contents + progress only.
        j['chapters'] = [
          for (final c in b.chapters)
            {'index': c.index, 'title': c.title, 'content': '', 'url': c.url},
        ];
      }
      return j;
    }

    Map<String, dynamic> channelJson(IptvChannel c) {
      final j = c.toJson();
      if (!includeEpg) j['epg'] = const [];
      return j;
    }

    return {
      'app': 'OmniVerse',
      'version': appVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'includesBookContent': includeBookContent,
      'includesEpg': includeEpg,
      'musicUiStyle': musicUiStyle.id,
      'musicQuality': musicQuality.id,
      'isLightTheme': isLightTheme,
      'themeMode': themeMode.name,
      'videoSpeed': videoSpeed,
      'skipPrefs': skipPrefs,
      'p2pCacheLimitMb': p2pCacheLimitMb,
      'reader': {
        'theme': readerTheme.index,
        'fontSize': readerFontSize,
        'lineHeight': readerLineHeight,
        'tocDescending': tocDescending,
      },
      'iptvGridView': iptvGridView,
      'activeTvboxConfigId': activeTvboxConfigId,
      'activeCatpawSourceId': activeCatpawSourceId,
      'webDav': {'url': webDavUrl, 'user': webDavUser},
      'stremioAddons': stremioAddons.map((e) => e.toJson()).toList(),
      'subtitleProviders': subtitleProviders.map((e) => e.toJson()).toList(),
      'musicPlugins': musicPlugins.map((e) => e.toJson()).toList(),
      'playlists': playlists.map((e) => e.toJson()).toList(),
      'bookSources': bookSources.map((e) => e.toJson()).toList(),
      'books': books.map(bookJson).toList(),
      'iptvSources': iptvSources.map((e) => e.toJson()).toList(),
      'tvboxConfigs': tvboxConfigs.map((e) => e.toJson()).toList(),
      'weboxSources': weboxSources.map((e) => e.toJson()).toList(),
      'catpawSources': catpawSources.map((e) => e.toJson()).toList(),
      'iptvChannels': iptvChannels.map(channelJson).toList(),
      'history': history.map((e) => e.toJson()).toList(),
      'musicHistoryTracks': musicHistoryTracks.map((e) => e.toJson()).toList(),
      'likedTracks': likedTracks.map((e) => e.toJson()).toList(),
      'likedTrackIds': likedTrackIds.toList(),
      'movieWatchlist': movieWatchlist.toList(),
      'searchHistories': {
        'movies': movieSearchHistory,
        'music': musicSearchHistory,
        'novels': novelSearchHistory,
      },
      'stats': {
        'musicMinutes': totalMusicMinutes,
        'videoHours': totalVideoHours,
        'chapters': totalChaptersRead,
      },
    };
  }

  /// Compact JSON (pretty-printing a multi-MB backup only bloats it).
  String exportBackupJson({
    bool includeBookContent = false,
    bool includeEpg = false,
  }) => jsonEncode(
    _backupMap(
      includeBookContent: includeBookContent,
      includeEpg: includeEpg,
    ),
  );

  /// Serialize in an isolate so a large backup never freezes the UI.
  Future<String> exportBackupJsonAsync({
    bool includeBookContent = false,
    bool includeEpg = false,
  }) async {
    final map = _backupMap(
      includeBookContent: includeBookContent,
      includeEpg: includeEpg,
    );
    try {
      return await compute(_encodeBackupMap, map);
    } catch (_) {
      return jsonEncode(map);
    }
  }

  /// Parse + validate only; nothing is applied. Show
  /// [BackupData.summaryLines] for confirmation, then [applyBackup].
  Future<BackupData> previewBackupJson(String raw) async {
    try {
      return await compute(_parseBackupRaw, raw);
    } on FormatException {
      rethrow;
    } catch (_) {
      // Isolate transport fallback; validation errors still surface.
      return _parseBackupRaw(raw);
    }
  }

  /// Apply a validated backup and wait until it is persisted before
  /// returning, so a success message never precedes the write.
  Future<BackupImportResult> applyBackup(BackupData data) async {
    if (data.stremioAddons != null) stremioAddons = data.stremioAddons!;
    if (data.subtitleProviders != null) {
      subtitleProviders = data.subtitleProviders!;
    }
    if (data.musicPlugins != null) musicPlugins = data.musicPlugins!;
    if (data.playlists != null) playlists = data.playlists!;
    if (data.bookSources != null) bookSources = data.bookSources!;
    if (data.books != null) books = data.books!;
    if (data.tvboxConfigs != null) tvboxConfigs = data.tvboxConfigs!;
    if (data.weboxSources != null) weboxSources = data.weboxSources!;
    if (data.catpawSources != null) catpawSources = data.catpawSources!;
    if (data.activeCatpawSourceId != null &&
        catpawSources.any((c) => c.id == data.activeCatpawSourceId)) {
      activeCatpawSourceId = data.activeCatpawSourceId;
    } else if (data.catpawSources != null) {
      activeCatpawSourceId =
          catpawSources.isEmpty ? null : catpawSources.first.id;
    }
    if (data.activeTvboxConfigId != null &&
        tvboxConfigs.any((c) => c.id == data.activeTvboxConfigId)) {
      activeTvboxConfigId = data.activeTvboxConfigId;
    } else if (data.tvboxConfigs != null) {
      activeTvboxConfigId =
          tvboxConfigs.isEmpty ? null : tvboxConfigs.first.id;
    }
    if (data.iptvSources != null) iptvSources = data.iptvSources!;
    if (data.iptvChannels != null) iptvChannels = data.iptvChannels!;
    if (data.history != null) history = data.history!;
    if (data.musicHistoryTracks != null) {
      musicHistoryTracks = data.musicHistoryTracks!;
    }
    if (data.likedTracks != null) likedTracks = data.likedTracks!;
    if (data.likedTrackIds != null || data.likedTracks != null) {
      likedTrackIds
        ..clear()
        ..addAll(data.likedTrackIds ?? const [])
        ..addAll(likedTracks.map((t) => t.id));
      likedTracks =
          likedTracks.where((t) => likedTrackIds.contains(t.id)).toList();
    }
    if (data.movieWatchlist != null) {
      movieWatchlist
        ..clear()
        ..addAll(data.movieWatchlist!);
    }
    if (data.searchHistories != null) {
      movieSearchHistory = data.searchHistories!['movies'] ?? [];
      musicSearchHistory = data.searchHistories!['music'] ?? [];
      novelSearchHistory = data.searchHistories!['novels'] ?? [];
    }
    if (data.musicUiStyle != null) musicUiStyle = data.musicUiStyle!;
    if (data.musicQuality != null) musicQuality = data.musicQuality!;
    if (data.themeMode != null) {
      themeMode = data.themeMode!;
    } else if (data.isLightTheme != null) {
      themeMode = data.isLightTheme! ? AppThemeMode.light : AppThemeMode.dark;
    }
    if (data.videoSpeed != null) videoSpeed = data.videoSpeed!;
    if (data.skipPrefs != null) {
      skipPrefs
        ..clear()
        ..addAll(data.skipPrefs!);
    }
    if (data.p2pCacheLimitMb != null) {
      p2pCacheLimitMb = data.p2pCacheLimitMb!;
    }
    if (data.readerThemeIndex != null) {
      readerTheme = ReaderThemeMode.values[data.readerThemeIndex!];
    }
    if (data.readerFontSize != null) readerFontSize = data.readerFontSize!;
    if (data.readerLineHeight != null) {
      readerLineHeight = data.readerLineHeight!;
    }
    if (data.tocDescending != null) tocDescending = data.tocDescending!;
    if (data.iptvGridView != null) iptvGridView = data.iptvGridView!;
    if (data.webDavUrl != null) webDavUrl = data.webDavUrl!;
    if (data.webDavUser != null) webDavUser = data.webDavUser!;
    if (data.stats != null) {
      totalMusicMinutes = data.stats!['musicMinutes'] ?? totalMusicMinutes;
      totalVideoHours = data.stats!['videoHours'] ?? totalVideoHours;
      totalChaptersRead = data.stats!['chapters'] ?? totalChaptersRead;
    }
    await _persist();
    if (_disposed) {
      return BackupImportResult(
        count: data.totalCount,
        dropped: data.totalDropped,
        summaryLines: data.summaryLines,
      );
    }
    notifyListeners();
    if (data.stremioAddons != null) {
      unawaited(loadMovieCatalog(force: true));
    }
    return BackupImportResult(
      count: data.totalCount,
      dropped: data.totalDropped,
      summaryLines: data.summaryLines,
    );
  }

  /// Synchronous convenience (tests / small pasted backups). Still
  /// atomic: the whole file is validated before anything is applied.
  int importBackupJson(String raw) {
    final data = _parseBackupRaw(raw);
    unawaited(applyBackup(data));
    return data.totalCount;
  }

  String _webDavBase() {
    final base = webDavUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) throw Exception('请先填写 WebDAV 地址');
    return base;
  }

  String _webDavFileUrl() {
    final base = _webDavBase();
    return base.endsWith('.json') ? base : '$base/omniverse-backup.json';
  }

  Map<String, String> _webDavHeaders(String password) => {
    'Authorization':
        'Basic ${base64Encode(utf8.encode('$webDavUser:$password'))}',
    'Content-Type': 'application/json; charset=utf-8',
  };

  static String webDavStatusMessage(int status, String action) =>
      switch (status) {
        401 || 403 => 'WebDAV $action失败：账号或密码不对（HTTP $status），检查应用密码',
        404 => 'WebDAV $action失败：路径不存在（HTTP 404），检查地址是否正确',
        409 => 'WebDAV $action失败：上级目录不存在（HTTP 409），请先在网盘里建好目录',
        507 => 'WebDAV $action失败：网盘空间不足（HTTP 507）',
        >= 500 => 'WebDAV $action失败：服务器错误（HTTP $status），稍后再试',
        _ => 'WebDAV $action失败：HTTP $status',
      };

  Future<void> uploadBackupToWebDav(
    String password, {
    bool includeBookContent = false,
    bool includeEpg = false,
  }) async {
    final base = _webDavBase();
    final headers = _webDavHeaders(password);
    try {
      // Create the target directory first; many servers 409 on PUT
      // when the parent collection does not exist yet.
      if (!base.endsWith('.json')) {
        final req = http.Request('MKCOL', Uri.parse(base))
          ..headers.addAll(headers);
        final res = await _http
            .send(req)
            .timeout(const Duration(seconds: 20));
        await res.stream.drain<void>();
        // 201 created, 405 already exists, 301/302 some servers redirect.
        if (![201, 405, 301, 302].contains(res.statusCode)) {
          throw Exception(webDavStatusMessage(res.statusCode, '建目录'));
        }
      }
      final body = await exportBackupJsonAsync(
        includeBookContent: includeBookContent,
        includeEpg: includeEpg,
      );
      final res = await _http
          .put(Uri.parse(_webDavFileUrl()), headers: headers, body: body)
          .timeout(const Duration(seconds: 30));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception(webDavStatusMessage(res.statusCode, '上传'));
      }
      markBackupDone();
    } on TimeoutException {
      throw Exception('WebDAV 上传超时：网络太慢或服务器无响应，稍后再试');
    }
  }

  /// Download + validate only; caller confirms, then [applyBackup].
  Future<BackupData> downloadBackupFromWebDav(String password) async {
    http.Response res;
    try {
      res = await _http
          .get(Uri.parse(_webDavFileUrl()), headers: _webDavHeaders(password))
          .timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw Exception('WebDAV 下载超时：网络太慢或服务器无响应，稍后再试');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception(webDavStatusMessage(res.statusCode, '下载'));
    }
    return previewBackupJson(utf8.decode(res.bodyBytes));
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
