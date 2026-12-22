import '../models/media_models.dart';

class SeedData {
  // ---------------------------------------------------------------------------
  // 1. Default Stremio Addons
  // ---------------------------------------------------------------------------
  static List<StremioAddon> defaultStremioAddons() => const [
    StremioAddon(
      id: 'com.linvo.cinemeta',
      name: 'Cinemeta 官方元数据',
      version: '3.0.14',
      manifestUrl: 'https://v3-cinemeta.strem.io/manifest.json',
      description: 'Stremio 官方电影与剧集片库、海报、演职员与剧集目录',
      resources: ['catalog', 'meta'],
      types: ['movie', 'series'],
      isOfficial: true,
    ),
    StremioAddon(
      id: 'org.stremio.opensubtitlesv3',
      name: 'OpenSubtitles v3',
      version: '1.0.0',
      manifestUrl: 'https://opensubtitles-v3.strem.io/manifest.json',
      description: '基于 Stremio 协议的多语言在线字幕聚合源（支持简繁中文筛选）',
      resources: ['subtitles'],
      types: ['movie', 'series'],
      isOfficial: true,
    ),
    StremioAddon(
      id: 'com.omniverse.publicdomain',
      name: 'OmniVerse 开源影片源',
      version: '1.2.0',
      manifestUrl: 'https://demo.omniverse.local/stremio/manifest.json',
      description: '内置 Blender Foundation 开源科幻短片与 4K 测试流，开箱即播',
      resources: ['catalog', 'meta', 'stream', 'subtitles'],
      types: ['movie', 'series'],
      isOfficial: true,
    ),
  ];

  // ---------------------------------------------------------------------------
  // 2. Recommended Chinese-Priority Subtitle Libraries
  // ---------------------------------------------------------------------------
  static List<SubtitleProvider> defaultSubtitleProviders() => const [
    SubtitleProvider(
      id: 'opensubtitles_v3',
      name: 'OpenSubtitles v3 (Stremio)',
      type: 'stremio',
      endpoint: 'https://opensubtitles-v3.strem.io',
      description: '免 Key 直连，覆盖海量电影剧集，自动优先匹配 zho / chi / zh-CN',
      languages: ['简体中文', '繁体中文', 'English'],
      priority: 1,
    ),
    SubtitleProvider(
      id: 'assrt',
      name: 'Assrt 射手网(伪)',
      type: 'assrt',
      endpoint: 'https://api.assrt.net/v1/sub/search',
      description: '老牌中文字幕聚合库，剧集/美剧/电影双语字幕命中率极高（填写 Token 解锁直连）',
      languages: ['简体中文', '繁体中文', '中英双语'],
      requiresKey: true,
      priority: 2,
    ),
    SubtitleProvider(
      id: 'subdl',
      name: 'SubDL 全球字幕库',
      type: 'subdl',
      endpoint: 'https://api.subdl.com/api/v1/subtitles',
      description: '现代化高速字幕 API，更新快、支持 ZH/ZH-TW 精确筛选（可填免费 API Key）',
      languages: ['简体中文', '繁体中文', 'English'],
      requiresKey: true,
      priority: 3,
    ),
    SubtitleProvider(
      id: 'zimuku',
      name: 'Zimuku 字幕库',
      type: 'zimuku',
      endpoint: 'https://zimuku.org/search',
      description: '国内口碑字幕站，精校特效 ASS / 双语 SRT 字幕资源丰富',
      languages: ['简体中文', '繁体中文', '中英双语', '特效 ASS'],
      priority: 4,
    ),
    SubtitleProvider(
      id: 'subhd',
      name: 'SubHD 字幕',
      type: 'subhd',
      endpoint: 'https://subhd.tv/search',
      description: '院线新片、HDR / 蓝光压制版本匹配友好，支持快捷跳转搜索与导入',
      languages: ['简体中文', '中英双语'],
      priority: 5,
    ),
  ];

