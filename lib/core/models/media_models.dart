import 'dart:convert';

import '../url_normalize.dart';

enum AppSection { movies, music, novels, iptv, hub }

/// Global appearance preference: follow the system, or pin light/dark.
enum AppThemeMode {
  system('跟随系统'),
  light('浅色'),
  dark('深色');

  const AppThemeMode(this.label);
  final String label;

  static AppThemeMode fromId(String? id) => AppThemeMode.values.firstWhere(
    (e) => e.name == id,
    orElse: () => AppThemeMode.dark,
  );
}

enum MusicUiStyle {
  spotify('Spotify', '经典绿黑 · 效率歌单', 'spotify'),
  appleMusic('Apple Music', '流光毛玻璃 · 沉浸歌词', 'apple_music'),
  tidal('Tidal', '极简纯黑 · Hi-Fi 规格', 'tidal');

  const MusicUiStyle(this.label, this.subtitle, this.id);
  final String label;
  final String subtitle;
  final String id;

  static MusicUiStyle fromId(String? id) => MusicUiStyle.values.firstWhere(
    (e) => e.id == id,
    orElse: () => MusicUiStyle.appleMusic,
  );
}

enum ReaderThemeMode {
  paper('纸感白', 0xFFF7F4EE, 0xFF1F1E1B, 0xFFE6E0D3),
  sepia('暖羊皮', 0xFFF2E6D0, 0xFF3E2F1E, 0xFFE2D2B5),
  forest('护眼绿', 0xFFDCE8DC, 0xFF1D3021, 0xFFC8DAC9),
  dark('柔暗灰', 0xFF1D1D20, 0xFFD8D8DC, 0xFF2B2B30),
  midnight('极夜黑', 0xFF050507, 0xFFAEB4BE, 0xFF141418),
  // Appended in v1.1.1 (index-persisted, so never reorder above).
  mistBlue('晨雾蓝', 0xFFE3EBF2, 0xFF1E2A38, 0xFFD2DEE9),
  sakura('樱粉', 0xFFF9ECEC, 0xFF3A2226, 0xFFF0DADA),
  bamboo('竹青', 0xFFE6EFE3, 0xFF22301F, 0xFFD3E2CC);

  const ReaderThemeMode(
    this.label,
    this.backgroundHex,
    this.textHex,
    this.surfaceHex,
  );
  final String label;
  final int backgroundHex;
  final int textHex;
  final int surfaceHex;
}

enum MusicPluginFormat {
  builtin('旧版内置音源', '已移除，仅兼容旧数据'),
  eclipse('Eclipse Addon', 'HTTP 协议插件'),
  spotiflac('SpotiFLAC Ext', '.spotiflac-ext 扩展'),
  subsonic('Subsonic / Navidrome', '自建音乐库'),
  jellyfin('Jellyfin / Emby', '媒体服务器'),
  plex('Plex Media', '个人云音乐'),
  spine8('8SPINE 模块', 'JS 模块源（执行待下一期）'),
  script('JS 脚本插件', '粘贴/选文件导入，本地沙箱运行');

  const MusicPluginFormat(this.label, this.description);
  final String label;
  final String description;
}

enum PlaylistImportPlatform {
  qqMusic('QQ音乐', 'y.qq.com', 0xFF31C27C),
  netease('网易云音乐', 'music.163.com', 0xFFC20C0C),
  tidal('Tidal', 'tidal.com', 0xFF00D4E4),
  spotify('Spotify', 'open.spotify.com', 0xFF1DB954),
  kuwo('酷我音乐', 'kuwo.cn', 0xFFF5C142),
  kugou('酷狗音乐', 'kugou.com', 0xFF1D82FE),
  appleMusic('Apple Music', 'music.apple.com', 0xFFFA243C),
  youtubeMusic('YouTube Music', 'music.youtube.com', 0xFFFF0033),
  bodian('波点音乐', 'bodian.kuwo.cn', 0xFF5FE2C5),
  qishui('汽水音乐', 'music.douyin.com', 0xFF24F0A3),
  fileText('M3U / CSV / JSON / 文本', '本地歌单文本', 0xFF8E8E93);

  const PlaylistImportPlatform(this.label, this.domainHint, this.colorHex);
  final String label;
  final String domainHint;
  final int colorHex;
}

// ============================================================================
// Stremio & Movies Models
// ============================================================================

class StremioAddon {
  const StremioAddon({
    required this.id,
    required this.name,
    required this.version,
    required this.manifestUrl,
    required this.description,
    this.resources = const ['catalog', 'meta', 'stream'],
    this.types = const ['movie', 'series'],
    this.enabled = true,
    this.isOfficial = false,
    this.catalogs = const [],
  });

  final String id;
  final String name;
  final String version;
  final String manifestUrl;
  final String description;
  final List<String> resources;
  final List<String> types;
  final bool enabled;
  final bool isOfficial;
  final List<Map<String, String>> catalogs; // {type,id,name}

  String get baseUrl {
    final trimmed = manifestUrl.trim();
    if (trimmed.endsWith('/manifest.json')) {
      return trimmed.substring(0, trimmed.length - '/manifest.json'.length);
    }
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  StremioAddon copyWith({
    bool? enabled,
    String? name,
    String? version,
    String? description,
    List<String>? resources,
    List<String>? types,
    List<Map<String, String>>? catalogs,
  }) => StremioAddon(
    id: id,
    name: name ?? this.name,
    version: version ?? this.version,
    manifestUrl: manifestUrl,
    description: description ?? this.description,
    resources: resources ?? this.resources,
    types: types ?? this.types,
    enabled: enabled ?? this.enabled,
    isOfficial: isOfficial,
    catalogs: catalogs ?? this.catalogs,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'version': version,
    'manifestUrl': manifestUrl,
    'description': description,
    'resources': resources,
    'types': types,
    'enabled': enabled,
    'isOfficial': isOfficial,
    'catalogs': catalogs,
  };

  factory StremioAddon.fromJson(Map<String, dynamic> json) => StremioAddon(
    id: json['id']?.toString() ?? 'addon_${json['name']}',
    name: json['name']?.toString() ?? 'Stremio 插件',
    version: json['version']?.toString() ?? '1.0.0',
    manifestUrl: json['manifestUrl']?.toString() ?? '',
    description: json['description']?.toString() ?? '',
    resources:
        (json['resources'] as List?)?.map((e) => e.toString()).toList() ??
        const ['catalog', 'stream'],
    types:
        (json['types'] as List?)?.map((e) => e.toString()).toList() ??
        const ['movie', 'series'],
    enabled: json['enabled'] as bool? ?? true,
    isOfficial: json['isOfficial'] as bool? ?? false,
    catalogs:
        (json['catalogs'] as List?)
            ?.whereType<Map>()
            .map(
              (m) => {
                'type': m['type']?.toString() ?? 'movie',
                'id': m['id']?.toString() ?? 'top',
                'name': m['name']?.toString() ?? '',
              },
            )
            .toList() ??
        const [],
  );
}

class StremioEpisode {
  const StremioEpisode({
    required this.id,
    required this.season,
    required this.episode,
    required this.title,
    this.overview = '',
    this.durationMinutes = 45,
  });

