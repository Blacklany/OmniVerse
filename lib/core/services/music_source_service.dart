import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/media_models.dart';

/// Builtin Kuwo + Netease music sources.
/// Logic ported verbatim from the user's verified iMusic implementations
/// (kuwo.js / netease.js): Kuwo search via search.kuwo.cn, stream via
/// nmobi (params verbatim) with bitrate degrade then wapi playUrl;
/// Netease search via cloudsearch/pc, stream via GDStudio then the
/// official outer-url redirect as last resort.
/// User-selectable audio quality. Auto tries highest first and degrades
/// tier by tier; the label shown is always the tier actually obtained.
enum MusicQuality {
  auto('auto', '自动'),
  flac('flac', '无损 FLAC'),
  k320('320k', '320k'),
  k192('192k', '192k'),
  k128('128k', '128k');

  const MusicQuality(this.id, this.label);
  final String id;
  final String label;

  static MusicQuality fromId(String? id) => MusicQuality.values.firstWhere(
    (q) => q.id == id,
    orElse: () => MusicQuality.auto,
  );

  /// Tiers to try, highest first, starting at the selected tier
  /// (auto/flac start at lossless).
  List<MusicQuality> get degradeChain => switch (this) {
    MusicQuality.auto || MusicQuality.flac => const [
      MusicQuality.flac,
      MusicQuality.k320,
      MusicQuality.k192,
      MusicQuality.k128,
    ],
    MusicQuality.k320 => const [
      MusicQuality.k320,
      MusicQuality.k192,
      MusicQuality.k128,
    ],
    MusicQuality.k192 => const [MusicQuality.k192, MusicQuality.k128],
    MusicQuality.k128 => const [MusicQuality.k128],
  };
}

/// A resolved stream URL with the quality actually obtained.
class ResolvedAudio {
  const ResolvedAudio({
    required this.url,
    required this.qualityLabel,
    required this.format,
    required this.degraded,
  });
  final String url;

  /// Honest label, e.g. '无损 FLAC', '320kbps', '酷我直链'.
  final String qualityLabel;

  /// File extension of the actual audio: mp3 / flac / m4a ...
  final String format;

  /// True when a lower tier than requested had to be used.
  final bool degraded;
}

String audioFormatFromUrl(String url, {String fallback = 'mp3'}) {
  final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  for (final ext in const ['flac', 'mp3', 'm4a', 'aac', 'ogg', 'wav', 'ape']) {
    if (path.endsWith('.$ext')) return ext;
  }
  return fallback;
}


/// One row of a music chart. Netease entries carry their track id and
/// play directly; Apple/QQ/Kugou entries are matched by title+artist
/// against Kuwo/Netease before playing.
class ChartEntry {
  const ChartEntry({
    required this.rank,
    required this.title,
    required this.artist,
    this.artworkUrl,
    this.neteaseId,
    this.durationSeconds = 0,
  });
  final int rank;
  final String title;
  final String artist;
  final String? artworkUrl;
  final String? neteaseId;
  final int durationSeconds;

  /// Queue entry for whole-chart playback: Netease entries play
  /// directly; others are placeholders matched to Kuwo/Netease when
  /// their turn comes, so auto-next walks the whole chart.
  MusicTrack toQueueTrack() => neteaseId != null
      ? toNeteaseTrack()
      : MusicTrack(
          id: 'chart:$rank:$title:$artist',
          title: title,
          artist: artist,
          album: '',
          durationSeconds: durationSeconds,
          paletteStart: 0xFF1E293B,
          paletteEnd: 0xFF09090B,
          artworkUrl: artworkUrl,
          codec: 'MP3',
          sampleRate: 44100,
          bitDepth: 16,
          bitrateLabel: '',
          sourcePluginName: '排行榜',
          source: 'chart',
        );