  // ---------------------------------------------------------------------------
  // 3. Curated Movies & Series Catalog (Netflix Style + playable CC streams)
  // ---------------------------------------------------------------------------
  static List<MediaTitle> defaultMediaCatalog() => const [
    MediaTitle(
      id: 'tt2285752',
      title: '钢铁之泪 · Tears of Steel',
      originalTitle: 'Tears of Steel',
      type: 'movie',
      year: 2012,
      rating: 8.6,
      durationLabel: '12 分钟 · 4K HDR',
      genres: ['科幻', '赛博朋克', '动作'],
      maturityRating: 'PG-13',
      tags: ['杜比视界', '5.1', '中英双语'],
      cast: ['Derek de Lint', 'Sergio Hasselbaink', 'Rogier Schippers'],
      director: 'Ian Hubert',
      description:
          '在未来阿姆斯特丹的霓虹废墟中，一群科学家与战士试图重演一段关键往事，用记忆阻止失控机械军队吞噬整座城市。',
      paletteStart: 0xFF1F2937,
      paletteEnd: 0xFF7F1D1D,
      accentHex: 0xFFE50914,
      progress: 0.34,
      topRank: 1,
      streams: [
        StremioStream(
          id: 'tos_4k',
          name: 'OmniVerse 直连 4K',
          title: 'Tears.of.Steel.2160p.WEB-DL.MP4 · 原生直链',
          url:
              'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/TearsOfSteel.mp4',
          quality: '4K',
          codec: 'H.264',
          audio: 'AAC 5.1',
          sizeLabel: '185 MB',
          addonName: 'OmniVerse 开源影片源',
          isHdr: true,
        ),
        StremioStream(
          id: 'tos_1080',
          name: 'HLS 极速线路',
          title: 'Tears.of.Steel.1080p.HLS · 自适应码率',
          url: 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8',
          quality: '1080p',
          codec: 'H.264',
          audio: 'AAC 2.0',
          sizeLabel: 'HLS',
          addonName: 'OmniVerse 开源影片源',
        ),
      ],
    ),
    MediaTitle(
      id: 'tt1727587',
      title: '辛特尔 · Sintel',
      originalTitle: 'Sintel',
      type: 'anime',
      year: 2010,
      rating: 9.1,
      durationLabel: '15 分钟 · 4K',
      genres: ['奇幻', '冒险', '动画'],
      maturityRating: 'PG',
      tags: ['精校中字', '杜比全景声', 'TOP 10'],
      cast: ['Halina Reijn', 'Thom Hoffman'],
      director: 'Colin Levy',
      description:
          '少女辛特尔孤身穿越冰原与荒漠，只为寻回与她相依为命的幼龙。当真相在火焰与雪峰之间揭开，命运已悄然反转。',
      paletteStart: 0xFF3B0764,
      paletteEnd: 0xFF9A3412,
      accentHex: 0xFFF97316,
      progress: 0.62,
      topRank: 2,
      streams: [
        StremioStream(
          id: 'sintel_mp4',
          name: 'OmniVerse 直连 1080P',
          title: 'Sintel.2010.1080p.Blender.MP4',
          url:
              'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/Sintel.mp4',
          quality: '1080p',
          codec: 'H.264',
          audio: 'AAC 5.1',
          sizeLabel: '128 MB',
          addonName: 'OmniVerse 开源影片源',
          isHdr: true,
        ),
      ],
    ),
    MediaTitle(
      id: 'tt1254207',
      title: '大雄兔 · Big Buck Bunny',
      originalTitle: 'Big Buck Bunny',
      type: 'movie',
      year: 2008,
      rating: 8.4,
      durationLabel: '10 分钟 · 4K 60fps',
      genres: ['喜剧', '动画', '家庭'],
      maturityRating: 'G',
      tags: ['HDR10', '60fps', '免插件直播'],
      cast: ['Blender Studio'],
      director: 'Sacha Goedegebure',
      description:
          '温柔却身手不凡的森林巨兔，决定用一场巧妙又爆笑的机关反击，教训三只欺负小动物的顽皮啮齿类恶霸。',
      paletteStart: 0xFF064E3B,
      paletteEnd: 0xFF1E3A8A,
      accentHex: 0xFF10B981,
      progress: 0.12,
      topRank: 3,
      streams: [
        StremioStream(
          id: 'bbb_mp4',
          name: 'OmniVerse 直连 1080P',
          title: 'Big.Buck.Bunny.1080p.60fps.MP4',
          url:
              'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4',
          quality: '1080p',
          codec: 'H.264',
          audio: 'AAC 2.0',
          sizeLabel: '158 MB',
          addonName: 'OmniVerse 开源影片源',
        ),
      ],
    ),
    MediaTitle(
      id: 'tt0807840',
      title: '大象之梦 · Elephants Dream',
      originalTitle: 'Elephants Dream',
      type: 'series',
      year: 2006,
      rating: 8.2,
      durationLabel: '第 1 季 · 4 集',
      genres: ['悬疑', '超现实', '科幻'],
      maturityRating: 'TV-14',
      tags: ['Stremio 剧集示例', '中英双语'],
      cast: ['Tygo Gernandt', 'Cas Jansen'],
      director: 'Bassam Kurdali',
      description:
          '在一座无穷无尽、随意识变形的机械迷宫里，年长的引导者与怀疑现实的学徒展开了关于真相与幻想的哲学博弈。',
      paletteStart: 0xFF1E1B4B,
      paletteEnd: 0xFF0F172A,
      accentHex: 0xFF6366F1,
      isSeries: true,
      topRank: 4,
      episodes: [
        StremioEpisode(
          id: 'tt0807840:1:1',
          season: 1,
          episode: 1,
          title: '第 1 集 · 齿轮觉醒',
          overview: '两人踏入沉睡百年的巨型机械内腔，信号开始扭曲。',
          durationMinutes: 11,
        ),
        StremioEpisode(
          id: 'tt0807840:1:2',
          season: 1,
          episode: 2,
          title: '第 2 集 · 虚构之门',
          overview: '墙壁化作流动的数据矩阵，过去的回声浮现。',
          durationMinutes: 12,
        ),
        StremioEpisode(
          id: 'tt0807840:1:3',
          season: 1,
          episode: 3,
          title: '第 3 集 · 回响走廊',
          overview: '面对彼此的投影，他们必须决定是否相信眼睛所见。',
          durationMinutes: 11,
        ),
        StremioEpisode(
          id: 'tt0807840:1:4',
          season: 1,
          episode: 4,
          title: '第 4 集 · 黎明出口',
          overview: '最后的开关被按下，机械世界迎来了第一次沉默。',
          durationMinutes: 14,
        ),
      ],
      streams: [
        StremioStream(
          id: 'ed_mp4',
          name: 'OmniVerse 直连 720P',
          title: 'Elephants.Dream.MP4 · 开源修复版',
          url:
              'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ElephantsDream.mp4',
          quality: '720p',
          codec: 'H.264',
          audio: 'AAC 2.0',
          sizeLabel: '92 MB',
          addonName: 'OmniVerse 开源影片源',
        ),
      ],
    ),
    MediaTitle(
      id: 'tt4283088',
      title: '星海漫游 · Cosmos Journey',
      originalTitle: 'Cosmos Laundromat',
      type: 'documentary',
      year: 2024,
      rating: 8.9,
      durationLabel: '52 分钟 · 4K HDR',
      genres: ['纪录', '宇宙', '科幻'],
      maturityRating: 'PG',
      tags: ['IMAX 增强', '精校双语'],
      cast: ['Deep Space Archive'],
      director: 'Mathieu Auvray',
      description:
          '从木星风暴到暗物质丝网，以电影级摄影与空间音频呈现深空探测器记录下的壮丽星际旅程。',
      paletteStart: 0xFF0C4A6E,
      paletteEnd: 0xFF020617,
      accentHex: 0xFF38BDF8,
      topRank: 5,
      streams: [
        StremioStream(
          id: 'cosmos_hls',
          name: 'HLS 自适应 4K',
          title: 'Mux.Adaptive.4K.m3u8 · 测试高码流',
          url: 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8',
          quality: '4K',
          codec: 'H.264',
          audio: 'AAC 5.1',
          sizeLabel: 'HLS',
          addonName: 'OmniVerse 开源影片源',
          isHdr: true,
        ),
      ],
    ),
    MediaTitle(
      id: 'tt0903747',
      title: '夜行疾驰 · Midnight Drive',
      originalTitle: 'Midnight Drive',
      type: 'movie',
      year: 2025,
      rating: 8.5,
      durationLabel: '1 小时 58 分',
      genres: ['动作', '犯罪', '惊悚'],
      maturityRating: 'R',
      tags: ['杜比视界', '中文精校'],
      cast: ['林川', 'Alex Mercer'],
      director: 'S. Chen',
      description:
          '暴雨夜的跨海高架上，一名沉默的车手接下了一笔看似简单的护送委托，却在 90 分钟内卷入横跨三城的局中局。',
      paletteStart: 0xFF450A0A,
      paletteEnd: 0xFF18181B,
      accentHex: 0xFFEF4444,
      topRank: 6,
      streams: [
        StremioStream(
          id: 'md_mp4',
          name: '高速直链 1080P',
          title: 'ForBiggerEscapes.1080p.MP4 · 预览片段',
          url:
              'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerEscapes.mp4',
          quality: '1080p',
          codec: 'H.264',
          audio: 'AAC 2.0',
          sizeLabel: 'Stream',
          addonName: 'OmniVerse 开源影片源',
        ),
      ],
    ),
  ];