  final String id;
  final int season;
  final int episode;
  final String title;
  final String overview;
  final int durationMinutes;
}

class StremioStream {
  const StremioStream({
    required this.id,
    required this.name,
    required this.title,
    this.url,
    this.quality = '1080p',
    this.codec = 'H.264',
    this.audio = 'AAC 5.1',
    this.sizeLabel = '',
    this.addonName = '内置源',
    this.isHdr = false,
    this.isDirect = true,
    this.infoHash,
    this.fileIdx,
    this.sources = const [],
    this.seeders,
  });

  final String id;
  final String name;
  final String title;
  final String? url;
  final String quality;
  final String codec;
  final String audio;
  final String sizeLabel;
  final String addonName;
  final bool isHdr;
  final bool isDirect;
  final String? infoHash;
  final int? fileIdx;
  final List<String> sources;
  final int? seeders;

  bool get isTorrent => infoHash != null && infoHash!.isNotEmpty;

  /// Public trackers appended to every magnet as a fallback when the
  /// addon provides none (or dead ones). DHT/PEX still apply.
  static const publicTrackers = [
    // HTTP(S) first: UDP tracker/DHT traffic is often dropped by
    // carrier NAT and proxy TUN setups in China, leaving peer count
    // at 0 even on well-seeded torrents. HTTP announce still returns
    // peers, and peer connections themselves are TCP.
    'http://tracker.opentrackr.org:1337/announce',
    'https://open.ftorrent.com:443/announce',
    'http://tracker.ipv6tracker.ru:80/announce',
    'udp://tracker.opentrackr.org:1337/announce',
    'udp://open.stealth.si:80/announce',
    'udp://tracker.torrent.eu.org:451/announce',
    'udp://tracker.bittor.pw:1337/announce',
    'udp://public.popcorn-tracker.org:6969/announce',
    'udp://tracker.dler.org:6969/announce',
    'udp://exodus.desync.com:6969/announce',
    'udp://open.demonii.com:1337/announce',
  ];

  /// Magnet link for infoHash streams (seed streams without debrid).
  String? get magnetUrl {
    if (!isTorrent) return null;
    final seen = <String>{};
    final all = <String>[
      for (final t in sources)
        if (t.startsWith('tracker:')) t.substring(8),
      ...publicTrackers,
    ].where((t) => t.isNotEmpty && seen.add(t));
    final trackers = all
        .map((t) => '&tr=${Uri.encodeComponent(t)}')
        .join();
    return 'magnet:?xt=urn:btih:$infoHash$trackers';
  }
}

class MediaTitle {
  const MediaTitle({
    required this.id,
    required this.title,
    required this.originalTitle,
    required this.type,
    required this.year,
    required this.rating,
    required this.durationLabel,
    required this.genres,
    required this.description,
    required this.paletteStart,
    required this.paletteEnd,
    required this.accentHex,
    this.posterUrl,
    this.backdropUrl,
    this.maturityRating = 'PG-13',
    this.tags = const [],
    this.cast = const [],
    this.director = '',
    this.progress = 0.0,
    this.topRank,
    this.isSeries = false,
    this.streams = const [],
    this.episodes = const [],
    this.sourceAddon = '',
  });

  final String id;
  final String title;
  final String originalTitle;
  final String type; // movie | series | anime | documentary
  final int year;
  final double rating;
  final String durationLabel;
  final List<String> genres;
  final String description;
  final int paletteStart;
  final int paletteEnd;
  final int accentHex;
  final String? posterUrl;
  final String? backdropUrl;
  final String maturityRating;
  final List<String> tags;
  final List<String> cast;
  final String director;
  final double progress;
  final int? topRank;
  final bool isSeries;
  final List<StremioStream> streams;
  final List<StremioEpisode> episodes;
  final String sourceAddon;

  MediaTitle copyWith({
    String? description,
    List<String>? genres,
    List<String>? cast,
    String? director,
    double? progress,
    List<StremioStream>? streams,
    List<StremioEpisode>? episodes,
    String? posterUrl,
    String? backdropUrl,
    double? rating,
    String? durationLabel,
  }) => MediaTitle(
    id: id,
    title: title,
    originalTitle: originalTitle,
    type: type,
    year: year,
    rating: rating ?? this.rating,
    durationLabel: durationLabel ?? this.durationLabel,
    genres: genres ?? this.genres,
    description: description ?? this.description,
    paletteStart: paletteStart,
    paletteEnd: paletteEnd,
    accentHex: accentHex,
    posterUrl: posterUrl ?? this.posterUrl,
    backdropUrl: backdropUrl ?? this.backdropUrl,
    maturityRating: maturityRating,
    tags: tags,
    cast: cast ?? this.cast,
    director: director ?? this.director,
    progress: progress ?? this.progress,
    topRank: topRank,
    isSeries: isSeries,
    streams: streams ?? this.streams,
    episodes: episodes ?? this.episodes,
    sourceAddon: sourceAddon,
  );

  /// Catalog cache (home page shows last result instantly, refreshes
  /// in the background). Streams/episodes are re-fetched on demand.
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'originalTitle': originalTitle,
    'type': type,
    'year': year,
    'rating': rating,
    'durationLabel': durationLabel,
    'genres': genres,
    'description': description,
    'paletteStart': paletteStart,
    'paletteEnd': paletteEnd,
    'accentHex': accentHex,
    'posterUrl': posterUrl,
    'backdropUrl': backdropUrl,
    'maturityRating': maturityRating,
    'progress': progress,
    'isSeries': isSeries,
    'sourceAddon': sourceAddon,
  };

  factory MediaTitle.fromJson(Map<String, dynamic> j) => MediaTitle(
    id: j['id']?.toString() ?? '',
    title: j['title']?.toString() ?? '未命名影片',
    originalTitle: j['originalTitle']?.toString() ?? '',
    type: j['type']?.toString() ?? 'movie',
    year: (j['year'] as num?)?.toInt() ?? 0,
    rating: (j['rating'] as num?)?.toDouble() ?? 0,
    durationLabel: j['durationLabel']?.toString() ?? '',
    genres: (j['genres'] as List?)?.map((e) => e.toString()).toList() ?? const [],
    description: j['description']?.toString() ?? '',
    paletteStart: (j['paletteStart'] as num?)?.toInt() ?? 0xFF1F2937,
    paletteEnd: (j['paletteEnd'] as num?)?.toInt() ?? 0xFF09090B,
    accentHex: (j['accentHex'] as num?)?.toInt() ?? 0xFFE50914,
    posterUrl: j['posterUrl']?.toString(),
    backdropUrl: j['backdropUrl']?.toString(),
    maturityRating: j['maturityRating']?.toString() ?? 'PG-13',
    progress: (j['progress'] as num?)?.toDouble() ?? 0,
    isSeries: j['isSeries'] == true,
    sourceAddon: j['sourceAddon']?.toString() ?? '',
  );
}

// ============================================================================
// Subtitles Models
// ============================================================================

