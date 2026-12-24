import 'dart:convert';
import 'dart:io' show gzip;
import 'package:http/http.dart' as http;
import '../models/media_models.dart';

/// IPTV engine supporting M3U/M3U8 parsing, Xtream Codes API, and XMLTV EPG.
class IptvService {
  IptvService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const Duration _timeout = Duration(seconds: 20);
  static const Map<String,String> _headers={'User-Agent':'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15'};

  Future<List<IptvChannel>> fetchM3uPlaylist(String url) async {
    var u=url.trim(); if(!u.startsWith('http://')&&!u.startsWith('https://')) u='https://$u';
    final res = await _client.get(Uri.parse(u),headers:_headers).timeout(_timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}: 无法拉取 M3U 订阅');
    }
    return parseM3u(utf8.decode(res.bodyBytes, allowMalformed: true));
  }

  /// Fetches a playlist and also returns the XMLTV EPG URL declared in
  /// its #EXTM3U header (x-tvg-url / url-tvg), if any.
  Future<(List<IptvChannel>, String?)> fetchM3uWithEpg(String url) async {
    var u = url.trim();
    if (!u.startsWith('http://') && !u.startsWith('https://')) u = 'https://$u';
    final res = await _client.get(Uri.parse(u), headers: _headers).timeout(_timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}: 无法拉取 M3U 订阅');
    }
    final body = utf8.decode(res.bodyBytes, allowMalformed: true);
    return (parseM3u(body), epgUrlFromM3u(body));
  }

  /// Parses standard #EXTM3U / #EXTINF playlists with attributes.
  static List<IptvChannel> parseM3u(String content) {
    final lines = content.split(RegExp(r'\r?\n'));
    final channels = <IptvChannel>[];

    String? pendingName;
    String pendingGroup = '综合频道';
    String pendingTvgId = '';
    String? pendingLogo;
    String? pendingUa;
    String? pendingRef;
    String pendingCatchup = '';
    int pendingCatchupDays = 0;

    final attrRegex = RegExp(r'([\w-]+)="([^"]*)"');
    final palettePairs = const [
      (0xFF0284C7, 0xFF0F172A, 0xFF38BDF8),
      (0xFF1D4ED8, 0xFF090D16, 0xFF60A5FA),
      (0xFF991B1B, 0xFF09090B, 0xFFE50914),
      (0xFF065F46, 0xFF052E16, 0xFF10B981),
      (0xFF6D28D9, 0xFF0F172A, 0xFFA78BFA),
    ];

    for (final raw in lines) {
      final line = raw.trim();
      if (line.isEmpty) continue;

      if (line.startsWith('#EXTINF')) {
        final attrs = <String, String>{};
        for (final m in attrRegex.allMatches(line)) {
          attrs[m.group(1)!.toLowerCase()] = m.group(2)!;
        }
        final comma = _nameCommaIndex(line);
        pendingName = comma != -1
            ? line.substring(comma + 1).trim()
            : (attrs['tvg-name'] ?? '未命名频道');
        pendingGroup = attrs['group-title']?.trim().isNotEmpty == true
            ? attrs['group-title']!.trim()
            : '综合频道';
        pendingTvgId = attrs['tvg-id'] ?? '';
        pendingLogo = attrs['tvg-logo']?.trim().isNotEmpty == true
            ? attrs['tvg-logo']!.trim()
            : null;
        pendingUa = attrs['http-user-agent'];
        pendingRef = attrs['http-referrer'];
        // Catchup/timeshift: only when the source declares it.
        // catchup-source is a URL template; catchup="default" with
        // no template means the stream URL itself takes time params
        // (handled in catchupUrl). tvg-rec is the older spelling.
        final catchupType = (attrs['catchup'] ?? attrs['catchup-type'] ?? '')
            .toLowerCase();
        pendingCatchup = attrs['catchup-source']?.trim() ?? '';
        if (pendingCatchup.isEmpty &&
            (catchupType == 'default' || catchupType == 'shift' ||
                catchupType == 'flussonic' || catchupType == 'append')) {
          pendingCatchup = catchupType;
        }
        pendingCatchupDays =
            int.tryParse(attrs['catchup-days'] ?? attrs['tvg-rec'] ?? '') ?? 0;
      } else if (line.startsWith('#EXTVLCOPT:http-user-agent=')) {
        pendingUa = line.substring('#EXTVLCOPT:http-user-agent='.length).trim();
      } else if (line.startsWith('#EXTVLCOPT:http-referrer=')) {
        pendingRef = line.substring('#EXTVLCOPT:http-referrer='.length).trim();
      } else if (!line.startsWith('#') &&
          (line.startsWith('http://') ||
              line.startsWith('https://'))) {
        final p = palettePairs[channels.length % palettePairs.length];
        final displayName = pendingName ?? '频道 ${channels.length + 1}';
        channels.add(
          IptvChannel(
            id: 'm3u_${channels.length}_${displayName.hashCode}',
            name: displayName,
            group: pendingGroup,
            tvgId: pendingTvgId,
            logoUrl: pendingLogo,
            streamUrl: line,
            resolution: displayName.toUpperCase().contains('4K') ? '4K' : '',
            paletteStart: p.$1,
            paletteEnd: p.$2,
            accentHex: p.$3,
            userAgent: pendingUa,
            referrer: pendingRef,
            catchupSource: pendingCatchup,
            catchupDays: pendingCatchupDays,
          ),
        );
        pendingName = null;
        pendingGroup = '综合频道';
        pendingTvgId = '';
        pendingLogo = null;
        pendingUa = null;
        pendingRef = null;
        pendingCatchup = '';
        pendingCatchupDays = 0;
      }
    }
    return channels;
  }

  /// Loads live streams from an Xtream Codes compatible server.
  Future<List<IptvChannel>> fetchXtreamCodes({
    required String server,
    required String username,
    required String password,
  }) async {
    var base = server.trim().replaceAll(RegExp(r'/+$'), '');
    if (!base.startsWith('http://') && !base.startsWith('https://')) base = 'http://$base';
    final catUri = Uri.parse(
      '$base/player_api.php?username=${Uri.encodeComponent(username)}&password=${Uri.encodeComponent(password)}&action=get_live_categories',
    );
    final streamUri = Uri.parse(
      '$base/player_api.php?username=${Uri.encodeComponent(username)}&password=${Uri.encodeComponent(password)}&action=get_live_streams',
    );

    final catMap = <String, String>{};
    try {
      final catRes = await _client.get(catUri,headers:_headers).timeout(_timeout);
      if (catRes.statusCode == 200) {
        final cats = jsonDecode(utf8.decode(catRes.bodyBytes)) as List;
        for (final c in cats.whereType<Map>()) {
          catMap[c['category_id']?.toString() ?? ''] =
              c['category_name']?.toString() ?? '直播频道';
        }
      }
    } catch (_) {}

    final streamRes = await _client.get(streamUri,headers:_headers).timeout(_timeout);
    if (streamRes.statusCode != 200) {
      throw Exception('Xtream Codes 接口返回 HTTP ${streamRes.statusCode}，请检查服务器地址与账号密码');
    }
    final decoded = jsonDecode(utf8.decode(streamRes.bodyBytes));
    if (decoded is! List) {
      throw Exception('Xtream 登录失败：服务器未返回频道列表，请检查账号密码是否正确');
    }
    final list = decoded;
    if (list.isEmpty) {
      throw Exception('Xtream 登录成功但没有直播频道');
    }
    return list.whereType<Map>().map((s) {
      final streamId = s['stream_id']?.toString() ?? '';
      final catId = s['category_id']?.toString() ?? '';
      final archive = s['tv_archive']?.toString() == '1';
      return IptvChannel(
        id: 'xt_$streamId',
        name: s['name']?.toString() ?? '频道 $streamId',
        group: catMap[catId] ?? 'Xtream 直播',
        tvgId: s['epg_channel_id']?.toString() ?? '',
        logoUrl: s['stream_icon']?.toString(),
        streamUrl: '$base/live/${Uri.encodeComponent(username)}/${Uri.encodeComponent(password)}/$streamId.m3u8',
        catchupSource: archive ? 'xtream' : '',
        catchupDays: archive
            ? (int.tryParse(s['tv_archive_duration']?.toString() ?? '') ?? 0)
            : 0,
      );
    }).toList();
  }

  /// Real latency probe; -1 means unreachable (never fabricated).
  Future<int> pingChannel(IptvChannel channel) async {
    final sw = Stopwatch()..start();
    try {
      final headers = <String, String>{
        ..._headers,
        if (channel.userAgent != null) 'User-Agent': channel.userAgent!,
        if (channel.referrer != null) 'Referer': channel.referrer!,
      };
      // HEAD is unreliable on many IPTV servers; probe with a ranged GET.
      final res = await _client
          .get(
            Uri.parse(channel.streamUrl),
            headers: {...headers, 'Range': 'bytes=0-1023'},
          )
          .timeout(const Duration(seconds: 5));
      sw.stop();
      if (res.statusCode >= 400) return -1;
      return sw.elapsedMilliseconds.clamp(1, 9999);
    } catch (_) {
      return -1;
    }
  }

  static int _nameCommaIndex(String line) {
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') inQuotes = !inQuotes;
      if (ch == ',' && !inQuotes) return i;
    }
    return -1;
  }

  /// Extracts x-tvg-url / url-tvg from the #EXTM3U header, if present.
  static String? epgUrlFromM3u(String content) {
    for (final line in content.split(RegExp(r'\r?\n')).take(5)) {
      if (!line.startsWith('#EXTM3U')) continue;
      final m = RegExp(r'(?:x-tvg-url|url-tvg)="([^"]+)"').firstMatch(line);
      if (m != null) return m.group(1);
    }
    return null;
  }

  Future<List<IptvChannel>> attachEpg(
    List<IptvChannel> channels,
    String epgUrl,
  ) async {
    var u = epgUrl.trim();
    if (u.isEmpty) return channels;
    if (!u.startsWith('http://') && !u.startsWith('https://')) u = 'https://$u';
    final res = await _client.get(Uri.parse(u), headers: _headers).timeout(_timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('EPG 拉取失败：HTTP ${res.statusCode}');
    }
    List<int> bytes = res.bodyBytes;
    if (u.endsWith('.gz') ||
        (bytes.length > 2 && bytes[0] == 0x1f && bytes[1] == 0x8b)) {
      try {
        bytes = gzip.decode(bytes);
      } catch (_) {}
    }
    final programs = parseXmltv(utf8.decode(bytes, allowMalformed: true));
    return channels.map((c) {
      final list = programs[c.tvgId] ?? programs[c.name] ?? const <EpgProgram>[];
      return list.isEmpty ? c : c.copyWith(epg: list);
    }).toList();
  }

  /// Minimal XMLTV parser: programme channel/start/stop/title/desc.
  static Map<String, List<EpgProgram>> parseXmltv(String xml) {
    final out = <String, List<EpgProgram>>{};
    final progRe = RegExp(
      r'<programme\b([^>]*)>(.*?)</programme>',
      dotAll: true,
    );
    String attr(String attrs, String name) =>
        RegExp('$name="([^"]*)"').firstMatch(attrs)?.group(1) ?? '';
    String tag(String body, String name) {
      final m = RegExp(
        '<$name[^>]*>(.*?)</$name>',
        dotAll: true,
      ).firstMatch(body);
      if (m == null) return '';
      return m
          .group(1)!
          .replaceAll(RegExp(r'<[^>]+>'), '')
          .replaceAll('&amp;', '&')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .trim();
    }

    DateTime? parseTime(String raw) {
      final m = RegExp(
        r'^(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})(\d{2})\s*([+-]\d{4})?',
      ).firstMatch(raw.trim());
      if (m == null) return null;
      var dt = DateTime.utc(
        int.parse(m.group(1)!),
        int.parse(m.group(2)!),
        int.parse(m.group(3)!),
        int.parse(m.group(4)!),
        int.parse(m.group(5)!),
        int.parse(m.group(6)!),
      );
      final tz = m.group(7);
      if (tz != null) {
        final sign = tz.startsWith('-') ? -1 : 1;
        final offset = Duration(
          hours: int.parse(tz.substring(1, 3)),
          minutes: int.parse(tz.substring(3, 5)),
        );
        dt = dt.subtract(offset * sign);
      }
      return dt.toLocal();
    }

    for (final m in progRe.allMatches(xml)) {
      final attrs = m.group(1)!;
      final body = m.group(2)!;
      final channel = attr(attrs, 'channel');
      final start = parseTime(attr(attrs, 'start'));
      final stop = parseTime(attr(attrs, 'stop'));
      final title = tag(body, 'title');
      if (channel.isEmpty || start == null || stop == null || title.isEmpty) {
        continue;
      }
      out.putIfAbsent(channel, () => []).add(
        EpgProgram(
          title: title,
          start: start,
          end: stop,
          description: tag(body, 'desc'),
        ),
      );
    }
    for (final list in out.values) {
      list.sort((a, b) => a.start.compareTo(b.start));
    }
    return out;
  }

  /// Programme-guide search across every channel's EPG: matches the
  /// programme title (and description), newest-relevant first
  /// (currently airing, then upcoming, then past). Empty when no
  /// EPG is loaded or nothing matches — never fabricated.
  static List<({IptvChannel channel, EpgProgram program})> searchEpg(
    List<IptvChannel> channels,
    String query, {
    DateTime? now,
    int limit = 50,
  }) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final at = now ?? DateTime.now();
    final hits = <({IptvChannel channel, EpgProgram program})>[];
    for (final ch in channels) {
      for (final prog in ch.epg) {
        if (prog.title.toLowerCase().contains(q) ||
            prog.description.toLowerCase().contains(q)) {
          hits.add((channel: ch, program: prog));
        }
      }
    }
    int rank(EpgProgram p) =>
        (!at.isBefore(p.start) && at.isBefore(p.end))
        ? 0
        : (p.start.isAfter(at) ? 1 : 2);
    hits.sort((a, b) {
      final r = rank(a.program).compareTo(rank(b.program));
      if (r != 0) return r;
      // Upcoming soonest first; past most recent first.
      return rank(a.program) == 2
          ? b.program.start.compareTo(a.program.start)
          : a.program.start.compareTo(b.program.start);
    });
    return hits.take(limit).toList();
  }

  /// Builds the catchup/timeshift URL for a past [program] on
  /// [channel], or null when the source does not declare catchup
  /// support (UI must hide 回看 then). Supports the common M3U
  /// template placeholders and the Xtream timeshift path shape.
  static String? catchupUrl(IptvChannel channel, EpgProgram program) {
    final src = channel.catchupSource.trim();
    if (src.isEmpty) return null;
    final startUtc = program.start.toUtc();
    final endUtc = program.end.toUtc();
    final durationSec = program.end.difference(program.start).inSeconds;
    String fmt(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-'
        '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}:'
        '${d.hour.toString().padLeft(2, '0')}-'
        '${d.minute.toString().padLeft(2, '0')}';
    if (src == 'xtream') {
      // /live/{user}/{pass}/{id}.m3u8 ->
      // /timeshift/{user}/{pass}/{durationMin}/{yyyy-MM-dd:HH-mm}/{id}.m3u8
      final m = RegExp(r'^(https?://[^/]+)/live/([^/]+)/([^/]+)/([^/]+)$')
          .firstMatch(channel.streamUrl);
      if (m == null) return null;
      final durationMin = (durationSec / 60).ceil().clamp(1, 1440);
      return '${m.group(1)}/timeshift/${m.group(2)}/${m.group(3)}/'
          '$durationMin/${fmt(program.start)}/${m.group(4)}';
    }
    if (src == 'default' || src == 'shift' || src == 'append' ||
        src == 'flussonic') {
      // No template: append the widely used utc/lutc query params.
      final sep = channel.streamUrl.contains('?') ? '&' : '?';
      return '${channel.streamUrl}${sep}utc='
          '${startUtc.millisecondsSinceEpoch ~/ 1000}'
          '&lutc=${endUtc.millisecondsSinceEpoch ~/ 1000}';
    }
    // URL template with placeholders.
    var url = src;
    final replacements = <String, String>{
      '{utc}': '${startUtc.millisecondsSinceEpoch ~/ 1000}',
      '{utcend}': '${endUtc.millisecondsSinceEpoch ~/ 1000}',
      '{start}': fmt(program.start),
      '{end}': fmt(program.end),
      '{duration}': '$durationSec',
      '{durationmin}': '${(durationSec / 60).ceil()}',
      '{Y}': '${program.start.year}',
      '{m}': program.start.month.toString().padLeft(2, '0'),
      '{d}': program.start.day.toString().padLeft(2, '0'),
      '{H}': program.start.hour.toString().padLeft(2, '0'),
      '{M}': program.start.minute.toString().padLeft(2, '0'),
      '{S}': program.start.second.toString().padLeft(2, '0'),
    };
    replacements.forEach((k, v) => url = url.replaceAll(k, v));
    // Relative templates resolve against the stream URL origin.
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      final base = Uri.tryParse(channel.streamUrl);
      if (base == null) return null;
      url = base.resolve(url).toString();
    }
    return url;
  }
}