  // Sample bilingual subtitle cues (always playable in the video player!)
  static List<SubtitleItem> defaultSubtitlesFor(String title) => [
    SubtitleItem(
      id: 'sub_zh_bi_1',
      title: '$title [精校中英双语 · ASS/SRT]',
      language: '中英双语',
      providerName: 'Assrt 射手网(伪)',
      format: 'srt',
      downloads: 18420,
      isBilingual: true,
      cues: const [
        SubtitleCue(
          start: Duration(seconds: 0),
          end: Duration(seconds: 5),
          text: '当霓虹点亮雨夜，所有的记忆都会重新苏醒。',
          secondaryText: 'When neon lights the rainy night, every memory awakens.',
        ),
        SubtitleCue(
          start: Duration(seconds: 5),
          end: Duration(seconds: 10),
          text: '我们不是来改变过去的，而是为了守住明天的方向。',
          secondaryText:
              'We are not here to rewrite the past, only to guard tomorrow.',
        ),
        SubtitleCue(
          start: Duration(seconds: 10),
          end: Duration(seconds: 16),
          text: 'OmniVerse 在线字幕引擎已就绪 — 可随时调节字号、偏移与双语。',
          secondaryText: 'Subtitle sync active — adjust size, delay or bilingual mode anytime.',
        ),
        SubtitleCue(
          start: Duration(seconds: 16),
          end: Duration(seconds: 24),
          text: '信号稳定，主控室准备切换至全景视窗。',
          secondaryText: 'Signal locked. Control room switching to panoramic view.',
        ),
        SubtitleCue(
          start: Duration(seconds: 24),
          end: Duration(seconds: 34),
          text: '无论距离多远，光影与声音总能抵达心底。',
          secondaryText: 'No matter how far, cinema and sound always reach home.',
        ),
      ],
    ),
    SubtitleItem(
      id: 'sub_zh_cn_2',
      title: '$title [简体中文精修版 · WebVTT]',
      language: '简体中文',
      providerName: 'OpenSubtitles v3 (Stremio)',
      format: 'vtt',
      downloads: 9321,
      cues: const [
        SubtitleCue(
          start: Duration(seconds: 0),
          end: Duration(seconds: 6),
          text: '星幕影院正在加载中文字幕轨道……',
        ),
        SubtitleCue(
          start: Duration(seconds: 6),
          end: Duration(seconds: 14),
          text: '已优先锁定简体中文时间轴，支持 ±0.5s 精准微调。',
        ),
      ],
    ),
    SubtitleItem(
      id: 'sub_zh_tw_3',
      title: '$title [繁體中文校對版 · SRT]',
      language: '繁体中文',
      providerName: 'Zimuku 字幕库',
      format: 'srt',
      downloads: 5412,
      cues: const [
        SubtitleCue(
          start: Duration(seconds: 0),
          end: Duration(seconds: 6),
          text: '繁體中文字幕已掛載，歡迎享受劇院級觀影體驗。',
        ),
      ],
    ),
  ];