class SubtitleProvider {
  const SubtitleProvider({
    required this.id,
    required this.name,
    required this.type,
    required this.endpoint,
    required this.description,
    this.languages = const ['简体中文', '繁体中文', '中英双语'],
    this.enabled = true,
    this.requiresKey = false,
    this.apiKey = '',
    this.priority = 0,
  });

  final String id;
  final String name;
  final String type; // stremio | subdl | assrt
  final String endpoint;
  final String description;
  final List<String> languages;
  final bool enabled;
  final bool requiresKey;
  final String apiKey;
  final int priority;

  SubtitleProvider copyWith({
    bool? enabled,
    String? apiKey,
    int? priority,
  }) => SubtitleProvider(
    id: id,
    name: name,
    type: type,
    endpoint: endpoint,
    description: description,
    languages: languages,
    enabled: enabled ?? this.enabled,
    requiresKey: requiresKey,
    apiKey: apiKey ?? this.apiKey,
    priority: priority ?? this.priority,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'type': type,
    'endpoint': endpoint,
    'description': description,
    'languages': languages,
    'enabled': enabled,
    'requiresKey': requiresKey,
    'apiKey': apiKey,
    'priority': priority,
  };

  factory SubtitleProvider.fromJson(Map<String, dynamic> json) =>
      SubtitleProvider(
        id: json['id']?.toString() ?? 'sub_${json['name']}',
        name: json['name']?.toString() ?? '字幕库',
        type: json['type']?.toString() ?? 'stremio',
        endpoint: json['endpoint']?.toString() ?? '',
        description: json['description']?.toString() ?? '',
        languages:
            (json['languages'] as List?)?.map((e) => e.toString()).toList() ??
            const ['简体中文'],
        enabled: json['enabled'] as bool? ?? true,
        requiresKey: json['requiresKey'] as bool? ?? false,
        apiKey: json['apiKey']?.toString() ?? '',
        priority: (json['priority'] as num?)?.toInt() ?? 0,
      );
}

class SubtitleCue {
  const SubtitleCue({
    required this.start,
    required this.end,
    required this.text,
    this.secondaryText,
  });

  final Duration start;
  final Duration end;
  final String text;
  final String? secondaryText;
}

class SubtitleItem {
  const SubtitleItem({
    required this.id,
    required this.title,
    required this.language,
    required this.providerName,
    required this.format,
    this.url,
    this.downloads = 0,
    this.isBilingual = false,
    this.isVerified = true,
    this.cues = const [],
  });

  final String id;
  final String title;
  final String language;
  final String providerName;
  final String format; // srt | vtt | ass
  final String? url;
  final int downloads;
  final bool isBilingual;
  final bool isVerified;
  final List<SubtitleCue> cues;

  SubtitleItem copyWith({List<SubtitleCue>? cues}) => SubtitleItem(
    id: id,
    title: title,
    language: language,
    providerName: providerName,
    format: format,
    url: url,
    downloads: downloads,
    isBilingual: isBilingual,
    isVerified: isVerified,
    cues: cues ?? this.cues,
  );
}

class SubtitleStyleConfig {
  const SubtitleStyleConfig({
    this.fontSize = 18.0,
    this.bottomOffset = 44.0,
    this.offsetSeconds = 0.0,
    this.showBilingual = true,
    this.preferChinese = true,
    this.textColorHex = 0xFFFFFFFF,
    this.backgroundOpacity = 0.52,
  });

  final double fontSize;
  final double bottomOffset;
  final double offsetSeconds;
  final bool showBilingual;
  final bool preferChinese;
  final int textColorHex;
  final double backgroundOpacity;

  SubtitleStyleConfig copyWith({
    double? fontSize,
    double? bottomOffset,
    double? offsetSeconds,
    bool? showBilingual,
    bool? preferChinese,
    int? textColorHex,
    double? backgroundOpacity,
  }) => SubtitleStyleConfig(
    fontSize: fontSize ?? this.fontSize,
    bottomOffset: bottomOffset ?? this.bottomOffset,
    offsetSeconds: offsetSeconds ?? this.offsetSeconds,
    showBilingual: showBilingual ?? this.showBilingual,
    preferChinese: preferChinese ?? this.preferChinese,
    textColorHex: textColorHex ?? this.textColorHex,
    backgroundOpacity: backgroundOpacity ?? this.backgroundOpacity,
  );
}

// ============================================================================
// Music Models (builtin + Eclipse + SpotiFLAC registry)
// ============================================================================

class MusicPluginSetting {
  const MusicPluginSetting({
    required this.key,
    required this.label,
    required this.type, // select | toggle | text | number
    required this.defaultValue,
    this.help,
    this.options = const [],
  });

  final String key;
  final String label;
  final String type;
  final dynamic defaultValue;
  final String? help;
  final List<Map<String, String>> options;

  Map<String, dynamic> toJson() => {
    'key': key,
    'label': label,
    'type': type,
    'default': defaultValue,
    'help': help,
    'options': options,
  };

  factory MusicPluginSetting.fromJson(Map<String, dynamic> json) =>
      MusicPluginSetting(
        key: json['key']?.toString() ?? '',
        label: json['label']?.toString() ?? json['key']?.toString() ?? '',
        type: json['type']?.toString() ?? 'text',
        defaultValue: json['default'],
        help: json['help']?.toString(),
        options:
            (json['options'] as List?)
                ?.whereType<Map>()
                .map(
                  (m) => {
                    'value': m['value']?.toString() ?? '',
                    'label': m['label']?.toString() ?? '',
                  },
                )
                .toList() ??
            const [],
      );
}

class MusicPlugin {
  const MusicPlugin({
    required this.id,
    required this.name,
    required this.version,
    required this.url,
    required this.format,
    required this.description,
    this.resources = const ['search', 'stream'],
    this.contentType = 'music',
    this.enabled = true,
    this.isDefaultPlayback = false,
    this.healthy = true,
    this.latencyMs = 0,
    this.priority = 0,
    this.settingsSchema = const [],
    this.settingsValues = const {},
    this.isBuiltin = false,
  });

  final String id;
  final String name;
  final String version;
  final String url;
  final MusicPluginFormat format;
  final String description;
  final List<String> resources;
  final String contentType; // music | audiobook | podcast
  final bool enabled;
  final bool isDefaultPlayback;
  final bool healthy;
  final int latencyMs;
  final int priority;
  final List<MusicPluginSetting> settingsSchema;
  final Map<String, dynamic> settingsValues;
  final bool isBuiltin;

