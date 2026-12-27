import '../models/media_models.dart';

/// Open-source build ships with NO builtin sources: no Stremio addons,
/// no music plugins. Everything is added by the user (paste a manifest /
/// plugin link). The only defaults are the two key-based subtitle
/// library shells (Assrt / SubDL), which stay disabled until the user
/// fills in their own API key.
class AppDefaults {
  static List<StremioAddon> defaultStremioAddons() => [];

  static List<SubtitleProvider> defaultSubtitleProviders() => List.of(const [
    SubtitleProvider(
      id: 'assrt',
      name: 'Assrt 射手网',
      type: 'assrt',
      endpoint: 'https://api.assrt.net/v1/sub/search',
      description: '中文字幕聚合库，填写你自己的 Assrt Token 后启用',
      languages: ['简体中文', '繁体中文', '中英双语'],
      enabled: false,
      requiresKey: true,
      priority: 1,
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
      priority: 2,
    ),
  ]);

  static List<MusicPlugin> defaultMusicPlugins() => [];
}