  // ---------------------------------------------------------------------------
  // 4. Default Music Plugins (Eclipse + SpotiFLAC + 8SPINE compatible)
  // ---------------------------------------------------------------------------
  static List<MusicPlugin> defaultMusicPlugins() => const [
    MusicPlugin(
      id: 'com.eclipse.hifi.demo',
      name: 'Eclipse HiFi 无损源',
      version: '2.1.0',
      url: 'https://demo.omniverse.local/eclipse/manifest.json',
      format: MusicPluginFormat.eclipse,
      description: '完全遵循 Eclipse Addon HTTP 协议：支持 search / stream / album / artist / resolve-isrc / catalog / notices',
      resources: ['search', 'stream', 'catalog', 'isrc', 'resolve', 'settings', 'notifications'],
      isDefaultPlayback: true,
      healthy: true,
      latencyMs: 38,
      priority: 1,
      settingsSchema: [
        MusicPluginSetting(
          key: 'quality',
          label: '默认流媒体音质',
          type: 'select',
          defaultValue: 'max',
          help: '更高音质需要更大带宽，Wi-Fi 下推荐无损',
          options: [
            {'value': 'max', 'label': 'Hi-Res 无损 (24-bit/192kHz)'},
            {'value': 'flac', 'label': 'CD 无损 (FLAC 16-bit/44.1kHz)'},
            {'value': '320', 'label': '高品质 (AAC/MP3 320kbps)'},
          ],
        ),
        MusicPluginSetting(
          key: 'preferFlac',
          label: '优先直连 FLAC 引擎',
          type: 'toggle',
          defaultValue: true,
          help: '开启后优先请求 codec=flac / manifest=none 直链',
        ),
        MusicPluginSetting(
          key: 'region',
          label: '地区代码',
          type: 'text',
          defaultValue: 'CN',
        ),
      ],
      settingsValues: {'quality': 'max', 'preferFlac': true, 'region': 'CN'},
    ),
    MusicPlugin(
      id: 'org.spotiflac.ext.registry',
      name: 'SpotiFLAC 无损扩展库',
      version: '3.0.2',
      url: 'https://spotiflac.com/extension/registry.json',
      format: MusicPluginFormat.spotiflac,
      description: '兼容 .spotiflac-ext 扩展包清单、多节点健康探测与 24-bit FLAC 元数据/歌词桥接',
      resources: ['search', 'stream', 'lyrics', 'metadata', 'download'],
      healthy: true,
      latencyMs: 64,
      priority: 2,
    ),
    MusicPlugin(
      id: 'com.8spine.navidrome',
      name: '8SPINE · Navidrome 自建库',
      version: '1.4.4',
      url: 'https://music.example.local/rest',
      format: MusicPluginFormat.subsonic,
      description: '类似 8SPINE 统一连接 Plex / Jellyfin / Navidrome 个人无损曲库（示例占位）',
      resources: ['search', 'stream', 'catalog'],
      enabled: false,
      healthy: false,
      latencyMs: 0,
      priority: 3,
    ),
  ];