  String get baseUrl {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || uri.host.isEmpty) return url.trim();
    var path = uri.path;
    if (path.toLowerCase().endsWith('/manifest.json')) {
      path = path.substring(0, path.length - '/manifest.json'.length);
    }
    if (path.endsWith('/')) path = path.substring(0, path.length - 1);
    // Query (tokenised addon links) is carried in settingsValues and
    // re-appended per request; it must not pollute the base path.
    return uri.replace(path: path, query: null, fragment: null).toString();
  }

  MusicPlugin copyWith({
    bool? enabled,
    bool? isDefaultPlayback,
    bool? healthy,
    int? latencyMs,
    int? priority,
    Map<String, dynamic>? settingsValues,
    bool? isBuiltin,
  }) => MusicPlugin(
    id: id,
    name: name,
    version: version,
    url: url,
    format: format,
    description: description,
    resources: resources,
    contentType: contentType,
    enabled: enabled ?? this.enabled,
    isDefaultPlayback: isDefaultPlayback ?? this.isDefaultPlayback,
    healthy: healthy ?? this.healthy,
    latencyMs: latencyMs ?? this.latencyMs,
    priority: priority ?? this.priority,
    settingsSchema: settingsSchema,
    settingsValues: settingsValues ?? this.settingsValues,
    isBuiltin: isBuiltin ?? this.isBuiltin,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'version': version,
    'url': url,
    'format': format.name,
    'description': description,
    'resources': resources,
    'contentType': contentType,
    'enabled': enabled,
    'isDefaultPlayback': isDefaultPlayback,
    'healthy': healthy,
    'latencyMs': latencyMs,
    'priority': priority,
    'settingsSchema': settingsSchema.map((e) => e.toJson()).toList(),
    'settingsValues': settingsValues,
    'isBuiltin': isBuiltin,
  };

  factory MusicPlugin.fromJson(Map<String, dynamic> json) => MusicPlugin(
    id: json['id']?.toString() ?? 'plugin_${json['name']}',
    name: json['name']?.toString() ?? '音乐插件',
    version: json['version']?.toString() ?? '1.0.0',
    url: json['url']?.toString() ?? '',
    format: MusicPluginFormat.values.firstWhere(
      (f) => f.name == json['format'],
      orElse: () => MusicPluginFormat.eclipse,
    ),
    description: json['description']?.toString() ?? '',
    resources:
        (json['resources'] as List?)?.map((e) => e.toString()).toList() ??
        const ['search', 'stream'],
    contentType: json['contentType']?.toString() ?? 'music',
    enabled: json['enabled'] as bool? ?? true,
    isDefaultPlayback: json['isDefaultPlayback'] as bool? ?? false,
    healthy: json['healthy'] as bool? ?? true,
    latencyMs: (json['latencyMs'] as num?)?.toInt() ?? 0,
    priority: (json['priority'] as num?)?.toInt() ?? 0,
    settingsSchema:
        (json['settingsSchema'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map(MusicPluginSetting.fromJson)
            .toList() ??
        const [],
    settingsValues: (json['settingsValues'] as Map?)?.map(
      (k, v) => MapEntry(k.toString(), v),
    ) ?? const {},
    isBuiltin: json['isBuiltin'] as bool? ?? false,
  );
}

class MusicLyricLine {
  const MusicLyricLine({
    required this.timestamp,
    required this.text,
    this.translation,
  });

  final Duration timestamp;
  final String text;
  final String? translation;
}

class MusicTrack {
  const MusicTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.durationSeconds,
    required this.paletteStart,
    required this.paletteEnd,
    this.accentHex = 0xFFFA243C,
    this.artworkUrl,
    this.streamUrl,
    this.isrc,
    this.codec = 'FLAC',
    this.sampleRate = 96000,
    this.bitDepth = 24,
    this.bitrateLabel = 'Hi-Res Lossless',
    this.sourcePluginName = '未知来源',
    this.source = '',
    this.explicit = false,
    this.lyrics = const [],
  });

  final String id;
  final String title;
  final String artist;
  final String album;
  final int durationSeconds;
  final int paletteStart;
  final int paletteEnd;
  final int accentHex;
  final String? artworkUrl;
  final String? streamUrl;
  final String? isrc;
  final String codec;
  final int sampleRate;
  final int bitDepth;
  final String bitrateLabel;
  final String sourcePluginName;
  final String source; // plugin id | 'local' | '' (direct/imported); legacy kuwo/netease/chart = removed builtin
  final bool explicit;
  final List<MusicLyricLine> lyrics;

  String get sourceTrackId {
    final i = id.indexOf(':');
    return i >= 0 ? id.substring(i + 1) : id;
  }

  MusicTrack copyWith({
    String? streamUrl,
    String? artworkUrl,
    String? sourcePluginName,
    String? source,
    List<MusicLyricLine>? lyrics,
    String? codec,
    String? bitrateLabel,
  }) => MusicTrack(
    id: id,
    title: title,
    artist: artist,
    album: album,
    durationSeconds: durationSeconds,
    paletteStart: paletteStart,
    paletteEnd: paletteEnd,
    accentHex: accentHex,
    artworkUrl: artworkUrl ?? this.artworkUrl,
    streamUrl: streamUrl ?? this.streamUrl,
    isrc: isrc,
    codec: codec ?? this.codec,
    sampleRate: sampleRate,
    bitDepth: bitDepth,
    bitrateLabel: bitrateLabel ?? this.bitrateLabel,
    sourcePluginName: sourcePluginName ?? this.sourcePluginName,
    source: source ?? this.source,
    explicit: explicit,
    lyrics: lyrics ?? this.lyrics,
  );

  bool get isLossless =>
      codec.toUpperCase() == 'FLAC' || codec.toUpperCase() == 'ALAC';

  String get qualityBadge {
    if (isLossless && sampleRate >= 88200) return 'MAX · $bitDepth-bit';
    if (isLossless) return 'FLAC · ${bitDepth}bit';
    return bitrateLabel;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    'album': album,
    'durationSeconds': durationSeconds,
    'paletteStart': paletteStart,
    'paletteEnd': paletteEnd,
    'accentHex': accentHex,
    'artworkUrl': artworkUrl,
    'streamUrl': streamUrl,
    'isrc': isrc,
    'codec': codec,
    'sampleRate': sampleRate,
    'bitDepth': bitDepth,
    'bitrateLabel': bitrateLabel,
    'sourcePluginName': sourcePluginName,
    'source': source,
    'explicit': explicit,
  };

  factory MusicTrack.fromJson(Map<String, dynamic> json) => MusicTrack(
    id: json['id']?.toString() ?? '',
    title: json['title']?.toString() ?? '未知曲目',
    artist: json['artist']?.toString() ?? '未知艺人',
    album: json['album']?.toString() ?? '',
    durationSeconds: (json['durationSeconds'] as num?)?.toInt() ?? 210,
    paletteStart: (json['paletteStart'] as num?)?.toInt() ?? 0xFF1F2937,
    paletteEnd: (json['paletteEnd'] as num?)?.toInt() ?? 0xFF0F172A,
    accentHex: (json['accentHex'] as num?)?.toInt() ?? 0xFFFA243C,
    artworkUrl: json['artworkUrl']?.toString(),
    streamUrl: json['streamUrl']?.toString(),
    isrc: json['isrc']?.toString(),
    codec: json['codec']?.toString() ?? 'MP3',
    sampleRate: (json['sampleRate'] as num?)?.toInt() ?? 44100,
    bitDepth: (json['bitDepth'] as num?)?.toInt() ?? 16,
    bitrateLabel: json['bitrateLabel']?.toString() ?? '320kbps',
    sourcePluginName: json['sourcePluginName']?.toString() ?? '导入歌单',
    source: json['source']?.toString() ?? '',
    explicit: json['explicit'] as bool? ?? false,
  );
}

