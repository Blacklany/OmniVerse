import '../models/media_models.dart';

/// Real defaults only: official Stremio metadata/subtitle addons, optional
/// key-based subtitle APIs, builtin Kuwo/Netease music sources, EQ presets.
/// No sample/demo content anywhere.
class AppDefaults {
  static const String kuwoPluginId = 'builtin.kuwo';
  static const String neteasePluginId = 'builtin.netease';

  static List<StremioAddon> defaultStremioAddons() => const [
    StremioAddon(
      id: 'com.linvo.cinemeta',
      name: 'Cinemeta 官方元数据',
      version: '3.0.14',
      manifestUrl: 'https://v3-cinemeta.strem.io/manifest.json',
      description: 'Stremio 官方电影与剧集片库、海报、演职员与剧集目录（只提供元数据，不提供播放流）',
      resources: ['catalog', 'meta'],
      types: ['movie', 'series'],
      isOfficial: true,
    ),
    StremioAddon(
      id: 'org.stremio.opensubtitlesv3',
      name: 'OpenSubtitles v3',
      version: '1.0.0',
      manifestUrl: 'https://opensubtitles-v3.strem.io/manifest.json',
      description: '基于 Stremio 协议的多语言在线字幕源',
      resources: ['subtitles'],
      types: ['movie', 'series'],
      isOfficial: true,
    ),
    StremioAddon(
      id: 'com.stremio.torrentio.addon',
      name: 'Torrentio',
      version: '0.0.15',
      manifestUrl: 'https://torrentio.strem.fun/manifest.json',
      description: 'Torrentio 种子流插件。未配 debrid 时返回 infoHash 种子流（可复制 magnet）；在 torrentio.strem.fun/configure 配好 RealDebrid/TorBox 等后，把生成的 manifest 链接粘贴添加，带直链的流可直接播放。',
      resources: ['stream'],
      types: ['movie', 'series', 'anime'],
    ),
  ];

  static List<SubtitleProvider> defaultSubtitleProviders() => const [
    SubtitleProvider(
      id: 'opensubtitles_v3',
      name: 'OpenSubtitles v3 (Stremio)',
      type: 'stremio',
      endpoint: 'https://opensubtitles-v3.strem.io',
      description: '免 Key 直连，按 IMDb ID 匹配字幕，优先中文',
      languages: ['简体中文', '繁体中文', 'English'],
      priority: 1,
    ),
    SubtitleProvider(
      id: 'assrt',
      name: 'Assrt 射手网',
      type: 'assrt',
      endpoint: 'https://api.assrt.net/v1/sub/search',
      description: '中文字幕聚合库，填写你自己的 Assrt Token 后启用',
      languages: ['简体中文', '繁体中文', '中英双语'],
      enabled: false,
      requiresKey: true,
      priority: 2,
    ),
    SubtitleProvider(
      id: 'subdl',
      name: 'SubDL 字幕库',
      type: 'subdl',
      endpoint: 'https://api.subdl.com/api/v1/subtitles',
      description: '填写你自己的 SubDL API Key 后启用',
      languages: ['简体中文', '繁体中文', 'English'],
      enabled: false,
      requiresKey: true,
      priority: 3,
    ),
  ];

  static List<MusicPlugin> defaultMusicPlugins() => const [
    MusicPlugin(
      id: kuwoPluginId,
      name: '酷我音乐（内置）',
      version: '1.0',
      url: 'builtin://kuwo',
      format: MusicPluginFormat.builtin,
      description: '内置音源：酷我搜索、播放、歌词。可开关、可删除，删后可在插件页恢复默认音源。',
      resources: ['search', 'stream', 'lyrics'],
      isDefaultPlayback: true,
      isBuiltin: true,
      priority: 1,
    ),
    MusicPlugin(
      id: neteasePluginId,
      name: '网易云音乐（内置）',
      version: '1.0',
      url: 'builtin://netease',
      format: MusicPluginFormat.builtin,
      description: '内置音源：网易云搜索、播放、歌词，酷我无源时自动兜底。可开关、可删除，删后可恢复。',
      resources: ['search', 'stream', 'lyrics'],
      isBuiltin: true,
      priority: 2,
    ),
  ];

  static const List<EqPreset> eqPresets = [
    EqPreset('Hi-Fi 平坦', [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
    EqPreset('低音增强', [5.0, 4.2, 2.8, 1.0, 0.0, 0.0, 0.5, 1.0, 1.2, 0.5]),
    EqPreset('人声清澈', [-1.5, -1.0, 0.5, 2.5, 3.8, 3.5, 2.2, 1.0, 0.0, -0.5]),
    EqPreset('演唱会空间', [3.0, 2.0, 0.0, -1.0, -0.5, 1.0, 2.5, 3.5, 4.0, 3.2]),
    EqPreset('深夜舒缓', [-2.0, -1.0, 0.5, 1.2, 1.0, 0.5, -0.5, -1.5, -2.5, -3.0]),
  ];
}