  // ---------------------------------------------------------------------------
  // 5. Curated Music Tracks & Playlists (with synced lyrics + FLAC badges)
  // ---------------------------------------------------------------------------
  static List<MusicTrack> defaultTracks() => const [
    MusicTrack(
      id: 'trk_1',
      title: '星海漫游 (Neon Drift)',
      artist: '林屿 · Linyu',
      album: '午夜电波 Vol.3',
      durationSeconds: 226,
      paletteStart: 0xFF0F766E,
      paletteEnd: 0xFF0F172A,
      accentHex: 0xFF1DB954,
      isrc: 'CNOMV2600101',
      codec: 'FLAC',
      sampleRate: 96000,
      bitDepth: 24,
      bitrateLabel: '24-bit / 96kHz FLAC',
      sourcePluginName: 'Eclipse HiFi 无损源',
      streamUrl:
          'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3',
      lyrics: [
        MusicLyricLine(
          timestamp: Duration(seconds: 0),
          text: '霓虹倒映在湿润的玻璃窗',
          translation: 'Neon reflects on the rain-kissed glass',
        ),
        MusicLyricLine(
          timestamp: Duration(seconds: 5),
          text: '城市把喧嚣调成了静音档',
          translation: 'The city turns its clamor down to silent mode',
        ),
        MusicLyricLine(
          timestamp: Duration(seconds: 10),
          text: '我戴上耳机穿越整片星海',
          translation: 'I put on my headphones and drift across the starlight',
        ),
        MusicLyricLine(
          timestamp: Duration(seconds: 16),
          text: '鼓点是心跳，旋律是回响',
          translation: 'The beat is a heartbeat, the melody an echo',
        ),
        MusicLyricLine(
          timestamp: Duration(seconds: 22),
          text: '在失重之前，把这一夜收藏',
          translation: 'Before gravity fades, keep this night forever',
        ),
      ],
    ),
    MusicTrack(
      id: 'trk_2',
      title: 'Velvet Horizon (空间音频)',
      artist: 'Aria Chen',
      album: 'Glass Reflections',
      durationSeconds: 248,
      paletteStart: 0xFF9F1239,
      paletteEnd: 0xFF1E1B4B,
      accentHex: 0xFFFA243C,
      isrc: 'USOMV2600202',
      codec: 'ALAC',
      sampleRate: 192000,
      bitDepth: 24,
      bitrateLabel: 'Dolby Atmos · ALAC',
      sourcePluginName: 'Eclipse HiFi 无损源',
      streamUrl:
          'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-2.mp3',
      lyrics: [
        MusicLyricLine(
          timestamp: Duration(seconds: 0),
          text: 'Silver clouds drift over midnight blue',
          translation: '银色云层掠过午夜蔚蓝',
        ),
        MusicLyricLine(
          timestamp: Duration(seconds: 6),
          text: 'Every frequency brings me back to you',
          translation: '每一段频响都将我带回你身边',
        ),
        MusicLyricLine(
          timestamp: Duration(seconds: 13),
          text: 'Stay in the warmth of analog light',
          translation: '停留在模拟信号般温暖的光晕里',
        ),
      ],
    ),
    MusicTrack(
      id: 'trk_3',
      title: '雨季来信 · Rainy Letter',
      artist: '周夏',
      album: '南风过境',
      durationSeconds: 204,
      paletteStart: 0xFF1E3A8A,
      paletteEnd: 0xFF0B1120,
      accentHex: 0xFF00FFFF,
      isrc: 'CNOMV2600303',
      codec: 'FLAC',
      sampleRate: 44100,
      bitDepth: 16,
      bitrateLabel: '16-bit / 44.1kHz FLAC',
      sourcePluginName: 'SpotiFLAC 无损扩展库',
      streamUrl:
          'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-3.mp3',
      lyrics: [
        MusicLyricLine(
          timestamp: Duration(seconds: 0),
          text: '屋檐的雨声敲出旧日节奏',
        ),
        MusicLyricLine(
          timestamp: Duration(seconds: 6),
          text: '那封没寄出的信还夹在书页中',
        ),
        MusicLyricLine(
          timestamp: Duration(seconds: 12),
          text: '风吹散了雾，也吹远了离愁',
        ),
      ],
    ),
    MusicTrack(
      id: 'trk_4',
      title: 'Obsidian Pulse',
      artist: 'Kaito Sato',
      album: 'Mono / Stereo',
      durationSeconds: 195,
      paletteStart: 0xFF111827,
      paletteEnd: 0xFF064E3B,
      accentHex: 0xFF00FFFF,
      isrc: 'JPOMV2600404',
      codec: 'FLAC',
      sampleRate: 96000,
      bitDepth: 24,
      bitrateLabel: 'MAX · 24-bit FLAC',
      sourcePluginName: 'SpotiFLAC 无损扩展库',
      explicit: true,
      streamUrl:
          'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-4.mp3',
    ),
    MusicTrack(
      id: 'trk_5',
      title: '晚霞与公路 (Golden Hour)',
      artist: 'The Paper Boats',
      album: '海岸线 109',
      durationSeconds: 263,
      paletteStart: 0xFF9A3412,
      paletteEnd: 0xFF31102F,
      accentHex: 0xFFF59E0B,
      isrc: 'TWOMV2600505',
      codec: 'AAC',
      sampleRate: 48000,
      bitDepth: 16,
      bitrateLabel: 'AAC 320kbps',
      sourcePluginName: 'Eclipse HiFi 无损源',
      streamUrl:
          'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-5.mp3',
    ),
    MusicTrack(
      id: 'trk_6',
      title: '云端唱片行',
      artist: '沈墨',
      album: '黑胶慢生活',
      durationSeconds: 232,
      paletteStart: 0xFF4C1D95,
      paletteEnd: 0xFF0F172A,
      accentHex: 0xFFA78BFA,
      isrc: 'CNOMV2600606',
      codec: 'FLAC',
      sampleRate: 88200,
      bitDepth: 24,
      bitrateLabel: 'Hi-Res · 24-bit',
      sourcePluginName: 'Eclipse HiFi 无损源',
      streamUrl:
          'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-6.mp3',
    ),
  ];