  MusicTrack toNeteaseTrack() => MusicTrack(
    id: 'netease:$neteaseId',
    title: title,
    artist: artist,
    album: '',
    durationSeconds: durationSeconds,
    paletteStart: 0xFF7F1D1D,
    paletteEnd: 0xFF0F172A,
    accentHex: 0xFFC20C0C,
    artworkUrl: artworkUrl,
    codec: 'MP3',
    sampleRate: 44100,
    bitDepth: 16,
    bitrateLabel: '',
    sourcePluginName: '网易云',
    source: 'netease',
  );
}


/// Netease picUrl comes back as plain http on *.music.126.net and the
/// full-size original (100+ KB each). Other charts are https, so on
/// device only Netease covers failed/never finished. Force https and
/// ask the CDN for a 200px thumbnail.
/// Cover fallback when the API response carries no picUrl (seen on
/// some network paths): the Meting mirror redirects type=pic to the
/// real 126.net cover for the song id. Verified 200 image bytes.
String neteasePicFallbackUrl(String songId) =>
    'https://meting-api-ten.vercel.app/api?server=netease&type=pic&id=$songId';

String? normalizeNeteaseArtwork(String? raw) {
  var url = (raw ?? '').trim();
  if (url.isEmpty) return null;
  if (url.startsWith('http://')) url = 'https://${url.substring(7)}';
  if (url.contains('.music.126.net/') && !url.contains('?')) {
    url = '$url?param=200y200';
  }
  return url;
}

class MusicChart {
  MusicChart({
    required this.id,
    required this.name,
    required this.entries,
    DateTime? fetchedAt,
  }) : fetchedAt = fetchedAt ?? DateTime.now();
  final String id;
  final String name;
  final List<ChartEntry> entries;

  /// When this chart was fetched, shown next to the chart title so a
  /// stale in-memory chart is visible as such.
  final DateTime fetchedAt;
}

class BuiltinMusicService {
  BuiltinMusicService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const Duration _timeout = Duration(seconds: 10);
  static const String _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36';
  static const Map<String, String> kuwoHeaders = {
    'User-Agent': _ua,
    'Referer': 'https://www.kuwo.cn/',
  };
  static const Map<String, String> neteaseHeaders = {
    'User-Agent': _ua,
    'Referer': 'https://music.163.com/',
  };

  // ---------------------------------------------------------------- Kuwo
  static String cleanRid(Object? raw) {
    var s = (raw?.toString() ?? '').trim();
    s = s.replaceFirst(RegExp(r'^MUSIC_', caseSensitive: false), '');
    s = s.replaceFirst(RegExp(r'^music[-_]', caseSensitive: false), '');
    return s.replaceAll(RegExp(r'\D'), '');
  }

  /// img1.kwcdn.kuwo.cn has no TLS: the 500 cover path must stay http://.
  static String kuwoAlbumPic(Map<String, dynamic> it) {
    final raw =
        (it['web_albumpic_short'] ?? it['PICPATH'] ?? it['hts_MVPIC'] ?? '')
            .toString();
    if (raw.isEmpty) return '';
    final low = raw.toLowerCase();
    if (low.startsWith('http://') || low.startsWith('https://')) return raw;
    final tail = raw.replaceFirst(RegExp(r'^\d+/'), '');
    if (tail.isEmpty) return '';
    if (tail.startsWith('wmvpic/')) return 'https://img1.kuwo.cn/$tail';
    return 'http://img1.kwcdn.kuwo.cn/star/albumcover/500/$tail';
  }

  static List<MusicTrack> parseKuwoSearch(Map<String, dynamic> json) {
    final list = (json['abslist'] as List?) ?? const [];
    final tracks = <MusicTrack>[];
    for (final entry in list.whereType<Map>()) {
      final it = entry.cast<String, dynamic>();
      final rid = cleanRid(it['MUSICRID'] ?? it['DC_TARGETID'] ?? it['musicrid']);
      final title = (it['NAME'] ?? it['SONGNAME'] ?? '').toString().trim();
      if (rid.isEmpty || title.isEmpty) continue;
      final pic = kuwoAlbumPic(it);
      tracks.add(
        MusicTrack(
          id: 'kuwo:$rid',
          title: title,
          artist: (it['ARTIST'] ?? '').toString().trim(),
          album: (it['ALBUM'] ?? '').toString().trim(),
          durationSeconds: int.tryParse('${it['DURATION'] ?? 0}') ?? 0,
          paletteStart: 0xFF7C2D12,
          paletteEnd: 0xFF0F172A,
          accentHex: 0xFFF5C142,
          artworkUrl: pic.isEmpty ? null : pic,
          codec: 'MP3',
          sampleRate: 44100,
          bitDepth: 16,
          bitrateLabel: '320kbps',
          sourcePluginName: '酷我',
          source: 'kuwo',
        ),
      );
    }
    return tracks;
  }