class MusicPlaylist {
  const MusicPlaylist({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.creator,
    required this.paletteStart,
    required this.paletteEnd,
    required this.tracks,
    this.originPlatform,
    this.importedAt,
  });

  final String id;
  final String title;
  final String subtitle;
  final String creator;
  final int paletteStart;
  final int paletteEnd;
  final List<MusicTrack> tracks;
  final PlaylistImportPlatform? originPlatform;
  final DateTime? importedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'subtitle': subtitle,
    'creator': creator,
    'paletteStart': paletteStart,
    'paletteEnd': paletteEnd,
    'tracks': tracks.map((t) => t.toJson()).toList(),
    'originPlatform': originPlatform?.name,
    'importedAt': importedAt?.toIso8601String(),
  };

  factory MusicPlaylist.fromJson(Map<String, dynamic> json) => MusicPlaylist(
    id: json['id']?.toString() ?? '',
    title: json['title']?.toString() ?? '我的歌单',
    subtitle: json['subtitle']?.toString() ?? '',
    creator: json['creator']?.toString() ?? 'OmniVerse',
    paletteStart: (json['paletteStart'] as num?)?.toInt() ?? 0xFF1D4ED8,
    paletteEnd: (json['paletteEnd'] as num?)?.toInt() ?? 0xFF0F172A,
    tracks:
        (json['tracks'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map(MusicTrack.fromJson)
            .toList() ??
        const [],
    originPlatform: json['originPlatform'] == null
        ? null
        : PlaylistImportPlatform.values.firstWhere(
            (e) => e.name == json['originPlatform'],
            orElse: () => PlaylistImportPlatform.fileText,
          ),
    importedAt: json['importedAt'] == null
        ? null
        : DateTime.tryParse(json['importedAt'].toString()),
  );
}

class ImportedTrackCandidate {
  const ImportedTrackCandidate({
    required this.rawTitle,
    required this.rawArtist,
    this.album = '',
    this.isrc,
    this.matchedTrack,
    this.confidence = 0.0,
    this.selected = true,
  });

  final String rawTitle;
  final String rawArtist;
  final String album;
  final String? isrc;
  final MusicTrack? matchedTrack;
  final double confidence;
  final bool selected;

  ImportedTrackCandidate copyWith({
    MusicTrack? matchedTrack,
    double? confidence,
    bool? selected,
  }) => ImportedTrackCandidate(
    rawTitle: rawTitle,
    rawArtist: rawArtist,
    album: album,
    isrc: isrc,
    matchedTrack: matchedTrack ?? this.matchedTrack,
    confidence: confidence ?? this.confidence,
    selected: selected ?? this.selected,
  );
}

// ============================================================================
// Novel & Legado Book Source Models
// ============================================================================

class LegadoBookSource {
  const LegadoBookSource({
    required this.bookSourceName,
    required this.bookSourceUrl,
    this.bookSourceGroup = '综合',
    this.bookSourceType = 0, // 0: text, 1: audio
    this.enabled = true,
    this.searchUrl = '',
    this.header = '',
    this.ruleSearch = const {},
    this.ruleBookInfo = const {},
    this.ruleToc = const {},
    this.ruleContent = const {},
    this.lastCheckMs,
    this.rawJson = '',
  });

  final String bookSourceName;
  final String bookSourceUrl;
  final String bookSourceGroup;
  final int bookSourceType;
  final bool enabled;
  final String searchUrl;
  final String header;
  final Map<String, dynamic> ruleSearch;
  final Map<String, dynamic> ruleBookInfo;
  final Map<String, dynamic> ruleToc;
  final Map<String, dynamic> ruleContent;
  final int? lastCheckMs;
  final String rawJson;

  LegadoBookSource copyWith({bool? enabled, int? lastCheckMs}) =>
      LegadoBookSource(
        bookSourceName: bookSourceName,
        bookSourceUrl: bookSourceUrl,
        bookSourceGroup: bookSourceGroup,
        bookSourceType: bookSourceType,
        enabled: enabled ?? this.enabled,
        searchUrl: searchUrl,
        header: header,
        ruleSearch: ruleSearch,
        ruleBookInfo: ruleBookInfo,
        ruleToc: ruleToc,
        ruleContent: ruleContent,
        lastCheckMs: lastCheckMs ?? this.lastCheckMs,
        rawJson: rawJson,
      );

  Map<String, dynamic> toJson() => {
    'bookSourceName': bookSourceName,
    'bookSourceUrl': bookSourceUrl,
    'bookSourceGroup': bookSourceGroup,
    'bookSourceType': bookSourceType,
    'enabled': enabled,
    'searchUrl': searchUrl,
    'header': header,
    'ruleSearch': ruleSearch,
    'ruleBookInfo': ruleBookInfo,
    'ruleToc': ruleToc,
    'ruleContent': ruleContent,
    'lastCheckMs': lastCheckMs,
  };

  factory LegadoBookSource.fromJson(Map<String, dynamic> json) =>
      LegadoBookSource(
        bookSourceName:
            json['bookSourceName']?.toString() ??
            json['name']?.toString() ??
            '未命名书源',
        bookSourceUrl:
            json['bookSourceUrl']?.toString() ??
            json['url']?.toString() ??
            '',
        bookSourceGroup:
            json['bookSourceGroup']?.toString() ?? '综合',
        bookSourceType: (json['bookSourceType'] as num?)?.toInt() ?? 0,
        enabled: json['enabled'] as bool? ?? true,
        searchUrl: json['searchUrl']?.toString() ?? '',
        header: json['header']?.toString() ?? '',
        ruleSearch:
            (json['ruleSearch'] as Map?)?.cast<String, dynamic>() ?? const {},
        ruleBookInfo:
            (json['ruleBookInfo'] as Map?)?.cast<String, dynamic>() ?? const {},
        ruleToc:
            (json['ruleToc'] as Map?)?.cast<String, dynamic>() ?? const {},
    ruleContent:
            (json['ruleContent'] as Map?)?.cast<String, dynamic>() ?? const {},
        lastCheckMs: (json['lastCheckMs'] as num?)?.toInt(),
        rawJson: jsonEncode(json),
      );
}

class BookChapter {
  const BookChapter({
    required this.index,
    required this.title,
    required this.content,
    this.url,
  });

  final int index;
  final String title;
  final String content;
  final String? url;

  BookChapter copyWith({String? content, String? title}) => BookChapter(
    index: index,
    title: title ?? this.title,
    content: content ?? this.content,
    url: url,
  );

  Map<String, dynamic> toJson() => {
    'index': index,
    'title': title,
    'content': content,
    'url': url,
  };

  factory BookChapter.fromJson(Map<String, dynamic> json) => BookChapter(
    index: (json['index'] as num?)?.toInt() ?? 0,
    title: json['title']?.toString() ?? '',
    content: json['content']?.toString() ?? '',
    url: json['url']?.toString(),
  );
}

class BookItem {
  const BookItem({
    required this.id,
    required this.title,
    required this.author,
    required this.category,
    required this.intro,
    required this.sourceName,
    required this.paletteStart,
    required this.paletteEnd,
    required this.chapters,
    this.currentChapterIndex = 0,
    this.currentCharOffset = 0,
    this.wordCountLabel = '',
    this.status = '连载中',
    this.bookUrl,
    this.coverUrl,
    this.isFavorite = true,
    this.shelfGroup = defaultShelfGroup,
  });

  static const String defaultShelfGroup = '未分组';

  final String id;
  final String title;
  final String author;
  final String category;
  final String intro;
  final String sourceName;
  final int paletteStart;
  final int paletteEnd;
  final List<BookChapter> chapters;
  final int currentChapterIndex;
  final int currentCharOffset;
  final String wordCountLabel;
  final String status;
  final String? bookUrl;
  final String? coverUrl;
  final bool isFavorite;

  /// User shelf group (书架分组); '未分组' until moved.
  final String shelfGroup;

  double get readProgress =>
      chapters.isEmpty ? 0 : (currentChapterIndex + 1) / chapters.length;

  BookItem copyWith({
    int? currentChapterIndex,
    int? currentCharOffset,
    List<BookChapter>? chapters,
    bool? isFavorite,
    String? intro,
    String? coverUrl,
    String? status,
    String? wordCountLabel,
    String? shelfGroup,
  }) => BookItem(
    id: id,
    title: title,
    author: author,
    category: category,
    intro: intro ?? this.intro,
    sourceName: sourceName,
    paletteStart: paletteStart,
    paletteEnd: paletteEnd,
    chapters: chapters ?? this.chapters,
    currentChapterIndex: currentChapterIndex ?? this.currentChapterIndex,
    currentCharOffset: currentCharOffset ?? this.currentCharOffset,
    wordCountLabel: wordCountLabel ?? this.wordCountLabel,
    status: status ?? this.status,
    bookUrl: bookUrl,
    coverUrl: coverUrl ?? this.coverUrl,
    isFavorite: isFavorite ?? this.isFavorite,
    shelfGroup: shelfGroup ?? this.shelfGroup,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'author': author,
    'category': category,
    'intro': intro,
    'sourceName': sourceName,
    'paletteStart': paletteStart,
    'paletteEnd': paletteEnd,
    'chapters': chapters.map((c) => c.toJson()).toList(),
    'currentChapterIndex': currentChapterIndex,
    'currentCharOffset': currentCharOffset,
    'wordCountLabel': wordCountLabel,
    'status': status,
    'bookUrl': bookUrl,
    'coverUrl': coverUrl,
    'isFavorite': isFavorite,
    'shelfGroup': shelfGroup,
  };

  factory BookItem.fromJson(Map<String, dynamic> json) => BookItem(
    id: json['id']?.toString() ?? '',
    title: json['title']?.toString() ?? '未命名',
    author: json['author']?.toString() ?? '未知作者',
    category: json['category']?.toString() ?? '',
    intro: json['intro']?.toString() ?? '',
    sourceName: json['sourceName']?.toString() ?? '',
    paletteStart: (json['paletteStart'] as num?)?.toInt() ?? 0xFF334155,
    paletteEnd: (json['paletteEnd'] as num?)?.toInt() ?? 0xFF0F172A,
    chapters:
        (json['chapters'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map(BookChapter.fromJson)
            .toList() ??
        const [],
    currentChapterIndex: (json['currentChapterIndex'] as num?)?.toInt() ?? 0,
    currentCharOffset: (json['currentCharOffset'] as num?)?.toInt() ?? 0,
    wordCountLabel: json['wordCountLabel']?.toString() ?? '',
    status: json['status']?.toString() ?? '',
    bookUrl: json['bookUrl']?.toString(),
    coverUrl: json['coverUrl']?.toString(),
    isFavorite: json['isFavorite'] as bool? ?? true,
    shelfGroup: (json['shelfGroup']?.toString().trim().isNotEmpty ?? false)
        ? json['shelfGroup'].toString().trim()
        : defaultShelfGroup,
  );
}

class TtsConfig {
  const TtsConfig({
    this.rate = 0.52,
    this.pitch = 1.0,
    this.volume = 1.0,
    this.voiceName = '系统默认中文声线',
    this.language = 'zh-CN',
    this.autoNextChapter = true,
    this.useRemoteEdgeTts = false,
    this.remoteEndpoint = '',
    this.remoteApiKey = '',
  });

  final double rate;
  final double pitch;
  final double volume;
  final String voiceName;
  final String language;
  final bool autoNextChapter;
  final bool useRemoteEdgeTts;
  final String remoteEndpoint;
  final String remoteApiKey;

  TtsConfig copyWith({
    double? rate,
    double? pitch,
    double? volume,
    String? voiceName,
    String? language,
    bool? autoNextChapter,
    bool? useRemoteEdgeTts,
    String? remoteEndpoint,
    String? remoteApiKey,
  }) => TtsConfig(
    rate: rate ?? this.rate,
    pitch: pitch ?? this.pitch,
    volume: volume ?? this.volume,
    voiceName: voiceName ?? this.voiceName,
    language: language ?? this.language,
    autoNextChapter: autoNextChapter ?? this.autoNextChapter,
    useRemoteEdgeTts: useRemoteEdgeTts ?? this.useRemoteEdgeTts,
    remoteEndpoint: remoteEndpoint ?? this.remoteEndpoint,
    remoteApiKey: remoteApiKey ?? this.remoteApiKey,
  );
}

// ============================================================================
// IPTV & EPG Models
// ============================================================================

class IptvPlaylistSource {
  const IptvPlaylistSource({
    required this.id,
    required this.name,
    required this.url,
    this.type = 'm3u', // m3u | xtream
    this.epgUrl = '',
    this.username = '',
    this.password = '',
    this.enabled = true,
    this.channelCount = 0,
  });

  final String id;
  final String name;
  final String url;
  final String type;
  final String epgUrl;
  final String username;
  final String password;
  final bool enabled;
  final int channelCount;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'type': type,
    'epgUrl': epgUrl,
    'username': username,
    'password': password,
    'enabled': enabled,
    'channelCount': channelCount,
  };

  factory IptvPlaylistSource.fromJson(Map<String, dynamic> json) =>
      IptvPlaylistSource(
        id: json['id']?.toString() ?? 'iptv_${json['name']}',
        name: json['name']?.toString() ?? 'IPTV 订阅',
        url: json['url']?.toString() ?? '',
        type: json['type']?.toString() ?? 'm3u',
        epgUrl: json['epgUrl']?.toString() ?? '',
        username: json['username']?.toString() ?? '',
        password: json['password']?.toString() ?? '',
        enabled: json['enabled'] as bool? ?? true,
        channelCount: (json['channelCount'] as num?)?.toInt() ?? 0,
      );
}

class EpgProgram {
  const EpgProgram({
    required this.title,
    required this.start,
    required this.end,
    this.description = '',
  });

  final String title;
  final DateTime start;
  final DateTime end;
  final String description;

  double progressAt(DateTime now) {
    final total = end.difference(start).inSeconds;
    if (total <= 0) return 0;
    final elapsed = now.difference(start).inSeconds;
    return (elapsed / total).clamp(0.0, 1.0);
  }
}

class IptvChannel {
  const IptvChannel({
    required this.id,
    required this.name,
    required this.group,
    required this.streamUrl,
    this.tvgId = '',
    this.logoUrl,
    this.resolution = '',
    this.fps = '',
    this.latencyMs = 0,
    this.paletteStart = 0xFF1E293B,
    this.paletteEnd = 0xFF0F172A,
    this.accentHex = 0xFF38BDF8,
    this.isFavorite = false,
    this.userAgent,
    this.referrer,
    this.epg = const [],
    this.sourceId = '',
    this.catchupSource = '',
    this.catchupDays = 0,
  });

  final String id;
  final String name;
  final String group;
  final String streamUrl;
  final String tvgId;
  final String? logoUrl;
  final String resolution;
  final String fps;
  final int latencyMs;
  final int paletteStart;
  final int paletteEnd;
  final int accentHex;
  final bool isFavorite;
  final String? userAgent;
  final String? referrer;
  final List<EpgProgram> epg;
  final String sourceId;

  /// Catchup/timeshift template from the M3U `catchup-source`
  /// attribute (placeholders {utc}/{start}/{end}/{duration}...), or
  /// 'xtream' when the Xtream server flags tv_archive for this
  /// channel. Empty = the source does not support 回看, and the UI
  /// must not offer it.
  final String catchupSource;

  /// How many days back catchup reaches (M3U catchup-days /
  /// Xtream tv_archive_duration); 0 = unknown.
  final int catchupDays;

  bool get supportsCatchup => catchupSource.isNotEmpty;

  EpgProgram? currentProgram(DateTime now) {
    for (final p in epg) {
      if (!now.isBefore(p.start) && now.isBefore(p.end)) return p;
    }
    return epg.isNotEmpty ? epg.first : null;
  }

  EpgProgram? nextProgram(DateTime now) {
    for (final p in epg) {
      if (p.start.isAfter(now)) return p;
    }
    return epg.length > 1 ? epg[1] : null;
  }

  IptvChannel copyWith({
    bool? isFavorite,
    int? latencyMs,
    List<EpgProgram>? epg,
    String? sourceId,
    String? catchupSource,
    int? catchupDays,
  }) => IptvChannel(
    id: id,
    name: name,
    group: group,
    streamUrl: streamUrl,
    tvgId: tvgId,
    logoUrl: logoUrl,
    resolution: resolution,
    fps: fps,
    latencyMs: latencyMs ?? this.latencyMs,
    paletteStart: paletteStart,
    paletteEnd: paletteEnd,
    accentHex: accentHex,
    isFavorite: isFavorite ?? this.isFavorite,
    userAgent: userAgent,
    referrer: referrer,
    epg: epg ?? this.epg,
    sourceId: sourceId ?? this.sourceId,
    catchupSource: catchupSource ?? this.catchupSource,
    catchupDays: catchupDays ?? this.catchupDays,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'group': group,
    'streamUrl': streamUrl,
    'tvgId': tvgId,
    'logoUrl': logoUrl,
    'resolution': resolution,
    'fps': fps,
    'latencyMs': latencyMs,
    'paletteStart': paletteStart,
    'paletteEnd': paletteEnd,
    'accentHex': accentHex,
    'isFavorite': isFavorite,
    'userAgent': userAgent,
    'referrer': referrer,
    'sourceId': sourceId,
    'catchupSource': catchupSource,
    'catchupDays': catchupDays,
    'epg': epg
        .map(
          (e) => {
            'title': e.title,
            'start': e.start.toIso8601String(),
            'end': e.end.toIso8601String(),
            'description': e.description,
          },
        )
        .toList(),
  };

  factory IptvChannel.fromJson(Map<String, dynamic> json) => IptvChannel(
    id: json['id']?.toString() ?? '',
    name: json['name']?.toString() ?? '未命名频道',
    group: json['group']?.toString() ?? '综合频道',
    streamUrl: json['streamUrl']?.toString() ?? '',
    tvgId: json['tvgId']?.toString() ?? '',
    logoUrl: json['logoUrl']?.toString(),
    resolution: json['resolution']?.toString() ?? '',
    fps: json['fps']?.toString() ?? '',
    latencyMs: (json['latencyMs'] as num?)?.toInt() ?? 0,
    paletteStart: (json['paletteStart'] as num?)?.toInt() ?? 0xFF1E293B,
    paletteEnd: (json['paletteEnd'] as num?)?.toInt() ?? 0xFF0F172A,
    accentHex: (json['accentHex'] as num?)?.toInt() ?? 0xFF38BDF8,
    isFavorite: json['isFavorite'] as bool? ?? false,
    userAgent: json['userAgent']?.toString(),
    referrer: json['referrer']?.toString(),
    sourceId: json['sourceId']?.toString() ?? '',
    catchupSource: json['catchupSource']?.toString() ?? '',
    catchupDays: (json['catchupDays'] as num?)?.toInt() ?? 0,
    epg:
        (json['epg'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .map(
              (e) => EpgProgram(
                title: e['title']?.toString() ?? '',
                start: DateTime.tryParse(e['start']?.toString() ?? '') ??
                    DateTime.fromMillisecondsSinceEpoch(0),
                end: DateTime.tryParse(e['end']?.toString() ?? '') ??
                    DateTime.fromMillisecondsSinceEpoch(0),
                description: e['description']?.toString() ?? '',
              ),
            )
            .toList() ??
        const [],
  );
}

// ============================================================================
// Bonus / Cross-Media Models
// ============================================================================

class HistoryItem {
  const HistoryItem({
    required this.id,
    required this.section,
    required this.title,
    required this.subtitle,
    required this.progress,
    required this.paletteStart,
    required this.paletteEnd,
    required this.updatedAt,
  });

  final String id;
  final AppSection section;
  final String title;
  final String subtitle;
  final double progress;
  final int paletteStart;
  final int paletteEnd;
  final DateTime updatedAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'section': section.name,
    'title': title,
    'subtitle': subtitle,
    'progress': progress,
    'paletteStart': paletteStart,
    'paletteEnd': paletteEnd,
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory HistoryItem.fromJson(Map<String, dynamic> json) => HistoryItem(
    id: json['id']?.toString() ?? '',
    section: AppSection.values.firstWhere(
      (e) => e.name == json['section'],
      orElse: () => AppSection.hub,
    ),
    title: json['title']?.toString() ?? '',
    subtitle: json['subtitle']?.toString() ?? '',
    progress: (json['progress'] as num?)?.toDouble() ?? 0,
    paletteStart: (json['paletteStart'] as num?)?.toInt() ?? 0xFF1F2937,
    paletteEnd: (json['paletteEnd'] as num?)?.toInt() ?? 0xFF0F172A,
    updatedAt:
        DateTime.tryParse(json['updatedAt']?.toString() ?? '') ?? DateTime.now(),
  );
}


// ---- TVBox compatibility models ----

class TvboxSite {
  const TvboxSite({
    required this.key,
    required this.name,
    required this.type,
    required this.api,
    this.searchable = true,
    this.quickSearch = false,
    this.playUrl = '',
    this.ext = '',
    this.baseUrl = '',
  });
  final String key;
  final String name;
  final int type;
  final String api;
  final bool searchable;
  final bool quickSearch;
  final String playUrl;

  /// T4 (type 4) extension payload, sent Base64-encoded as `ext=`.
  /// For type 3 JS sites this is the drpy rule (URL / inline text / params).
  final String ext;

  /// Config URL the site came from; relative api/ext (./FTY/drpy2.min.js)
  /// resolve against it.
  final String baseUrl;

  TvboxSite copyWith({String? baseUrl}) => TvboxSite(
    key: key,
    name: name,
    type: type,
    api: api,
    searchable: searchable,
    quickSearch: quickSearch,
    playUrl: playUrl,
    ext: ext,
    baseUrl: baseUrl ?? this.baseUrl,
  );

  /// type 3 drpy JS spider: api points at a .js engine (drpy2.min.js)
  /// or at the rule file itself. Runs in the JavaScriptCore sandbox.
  bool get isJsSpider {
    if (type != 3) return false;
    final a = api.toLowerCase().split('?').first;
    return a.endsWith('.js');
  }

  bool get isPythonSpider =>
      type == 3 && api.toLowerCase().split('?').first.endsWith('.py');

  /// type 0 = XML CMS, 1/4 = JSON CMS, type 3 JS = drpy sandbox.
  /// Python/JAR spiders have no iOS runtime and stay unsupported.
  bool get supported => type == 0 || type == 1 || type == 4 || isJsSpider;

  String get supportLabel {
    if (isJsSpider) return 'JS 站点（drpy）';
    if (supported) return type == 4 ? 'T4 采集站' : '采集站';
    if (isPythonSpider) return 'Python 站点 iOS 不支持';
    return 'JAR 爬虫 iOS 不支持';
  }

  Map<String, dynamic> toJson() => {
        'key': key,
        'name': name,
        'type': type,
        'api': api,
        'searchable': searchable ? 1 : 0,
        'quickSearch': quickSearch ? 1 : 0,
        'playUrl': playUrl,
        'ext': ext,
        'baseUrl': baseUrl,
      };
  factory TvboxSite.fromJson(Map<String, dynamic> j) => TvboxSite(
        key: '${j['key'] ?? ''}',
        name: '${j['name'] ?? j['key'] ?? ''}',
        type: int.tryParse('${j['type'] ?? 0}') ?? 0,
        api: normalizeUrl('${j['api'] ?? ''}'),
        searchable: '${j['searchable'] ?? 1}' != '0',
        quickSearch: '${j['quickSearch'] ?? 0}' == '1',
        playUrl: normalizeUrl('${j['playUrl'] ?? j['playurl'] ?? ''}'),
        ext: j['ext'] is String
            ? j['ext'] as String
            : (j['ext'] == null ? '' : jsonEncode(j['ext'])),
        baseUrl: normalizeUrl('${j['baseUrl'] ?? ''}'),
      );
}

class TvboxParse {
  const TvboxParse({required this.name, required this.type, required this.url});
  final String name;
  final int type;
  final String url;
  bool get supported => type == 1;
  Map<String, dynamic> toJson() => {'name': name, 'type': type, 'url': url};
  factory TvboxParse.fromJson(Map<String, dynamic> j) => TvboxParse(
        name: '${j['name'] ?? ''}',
        type: int.tryParse('${j['type'] ?? 0}') ?? 0,
        url: normalizeUrl('${j['url'] ?? ''}'),
      );
}

class TvboxLive {
  const TvboxLive({required this.name, required this.url, this.type = 0});
  final String name;
  final String url;
  final int type;
  Map<String, dynamic> toJson() => {'name': name, 'url': url, 'type': type};
  factory TvboxLive.fromJson(Map<String, dynamic> j) => TvboxLive(
        name: '${j['name'] ?? ''}',
        url: normalizeUrl('${j['url'] ?? ''}'),
        type: int.tryParse('${j['type'] ?? 0}') ?? 0,
      );
}

class TvboxConfig {
  const TvboxConfig({
    required this.id,
    required this.name,
    this.url = '',
    this.sites = const [],
    this.parses = const [],
    this.lives = const [],
    this.flags = const [],
    this.skippedEntries = 0,
  });
  final String id;
  final String name;
  final String url;
  final List<TvboxSite> sites;
  final List<TvboxParse> parses;
  final List<TvboxLive> lives;
  final List<String> flags;

  /// Entries skipped during import because they were malformed;
  /// one bad site must not abort the whole config.
  final int skippedEntries;

  TvboxConfig copyWith({String? name, String? url}) => TvboxConfig(
        id: id,
        name: name ?? this.name,
        url: url ?? this.url,
        sites: sites,
        parses: parses,
        lives: lives,
        flags: flags,
        skippedEntries: skippedEntries,
      );

  int get supportedSites => sites.where((s) => s.supported).length;
  int get jsSites => sites.where((s) => s.isJsSpider).length;
  int get cmsSites =>
      sites.where((s) => s.type == 0 || s.type == 1 || s.type == 4).length;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'url': url,
        'sites': sites.map((e) => e.toJson()).toList(),
        'parses': parses.map((e) => e.toJson()).toList(),
        'lives': lives.map((e) => e.toJson()).toList(),
        'flags': flags,
        'skippedEntries': skippedEntries,
      };
  factory TvboxConfig.fromJson(Map<String, dynamic> j) => TvboxConfig(
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? 'TVBox 配置'}',
        url: normalizeUrl('${j['url'] ?? ''}'),
        sites: ((j['sites'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => TvboxSite.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        parses: ((j['parses'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => TvboxParse.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        lives: ((j['lives'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => TvboxLive.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        flags: ((j['flags'] as List?) ?? const []).map((e) => '$e').toList(),
        skippedEntries: (j['skippedEntries'] as num?)?.toInt() ?? 0,
      );
}

class TvboxCategory {
  const TvboxCategory({required this.id, required this.name});
  final String id;
  final String name;
}

class TvboxEpisode {
  const TvboxEpisode({required this.name, required this.url});
  final String name;
  final String url;
  bool get isDirect =>
      url.startsWith('http') &&
      (url.contains('.m3u8') || url.contains('.mp4') || url.contains('.flv'));
}

class TvboxPlayGroup {
  const TvboxPlayGroup({required this.from, required this.episodes});
  final String from;
  final List<TvboxEpisode> episodes;
}

class TvboxVod {
  const TvboxVod({
    required this.id,
    required this.name,
    this.pic = '',
    this.remarks = '',
    this.year = '',
    this.area = '',
    this.actor = '',
    this.director = '',
    this.content = '',
    this.typeName = '',
    this.siteKey = '',
    this.siteName = '',
    this.playGroups = const [],
  });
  final String id;
  final String name;
  final String pic;
  final String remarks;
  final String year;
  final String area;
  final String actor;
  final String director;
  final String content;
  final String typeName;
  final String siteKey;
  final String siteName;
  final List<TvboxPlayGroup> playGroups;
}