  static List<MusicPlaylist> defaultPlaylists() {
    final tracks = defaultTracks();
    return [
      MusicPlaylist(
        id: 'pl_daily',
        title: '深夜沉浸 Hi-Fi 精选',
        subtitle: '自动聚合 · 24-bit FLAC 优先',
        creator: 'OmniVerse 编辑部',
        paletteStart: 0xFF1DB954,
        paletteEnd: 0xFF0D2818,
        tracks: tracks,
        originPlatform: PlaylistImportPlatform.spotify,
        importedAt: DateTime(2026, 12, 20),
      ),
      MusicPlaylist(
        id: 'pl_apple',
        title: '空间音频与人声测试',
        subtitle: 'Apple Music 风格推荐',
        creator: 'Eclipse 精选',
        paletteStart: 0xFFFA243C,
        paletteEnd: 0xFF3F0D18,
        tracks: [tracks[1], tracks[0], tracks[5]],
        originPlatform: PlaylistImportPlatform.appleMusic,
        importedAt: DateTime(2026, 12, 18),
      ),
      MusicPlaylist(
        id: 'pl_tidal',
        title: '母带级发烧测试歌单',
        subtitle: 'MAX 192kHz · Tidal 风格',
        creator: 'SpotiFLAC 实验室',
        paletteStart: 0xFF0891B2,
        paletteEnd: 0xFF042F2E,
        tracks: [tracks[3], tracks[1], tracks[2], tracks[0]],
        originPlatform: PlaylistImportPlatform.tidal,
        importedAt: DateTime(2026, 12, 15),
      ),
      MusicPlaylist(
        id: 'pl_cn',
        title: '华语独立与公路民谣',
        subtitle: '已从网易云音乐跨平台导入',
        creator: '我的收藏',
        paletteStart: 0xFFC20C0C,
        paletteEnd: 0xFF1C1917,
        tracks: [tracks[4], tracks[2], tracks[5]],
        originPlatform: PlaylistImportPlatform.netease,
        importedAt: DateTime(2026, 12, 12),
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // 6. Default Legado 3.0 Compatible Book Sources & Books
  // ---------------------------------------------------------------------------
  static List<LegadoBookSource> defaultBookSources() => [
    LegadoBookSource(
      bookSourceName: '古腾堡中文公版书库 (Legado 示例)',
      bookSourceUrl: 'https://www.gutenberg.org',
      bookSourceGroup: '公版/文学',
      searchUrl: 'https://www.gutenberg.org/ebooks/search/?query={{key}}',
      ruleSearch: {
        'bookList': 'li.booklink',
        'name': 'span.title@text',
        'author': 'span.subtitle@text',
        'bookUrl': 'a.link@href',
      },
      ruleToc: {
        'chapterList': 'a[href*="chapter"]',
        'chapterName': 'text',
        'chapterUrl': 'href',
      },
      ruleContent: {
        'content': 'div.chapter@textNodes',
        'replaceRegex': r'##\s*广告.*##',
      },
      lastCheckMs: 185,
      rawJson: '',
    ),
    LegadoBookSource(
      bookSourceName: '星幕本地听书精选源',
      bookSourceUrl: 'local://omniverse-library',
      bookSourceGroup: '精选/内置',
      bookSourceType: 0,
      lastCheckMs: 12,
    ),
    LegadoBookSource(
      bookSourceName: '标准 Legado JSON 模板源（可改写）',
      bookSourceUrl: 'https://example-novel.invalid',
      bookSourceGroup: '自定义模板',
      searchUrl: 'https://example-novel.invalid/search?q={{key}}',
      ruleSearch: {
        'bookList': '.result-item',
        'name': '.book-title@text',
        'author': '.book-author@text',
        'bookUrl': 'a@href',
      },
      ruleToc: {
        'chapterList': '#list dd a',
        'chapterName': 'text',
        'chapterUrl': 'href',
      },
      ruleContent: {
        'content': '#content@html',
        'replaceRegex': r'##请记住本站域名.*##',
      },
      enabled: false,
      lastCheckMs: 0,
    ),
  ];

  static List<BookItem> defaultBooks() => const [
    BookItem(
      id: 'bk_1',
      title: '星海灯塔守望者',
      author: '陈远',
      category: '科幻',
      wordCountLabel: '64 万字',
      status: '已完结',
      sourceName: '星幕本地听书精选源',
      intro:
          '在银河悬臂最边缘的孤寂中继站，年轻的灯塔守望者接收到了来自三百年前失踪舰队的一段加密语音日志。',
      paletteStart: 0xFF1E3A8A,
      paletteEnd: 0xFF0F172A,
      currentChapterIndex: 0,
      chapters: [
        BookChapter(
          index: 0,
          title: '第一章 · 雾霭中的蓝灯',
          content: '''夜幕沿着星环缓缓坠落，第十七号灯塔的引力指针发出清脆的轻响。林深将温热的桂花茶放在控制台边，窗外是一望无际的暗蓝色星云，像是被风吹皱的丝绸。

过去三年里，这座位于航道尽头的中继站只有他和一台名叫“回声”的旧式维护终端。每天凌晨两点，他都会例行巡检信标频率，校准跃迁窗口，再把航行日志写进泛黄的电子手账。

就在指针刚刚越过零点十三分时，屏幕角落的琥珀色指示灯突然急促闪烁起来。那不是常规的货船应答信号，而是一段使用古老摩斯节奏包裹的音频碎片。

“这里是远望号，若有人听见，请不要关闭北向灯塔。”声音穿过厚重的宇宙静电，却异常清晰地落在了安静的舱室里。

林深屏住呼吸，指尖轻轻悬在重播键上方。根据星际档案馆的记录，远望号早在三百年前的暗潮风暴中便已彻底失联，再也没有传回过一个字节。''',
        ),
        BookChapter(
          index: 1,
          title: '第二章 · 三百年前的回声',
          content: '''“回声，把这段信号做三层降噪，然后比对历史航道图。”林深站起身，外套随微弱的重力摆动了一下。

全息星图在房间中央徐徐展开，无数细碎的航线交织成发光的蛛网。很快，一条几乎被人遗忘的暗红色虚线被标注出来，起点正是地球的近地轨道，而终点，竟然停在了第十七号灯塔的下方。

“经度误差小于零点零二秒。”回声的合成语音带着微微的沙哑，“而且，这段信号不是重播，它的时间戳是刚刚发出的。”

窗外的蓝灯稳稳亮着，穿透了跨越三个世纪的星尘。林深望着那道光柱，忽然意识到自己守护的也许从来不只是航道，而是某个人穿越时空也要完成的约定。''',
        ),
        BookChapter(
          index: 2,
          title: '第三章 · 越过静止之海',
          content: '''天亮之前，灯塔底层的气闸门发出一阵低沉的嗡鸣。林深换上巡航服，检查完氧气余量与便携频谱仪，沿着金属栈道向信标发射塔走去。

宇宙里的清晨没有日出，只有远方恒星从尘埃带背后缓缓升起，把金属护栏镀上一层温柔的银边。越靠近塔尖，耳机里的信号便越清晰，仿佛有一艘看不见的船正停泊在咫尺之外的时空褶皱中。

他轻轻按下共鸣开关，把远望号的频率与主信标同步。刹那间，整片星云像是被投入石子的湖面，荡开了一圈又一圈柔和的青色光波。''',
        ),
      ],
    ),
    BookItem(
      id: 'bk_2',
      title: '山城雨夜旧书店',
      author: '苏晚',
      category: '都市治愈',
      wordCountLabel: '38 万字',
      status: '连载中',
      sourceName: '星幕本地听书精选源',
      intro:
          '藏在老街石梯拐角的深夜书店，只在下雨天开门。每一位误入其中的旅人，都能翻到一本写着自己未来线索的旧书。',
      paletteStart: 0xFF78350F,
      paletteEnd: 0xFF292524,
      currentChapterIndex: 0,
      chapters: [
        BookChapter(
          index: 0,
          title: '第一章 · 屋檐与风铃',
          content: '''重庆的梅雨总是在傍晚六点准时落下来。石板路被洗得发亮，空气里混着栀子花与老木头的味道。

“晴耕雨读”书店的木门挂着一只铜风铃，只要推门的人心里藏着心事，它便会轻轻响三声。店主阿棠煮了一壶陈皮普洱，热气在暖黄的台灯下绕出优雅的弧线。

今晚第一个进门的客人穿着浅灰色风衣，伞尖还在滴水。他摘下眼镜擦了擦雾气，目光很快停在了靠窗那排没有书脊名字的旧册子上。

“这些书不标价格吗？”他问。

阿棠笑了笑，递过一只温热的瓷杯：“不卖，只借给刚好需要它的人。”''',
        ),
        BookChapter(
          index: 1,
          title: '第二章 · 纸页间的书签',
          content: '''书架最上层的蓝布精装本里，夹着一枚手绘的枫叶书签，背面写着一行隽秀的小字：“别怕走弯路，风景往往长在拐角处。”

男人读完那行字，微微愣住了。那是他辞职前在笔记本上写给自己的话，连标点符号都一模一样。雨声还在窗外淅淅沥沥地敲打着瓦片，可他紧绷了一整年的肩膀，却在这一刻慢慢松弛下来。''',
        ),
      ],
    ),
    BookItem(
      id: 'bk_3',
      title: '长安机械师手记',
      author: '顾行舟',
      category: '东方奇幻',
      wordCountLabel: '92 万字',
      status: '连载中',
      sourceName: '星幕本地听书精选源',
      intro:
          '盛唐机关术与飞舟云海并存的幻想世界，一位年轻工匠修复了沉睡千年的日晷罗盘，就此卷入长安城下秘密工坊的争锋。',
      paletteStart: 0xFF7F1D1D,
      paletteEnd: 0xFF1C1917,
      chapters: [
        BookChapter(
          index: 0,
          title: '第一章 · 西市铜匠铺',
          content: '''长街尽头的打铁声在夕阳下格外清脆。长安西市最不起眼的角落里，挂着一块被烟熏得发黑的招牌——“顾氏修器”。

十六岁的顾砚正俯身在油灯前，用细如发丝的镊子调整一枚拇指大小的黄铜齿轮。就在最后一颗发条咔哒归位时，桌上的日晷罗盘竟然自行悬空半寸，投射出了一幅流光溢彩的坊市微缩图。''',
        ),
      ],
    ),
  ];

  // ---------------------------------------------------------------------------
  // 7. Default IPTV Sources & Legal Sample Live Streams + EPG
  // ---------------------------------------------------------------------------
  static List<IptvPlaylistSource> defaultIptvSources() => const [
    IptvPlaylistSource(
      id: 'iptv_demo_builtin',
      name: 'OmniVerse 精选测试与公开直播',
      url: 'builtin://omniverse-iptv',
      type: 'm3u',
      epgUrl: 'builtin://xmltv-epg',
      channelCount: 8,
    ),
  ];

  static List<IptvChannel> defaultIptvChannels() {
    final now = DateTime.now();
    final base = DateTime(now.year, now.month, now.day, now.hour);

    List<EpgProgram> makeEpg(String a, String b, String c) => [
      EpgProgram(
        title: a,
        start: base.subtract(const Duration(minutes: 15)),
        end: base.add(const Duration(minutes: 45)),
        description: '正在直播 · 高清低延迟信号源',
      ),
      EpgProgram(
        title: b,
        start: base.add(const Duration(minutes: 45)),
        end: base.add(const Duration(minutes: 105)),
        description: '即将播出 · 支持预约提醒与回看标记',
      ),
      EpgProgram(
        title: c,
        start: base.add(const Duration(minutes: 105)),
        end: base.add(const Duration(minutes: 165)),
        description: '晚间精选档',
      ),
    ];

    return [
      IptvChannel(
        id: 'ch_4k_demo',
        name: '4K HDR 超清演示台',
        group: '4K测试',
        tvgId: '4k.demo',
        streamUrl: 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8',
        resolution: '4K',
        fps: '60fps',
        latencyMs: 32,
        paletteStart: 0xFF0284C7,
        paletteEnd: 0xFF0F172A,
        accentHex: 0xFF38BDF8,
        isFavorite: true,
        epg: makeEpg('Mux 4K 自适应测试流', '高动态范围色彩校验', '环绕声场试机时段'),
      ),
      IptvChannel(
        id: 'ch_news_intl',
        name: 'DW English 国际新闻',
        group: '新闻纪录',
        tvgId: 'dw.en',
        streamUrl:
            'https://dwamdstream102.akamaized.net/hls/live/2015525/dwstream102/index.m3u8',
        resolution: '1080P',
        fps: '50fps',
        latencyMs: 58,
        paletteStart: 0xFF1D4ED8,
        paletteEnd: 0xFF090D16,
        accentHex: 0xFF60A5FA,
        isFavorite: true,
        epg: makeEpg('Global News Live', 'Business & Tech Briefing', 'Documentary Hour'),
      ),
      IptvChannel(
        id: 'ch_cinema',
        name: '星幕经典影院频道',
        group: '影视频道',
        tvgId: 'omni.cinema',
        streamUrl:
            'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/TearsOfSteel.mp4',
        resolution: '1080P',
        fps: '24fps',
        latencyMs: 41,
        paletteStart: 0xFF991B1B,
        paletteEnd: 0xFF09090B,
        accentHex: 0xFFE50914,
        isFavorite: true,
        epg: makeEpg('科幻短片展映：钢铁之泪', '奇幻动画剧场：辛特尔', '午夜修复经典'),
      ),
      IptvChannel(
        id: 'ch_doc',
        name: '自然与宇宙探索台',
        group: '新闻纪录',
        tvgId: 'omni.nature',
        streamUrl:
            'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4',
        resolution: '1080P',
        fps: '50fps',
        latencyMs: 49,
        paletteStart: 0xFF065F46,
        paletteEnd: 0xFF052E16,
        accentHex: 0xFF10B981,
        epg: makeEpg('森林秘境纪录片', '深海奇观 4K', '星空观测站'),
      ),
      IptvChannel(
        id: 'ch_music_tv',
        name: 'LiveStage 音乐现场',
        group: '综合娱乐',
        tvgId: 'omni.music',
        streamUrl:
            'https://test-streams.mux.dev/pts_shift/master.m3u8',
        resolution: '1080P',
        fps: '60fps',
        latencyMs: 44,
        paletteStart: 0xFF6D28D9,
        paletteEnd: 0xFF0F172A,
        accentHex: 0xFFA78BFA,
        epg: makeEpg('全球不插电现场精选', '独立电子夜话', '黑胶电台直播'),
      ),
      IptvChannel(
        id: 'ch_sports',
        name: 'Peak Sports 极速体育',
        group: '体育赛事',
        tvgId: 'omni.sports',
        streamUrl:
            'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerEscapes.mp4',
        resolution: '1080P',
        fps: '60fps',
        latencyMs: 39,
        paletteStart: 0xFFEA580C,
        paletteEnd: 0xFF1C1917,
        accentHex: 0xFFFB923C,
        epg: makeEpg('极限运动集锦直播', '全球赛车焦点战', '体育新闻夜报'),
      ),
      IptvChannel(
        id: 'ch_anime',
        name: 'Anime Wave 动漫轮播',
        group: '综合娱乐',
        tvgId: 'omni.anime',
        streamUrl:
            'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/Sintel.mp4',
        resolution: '1080P',
        fps: '30fps',
        latencyMs: 51,
        paletteStart: 0xFFBE185D,
        paletteEnd: 0xFF1F1027,
        accentHex: 0xFFF472B6,
        epg: makeEpg('剧场版精选：辛特尔', '经典奇幻动画联播', '深夜新番导视'),
      ),
      IptvChannel(
        id: 'ch_intl_backup',
        name: 'Apple BipBop 测试源',
        group: '4K测试',
        tvgId: 'apple.bipbop',
        streamUrl:
            'https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8',
        resolution: '1080P',
        fps: '60fps',
        latencyMs: 28,
        paletteStart: 0xFF334155,
        paletteEnd: 0xFF020617,
        accentHex: 0xFF94A3B8,
        epg: makeEpg('fMP4 HLS 兼容性实时校验', '多音轨切换测试', '字幕轨道校验'),
      ),
    ];
  }

  // ---------------------------------------------------------------------------
  // 8. Equalizer Presets & Initial Download Queue
  // ---------------------------------------------------------------------------
  static const List<EqPreset> eqPresets = [
    EqPreset('Hi-Fi 平坦', [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
    EqPreset('低音增强', [5.0, 4.2, 2.8, 1.0, 0.0, 0.0, 0.5, 1.0, 1.2, 0.5]),
    EqPreset('人声清澈', [-1.5, -1.0, 0.5, 2.5, 3.8, 3.5, 2.2, 1.0, 0.0, -0.5]),
    EqPreset('演唱会空间', [3.0, 2.0, 0.0, -1.0, -0.5, 1.0, 2.5, 3.5, 4.0, 3.2]),
    EqPreset('深夜舒缓', [-2.0, -1.0, 0.5, 1.2, 1.0, 0.5, -0.5, -1.5, -2.5, -3.0]),
  ];

  static List<DownloadTask> defaultDownloads() => const [
    DownloadTask(
      id: 'dl_1',
      title: '星海漫游 (Neon Drift) - 林屿',
      category: '音乐',
      formatLabel: 'FLAC 24-bit',
      sizeLabel: '42.6 MB',
      progress: 1.0,
      status: 'completed',
    ),
    DownloadTask(
      id: 'dl_2',
      title: '钢铁之泪 [精校中英双语字幕]',
      category: '字幕',
      formatLabel: 'ASS / SRT',
      sizeLabel: '184 KB',
      progress: 1.0,
      status: 'completed',
    ),
    DownloadTask(
      id: 'dl_3',
      title: '星海灯塔守望者 (全 3 章缓存)',
      category: '小说',
      formatLabel: 'TXT / TTS',
      sizeLabel: '1.2 MB',
      progress: 0.72,
      status: 'downloading',
    ),
  ];

  static String get sampleLegadoJsonTemplate => '''[
  {
    "bookSourceName": "示例书源 · 笔趣风模板",
    "bookSourceUrl": "https://example-books.invalid",
    "bookSourceGroup": "自定义",
    "searchUrl": "https://example-books.invalid/search?keyword={{key}}",
    "ruleSearch": {
      "bookList": ".book-list .item",
      "name": ".title@text",
      "author": ".author@text",
      "bookUrl": "a@href"
    },
    "ruleToc": {
      "chapterList": "#chapter-list li a",
      "chapterName": "text",
      "chapterUrl": "href"
    },
    "ruleContent": {
      "content": "#article-content@html",
      "replaceRegex": "##广告.*##"
    }
  }
]''';
}