  Future<List<MusicTrack>> searchKuwo(String keyword) async {
    final url =
        'https://search.kuwo.cn/r.s?client=kt&pn=0&rn=20&all=${Uri.encodeComponent(keyword)}&vipver=1&ft=music&encoding=utf8&rformat=json&mobi=1';
    final res = await _client
        .get(Uri.parse(url), headers: {...kuwoHeaders, 'Accept': 'application/json, text/plain, */*'})
        .timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception('酷我搜索失败：HTTP ${res.statusCode}');
    }
    final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    return parseKuwoSearch(json);
  }

  Future<String?> _kuwoNmobi(String rid, int bitrate, String format) async {
    // URL params verbatim from the verified implementation; do not tweak.
    final url =
        'https://nmobi.kuwo.cn/mobi.s?f=web&user=0&source=kwplayer_ar_4.4.2.7_B_nuoweida_vh.apk&type=convert_url_with_sign&rid=$rid&bitrate=$bitrate&format=$format&vip=1';
    try {
      final res = await _client.get(Uri.parse(url), headers: kuwoHeaders).timeout(_timeout);
      if (res.statusCode != 200) return null;
      final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final data = json['data'];
      if (json['code'] == 200 && data is Map) {
        final u = data['url']?.toString() ?? '';
        if (u.isNotEmpty && u != 'None') return u;
      }
    } catch (_) {}
    return null;
  }

  Future<String?> _kuwoWapi(String rid) async {
    final url =
        'https://wapi.kuwo.cn/api/v1/www/music/playUrl?mid=$rid&type=music&httpsStatus=1&reqId=&plat=web_www&from=';
    try {
      final res = await _client.get(Uri.parse(url), headers: kuwoHeaders).timeout(_timeout);
      if (res.statusCode != 200) return null;
      final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final data = json['data'];
      if (json['code'] == 200 && data is Map) {
        final u = data['url']?.toString() ?? '';
        if (u.isNotEmpty) return u;
      }
    } catch (_) {}
    return null;
  }

  // Bitrate mapping verbatim from iMusic kuwo.js:
  // 128k->128, 192k->192, 320k->320, flac->2000 (format flac).
  static int kuwoBitrate(MusicQuality q) => switch (q) {
    MusicQuality.flac => 2000,
    MusicQuality.k320 => 320,
    MusicQuality.k192 => 192,
    MusicQuality.k128 => 128,
    MusicQuality.auto => 2000,
  };

  /// Tries the selected tier, degrading tier by tier, then wapi.
  Future<ResolvedAudio?> resolveKuwoQuality(
    String rid, {
    MusicQuality quality = MusicQuality.auto,
  }) async {
    final chain = quality.degradeChain;
    for (var i = 0; i < chain.length; i++) {
      final tier = chain[i];
      final format = tier == MusicQuality.flac ? 'flac' : 'mp3';
      final url = await _kuwoNmobi(rid, kuwoBitrate(tier), format);
      if (url != null) {
        final actualFormat = audioFormatFromUrl(url, fallback: format);
        return ResolvedAudio(
          url: url,
          qualityLabel: actualFormat == 'flac'
              ? '无损 FLAC'
              : tier == MusicQuality.flac
              ? '320kbps'
              : '${kuwoBitrate(tier)}kbps',
          format: actualFormat,
          degraded: i > 0 || (tier == MusicQuality.flac && actualFormat != 'flac'),
        );
      }
    }
    final wapi = await _kuwoWapi(rid);
    if (wapi != null) {
      return ResolvedAudio(
        url: wapi,
        qualityLabel: '酷我直链',
        format: audioFormatFromUrl(wapi),
        degraded: true,
      );
    }
    return null;
  }

  Future<String?> resolveKuwo(
    String rid, {
    MusicQuality quality = MusicQuality.k320,
  }) async =>
      (await resolveKuwoQuality(rid, quality: quality))?.url;

  Future<List<MusicLyricLine>> lyricsKuwo(String rid) async {
    final urls = [
      'https://kuwo.cn/openapi/v1/www/lyric/getlyric?musicId=$rid',
      'http://m.kuwo.cn/newh5/singles/songinfoandlrc?musicId=$rid',
      'https://m.kuwo.cn/newh5/singles/songinfoandlrc?musicId=$rid',
    ];
    for (final url in urls) {
      try {
        final res = await _client.get(Uri.parse(url), headers: kuwoHeaders).timeout(_timeout);
        if (res.statusCode != 200) continue;
        final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        final data = json['data'];
        final list = (data is Map ? data['lrclist'] as List? : null) ?? const [];
        final lines = <MusicLyricLine>[];
        for (final entry in list.whereType<Map>()) {
          final text = (entry['lineLyric'] ?? entry['line'] ?? '').toString().trim();
          if (text.isEmpty) continue;
          if (text.contains('纯音乐') ||
              text.contains('没有填词') ||
              text.contains('请欣赏') ||
              text.contains('此歌曲为')) {
            continue;
          }
          final t = double.tryParse('${entry['time'] ?? 0}') ?? 0;
          lines.add(
            MusicLyricLine(
              timestamp: Duration(milliseconds: (t * 1000).round()),
              text: text,
            ),
          );
        }
        if (lines.isNotEmpty) {
          lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
          return lines;
        }
      } catch (_) {}
    }
    return const [];
  }

  // ------------------------------------------------------------- Netease
  static List<MusicTrack> parseNeteaseSearch(Map<String, dynamic> json) {
    if (json['code'] != 200) return const [];
    final result = json['result'];
    final songs = (result is Map ? result['songs'] as List? : null) ?? const [];
    final tracks = <MusicTrack>[];
    for (final entry in songs.whereType<Map>()) {
      final it = entry.cast<String, dynamic>();
      final id = it['id']?.toString() ?? '';
      final title = (it['name'] ?? '').toString().trim();
      if (id.isEmpty || title.isEmpty) continue;
      final artists = ((it['ar'] as List?) ?? const [])
          .whereType<Map>()
          .map((a) => a['name']?.toString() ?? '')
          .where((s) => s.isNotEmpty)
          .join('/');
      final al = it['al'] is Map ? (it['al'] as Map).cast<String, dynamic>() : const <String, dynamic>{};
      final pic =
          normalizeNeteaseArtwork(al['picUrl']?.toString()) ??
          neteasePicFallbackUrl(id);
      tracks.add(
        MusicTrack(
          id: 'netease:$id',
          title: title,
          artist: artists,
          album: (al['name'] ?? '').toString(),
          durationSeconds: (((it['dt'] as num?) ?? 0) / 1000).round(),
          paletteStart: 0xFF7F1D1D,
          paletteEnd: 0xFF0F172A,
          accentHex: 0xFFC20C0C,
          artworkUrl: pic,
          codec: 'MP3',
          sampleRate: 44100,
          bitDepth: 16,
          bitrateLabel: '320kbps',
          sourcePluginName: '网易云',
          source: 'netease',
        ),
      );
    }
    return tracks;
  }

  Future<List<MusicTrack>> searchNetease(String keyword) async {
    final url =
        'https://music.163.com/api/cloudsearch/pc?s=${Uri.encodeComponent(keyword)}&type=1&offset=0&limit=20&total=true';
    final res = await _client.get(Uri.parse(url), headers: neteaseHeaders).timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception('网易云搜索失败：HTTP ${res.statusCode}');
    }
    final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    return parseNeteaseSearch(json);
  }

  // Bitrate mapping verbatim from iMusic netease.js:
  // 128k->128, 192k->320, 320k->320, flac->999.
  static int neteaseBr(MusicQuality q) => switch (q) {
    MusicQuality.flac => 999,
    MusicQuality.k320 => 320,
    MusicQuality.k192 => 320,
    MusicQuality.k128 => 128,
    MusicQuality.auto => 999,
  };

  /// GDStudio tier by tier (999 -> 320 -> 128); the response carries the
  /// actual bitrate (`br`), which is what gets labelled — never the
  /// requested tier. Official outer-url redirect as last resort.
  Future<ResolvedAudio> resolveNeteaseQuality(
    String id, {
    MusicQuality quality = MusicQuality.auto,
  }) async {
    final chain = quality.degradeChain;
    final triedBr = <int>{};
    for (var i = 0; i < chain.length; i++) {
      final br = neteaseBr(chain[i]);
      if (!triedBr.add(br)) continue;
      try {
        final url =
            'https://music-api.gdstudio.xyz/api.php?types=url&source=netease&id=$id&br=$br';
        final res = await _client
            .get(Uri.parse(url), headers: {'User-Agent': _ua})
            .timeout(_timeout);
        if (res.statusCode == 200) {
          final json = jsonDecode(utf8.decode(res.bodyBytes));
          if (json is Map && (json['url']?.toString().isNotEmpty ?? false)) {
            final audioUrl = json['url'].toString();
            final actualBr = int.tryParse('${json['br'] ?? ''}') ?? br;
            final format = audioFormatFromUrl(
              audioUrl,
              fallback: actualBr >= 900 ? 'flac' : 'mp3',
            );
            return ResolvedAudio(
              url: audioUrl,
              qualityLabel: actualBr >= 900
                  ? '无损 FLAC · ${actualBr}kbps'
                  : '${actualBr}kbps',
              format: format,
              degraded: i > 0,
            );
          }
        }
      } catch (_) {}
    }
    // GDStudio is down at times (521); Meting mirrors redirect to the
    // real 126.net audio and need no login. Probe before trusting.
    for (final mirror in const [
      'https://api.injahow.cn/meting/',
      'https://meting-api-ten.vercel.app/api',
    ]) {
      try {
        final probe = '$mirror?server=netease&type=url&id=$id';
        final res = await _client
            .get(Uri.parse(probe), headers: {'User-Agent': _ua})
            .timeout(_timeout);
        final type = res.headers['content-type'] ?? '';
        if (res.statusCode == 200 &&
            (type.contains('audio') || res.bodyBytes.length > 100000)) {
          return ResolvedAudio(
            url: probe,
            qualityLabel: '网易云直链（Meting）',
            format: 'mp3',
            degraded: true,
          );
        }
      } catch (_) {}
    }
    return ResolvedAudio(
      url: 'https://music.163.com/song/media/outer/url?id=$id.mp3',
      qualityLabel: '网易云外链',
      format: 'mp3',
      degraded: true,
    );
  }

  Future<String> resolveNetease(
    String id, {
    MusicQuality quality = MusicQuality.k320,
  }) async =>
      (await resolveNeteaseQuality(id, quality: quality)).url;

  Future<List<MusicLyricLine>> lyricsNetease(String id) async {
    try {
      final url = 'https://music.163.com/api/song/lyric?id=$id&lv=-1&kv=-1&tv=-1';
      final res = await _client.get(Uri.parse(url), headers: neteaseHeaders).timeout(_timeout);
      if (res.statusCode != 200) return const [];
      final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      if (json['code'] != 200) return const [];
      final lrc = (json['lrc'] is Map ? (json['lrc'] as Map)['lyric'] : null)?.toString() ?? '';
      final tlyric =
          (json['tlyric'] is Map ? (json['tlyric'] as Map)['lyric'] : null)?.toString() ?? '';
      final lines = parseLrc(lrc);
      if (tlyric.isEmpty) return lines;
      final trans = {
        for (final l in parseLrc(tlyric)) l.timestamp.inMilliseconds: l.text,
      };
      return lines
          .map(
            (l) => MusicLyricLine(
              timestamp: l.timestamp,
              text: l.text,
              translation: trans[l.timestamp.inMilliseconds],
            ),
          )
          .toList();
    } catch (_) {
      return const [];
    }
  }


  // -------------------------------------------------------------- Charts
  static List<ChartEntry> parseAppleChart(Map<String, dynamic> json) {
    final feed = json['feed'] as Map?;
    final results = (feed?['results'] as List?) ?? const [];
    final entries = <ChartEntry>[];
    for (final r in results.whereType<Map>()) {
      final title = (r['name'] ?? '').toString().trim();
      if (title.isEmpty) continue;
      entries.add(
        ChartEntry(
          rank: entries.length + 1,
          title: title,
          artist: (r['artistName'] ?? '').toString().trim(),
          artworkUrl: (r['artworkUrl100'] ?? '').toString().isEmpty
              ? null
              : r['artworkUrl100'].toString(),
        ),
      );
    }
    return entries;
  }

  /// Apple Music China most-played songs (official RSS, no key).
  Future<MusicChart> fetchAppleChart() async {
    final res = await _client
        .get(
          Uri.parse(
            'https://rss.marketingtools.apple.com/api/v2/cn/music/most-played/25/songs.json',
          ),
          headers: {'User-Agent': _ua},
        )
        .timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception('Apple Music 排行榜加载失败：HTTP ${res.statusCode}');
    }
    final entries = parseAppleChart(
      jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>,
    );
    if (entries.isEmpty) throw Exception('Apple Music 排行榜返回为空');
    return MusicChart(id: 'apple_cn', name: 'Apple Music 热门', entries: entries);
  }

  static List<ChartEntry> parseNeteaseChart(Map<String, dynamic> json) {
    final playlist = json['playlist'] as Map?;
    final tracks = (playlist?['tracks'] as List?) ?? const [];
    final entries = <ChartEntry>[];
    for (final t in tracks.whereType<Map>()) {
      final title = (t['name'] ?? '').toString().trim();
      final id = t['id']?.toString() ?? '';
      if (title.isEmpty || id.isEmpty) continue;
      final artists = ((t['ar'] as List?) ?? const [])
          .whereType<Map>()
          .map((a) => a['name']?.toString() ?? '')
          .where((s) => s.isNotEmpty)
          .join('/');
      final al = t['al'] is Map
          ? (t['al'] as Map).cast<String, dynamic>()
          : const <String, dynamic>{};
      final pic =
          normalizeNeteaseArtwork(al['picUrl']?.toString()) ??
          neteasePicFallbackUrl(id);
      entries.add(
        ChartEntry(
          rank: entries.length + 1,
          title: title,
          artist: artists,
          artworkUrl: pic,
          neteaseId: id,
          durationSeconds: (((t['dt'] as num?) ?? 0) / 1000).round(),
        ),
      );
    }
    return entries;
  }

  /// Netease official charts: 热歌榜 3778678, 飙升榜 19723756.
  Future<MusicChart> fetchNeteaseChart(String chartId, String name) async {
    final res = await _client
        .get(
          Uri.parse(
            'https://music.163.com/api/v3/playlist/detail?id=$chartId&n=50',
          ),
          headers: neteaseHeaders,
        )
        .timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception('网易云$name加载失败：HTTP ${res.statusCode}');
    }
    final entries = parseNeteaseChart(
      jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>,
    );
    if (entries.isEmpty) throw Exception('网易云$name返回为空');
    return MusicChart(
      id: 'netease_$chartId',
      name: '网易云$name',
      entries: entries.take(25).toList(),
    );
  }


  static List<ChartEntry> parseQqChart(Map<String, dynamic> json) {
    final songlist = (json['songlist'] as List?) ?? const [];
    final entries = <ChartEntry>[];
    for (final item in songlist.whereType<Map>()) {
      final data = item['data'] is Map
          ? (item['data'] as Map).cast<String, dynamic>()
          : const <String, dynamic>{};
      final title = (data['songname'] ?? '').toString().trim();
      if (title.isEmpty) continue;
      final artists = ((data['singer'] as List?) ?? const [])
          .whereType<Map>()
          .map((a) => a['name']?.toString() ?? '')
          .where((s) => s.isNotEmpty)
          .join('/');
      final albumMid = (data['albummid'] ?? '').toString();
      entries.add(
        ChartEntry(
          rank: entries.length + 1,
          title: title,
          artist: artists,
          artworkUrl: albumMid.isEmpty
              ? null
              : 'https://y.gtimg.cn/music/photo_new/T002R300x300M000$albumMid.jpg',
          durationSeconds: (data['interval'] as num?)?.round() ?? 0,
        ),
      );
    }
    return entries;
  }

  /// QQ Music 热歌榜 (topid=26). Chart data only — playback is matched
  /// against Kuwo/Netease, QQ's own streams are not used.
  Future<MusicChart> fetchQqChart() async {
    final res = await _client
        .get(
          Uri.parse(
            'https://c.y.qq.com/v8/fcg-bin/fcg_v8_toplist_cp.fcg'
            '?topid=26&format=json&inCharset=utf8&outCharset=utf-8'
            '&notice=0&platform=yqq.json&needNewCode=0',
          ),
          headers: {'User-Agent': _ua, 'Referer': 'https://y.qq.com/'},
        )
        .timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception('QQ音乐热歌榜加载失败：HTTP ${res.statusCode}');
    }
    final entries = parseQqChart(
      jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>,
    );
    if (entries.isEmpty) throw Exception('QQ音乐热歌榜返回为空');
    return MusicChart(
      id: 'qq_hot',
      name: 'QQ音乐热歌榜',
      entries: entries.take(25).toList(),
    );
  }

  static List<ChartEntry> parseKugouChart(Map<String, dynamic> json) {
    final data = json['data'] as Map?;
    final info = (data?['info'] as List?) ?? const [];
    final entries = <ChartEntry>[];
    for (final s in info.whereType<Map>()) {
      final title = (s['songname'] ?? '').toString().trim();
      if (title.isEmpty) continue;
      final artists = ((s['authors'] as List?) ?? const [])
          .whereType<Map>()
          .map((a) => a['author_name']?.toString() ?? '')
          .where((x) => x.isNotEmpty)
          .join('/');
      final trans = s['trans_param'] is Map
          ? (s['trans_param'] as Map).cast<String, dynamic>()
          : const <String, dynamic>{};
      final cover = (trans['union_cover'] ?? '')
          .toString()
          .replaceAll('{size}', '240')
          .replaceFirst('http://', 'https://');
      entries.add(
        ChartEntry(
          rank: entries.length + 1,
          title: title,
          artist: artists,
          artworkUrl: cover.isEmpty ? null : cover,
          durationSeconds: (s['duration'] as num?)?.round() ?? 0,
        ),
      );
    }
    return entries;
  }

  /// Kugou TOP500 (rankid=8888). Chart data only — playback is matched
  /// against Kuwo/Netease, Kugou's own streams are not used. The API
  /// wraps JSON in <!--KG_TAG_RES_START--> markers, stripped here.
  Future<MusicChart> fetchKugouChart() async {
    final res = await _client
        .get(
          Uri.parse(
            'http://mobilecdn.kugou.com/api/v3/rank/song'
            '?version=9108&ranktype=2&plat=0&pagesize=30&area_code=1'
            '&page=1&volid=8888&rankid=8888&with_res_tag=1',
          ),
          headers: {'User-Agent': _ua},
        )
        .timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception('酷狗 TOP500 加载失败：HTTP ${res.statusCode}');
    }
    final body = utf8
        .decode(res.bodyBytes)
        .replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '')
        .trim();
    final entries = parseKugouChart(
      jsonDecode(body) as Map<String, dynamic>,
    );
    if (entries.isEmpty) throw Exception('酷狗 TOP500 返回为空');
    return MusicChart(
      id: 'kugou_top500',
      name: '酷狗 TOP500',
      entries: entries.take(25).toList(),
    );
  }

  // -------------------------------------------------------------- Shared
  static List<MusicLyricLine> parseLrc(String raw) {
    final lines = <MusicLyricLine>[];
    final tag = RegExp(r'\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\]');
    for (final rawLine in raw.split('\n')) {
      final matches = tag.allMatches(rawLine).toList();
      if (matches.isEmpty) continue;
      final text = rawLine.replaceAll(tag, '').trim();
      if (text.isEmpty) continue;
      for (final m in matches) {
        final min = int.parse(m.group(1)!);
        final sec = int.parse(m.group(2)!);
        var ms = 0;
        final frac = m.group(3);
        if (frac != null) {
          ms = int.parse(frac.padRight(3, '0').substring(0, 3));
        }
        lines.add(
          MusicLyricLine(
            timestamp: Duration(minutes: min, seconds: sec, milliseconds: ms),
            text: text,
          ),
        );
      }
    }
    lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return lines;
  }

  static String normalizeName(String s) {
    var out = s.toLowerCase();
    out = out.replaceAll(RegExp(r'\(.*?\)|（.*?）|\[.*?\]'), '');
    out = out.replaceAll(RegExp(r'feat\.?.*$'), '');
    out = out.replaceAll(RegExp(r'[\s\-_·・,，.。!！?？:：;；/\\|"\x27’‘“”]'), '');
    return out;
  }

  /// Strict match for cross-source fallback: never just take result #1.
  static MusicTrack? strictMatch(
    List<MusicTrack> candidates,
    String title,
    String artist,
  ) {
    final nt = normalizeName(title);
    final na = normalizeName(artist);
    if (nt.isEmpty) return null;
    MusicTrack? containsMatch;
    for (final c in candidates) {
      final ct = normalizeName(c.title);
      final ca = normalizeName(c.artist);
      final artistOk =
          na.isEmpty ||
          ca.isEmpty ||
          ca.contains(na) ||
          na.contains(ca) ||
          na.split('/').any((a) => a.isNotEmpty && ca.contains(a));
      if (!artistOk) continue;
      if (ct == nt) return c;
      if (containsMatch == null && (ct.contains(nt) || nt.contains(ct))) {
        containsMatch = c;
      }
    }
    return containsMatch;
  }

  /// Merged search across enabled builtin sources, interleaved,
  /// each track labelled by source. Errors are collected, not hidden:
  /// throws only when every enabled source failed.
  Future<List<MusicTrack>> searchAll(
    String keyword, {
    required bool kuwoEnabled,
    required bool neteaseEnabled,
  }) async {
    final results = <String, List<MusicTrack>>{};
    final errors = <String>[];
    final futures = <Future<void>>[];
    if (kuwoEnabled) {
      futures.add(
        searchKuwo(keyword).then<void>((v) => results['kuwo'] = v).catchError((Object e) {
          errors.add('$e');
        }),
      );
    }
    if (neteaseEnabled) {
      futures.add(
        searchNetease(keyword).then<void>((v) => results['netease'] = v).catchError((Object e) {
          errors.add('$e');
        }),
      );
    }
    await Future.wait(futures);
    if (results.isEmpty && errors.isNotEmpty) {
      throw Exception(errors.join('；'));
    }
    final kuwo = results['kuwo'] ?? const <MusicTrack>[];
    final netease = results['netease'] ?? const <MusicTrack>[];
    final merged = <MusicTrack>[];
    final maxLen = kuwo.length > netease.length ? kuwo.length : netease.length;
    for (var i = 0; i < maxLen; i++) {
      if (i < kuwo.length) merged.add(kuwo[i]);
      if (i < netease.length) merged.add(netease[i]);
    }
    return merged;
  }
}
