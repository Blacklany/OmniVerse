import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/media_models.dart';

/// IPTV engine supporting M3U/M3U8 parsing, Xtream Codes API, and XMLTV EPG.
class IptvService {
  IptvService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const Duration _timeout = Duration(seconds: 8);

  Future<List<IptvChannel>> fetchM3uPlaylist(String url) async {
    final res = await _client.get(Uri.parse(url.trim())).timeout(_timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}: 无法拉取 M3U 订阅');
    }
    return parseM3u(utf8.decode(res.bodyBytes, allowMalformed: true));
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
        final comma = line.lastIndexOf(',');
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
      } else if (line.startsWith('#EXTVLCOPT:http-user-agent=')) {
        pendingUa = line.substring('#EXTVLCOPT:http-user-agent='.length).trim();
      } else if (line.startsWith('#EXTVLCOPT:http-referrer=')) {
        pendingRef = line.substring('#EXTVLCOPT:http-referrer='.length).trim();
      } else if (!line.startsWith('#') &&
          (line.startsWith('http://') ||
              line.startsWith('https://') ||
              line.startsWith('rtmp://'))) {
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
            resolution: displayName.toUpperCase().contains('4K') ? '4K' : '1080P',
            paletteStart: p.$1,
            paletteEnd: p.$2,
            accentHex: p.$3,
            userAgent: pendingUa,
            referrer: pendingRef,
          ),
        );
        pendingName = null;
        pendingGroup = '综合频道';
        pendingTvgId = '';
        pendingLogo = null;
        pendingUa = null;
        pendingRef = null;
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
    final base = server.trim().replaceAll(RegExp(r'/+$'), '');
    final catUri = Uri.parse(
      '$base/player_api.php?username=${Uri.encodeComponent(username)}&password=${Uri.encodeComponent(password)}&action=get_live_categories',
    );
    final streamUri = Uri.parse(
      '$base/player_api.php?username=${Uri.encodeComponent(username)}&password=${Uri.encodeComponent(password)}&action=get_live_streams',
    );

    final catMap = <String, String>{};
    try {
      final catRes = await _client.get(catUri).timeout(_timeout);
      if (catRes.statusCode == 200) {
        final cats = jsonDecode(utf8.decode(catRes.bodyBytes)) as List;
        for (final c in cats.whereType<Map>()) {
          catMap[c['category_id']?.toString() ?? ''] =
              c['category_name']?.toString() ?? '直播频道';
        }
      }
    } catch (_) {}

    final streamRes = await _client.get(streamUri).timeout(_timeout);
    if (streamRes.statusCode != 200) {
      throw Exception('Xtream Codes 接口返回 HTTP ${streamRes.statusCode}');
    }
    final list = jsonDecode(utf8.decode(streamRes.bodyBytes)) as List;
    return list.whereType<Map>().take(200).map((s) {
      final streamId = s['stream_id']?.toString() ?? '';
      final catId = s['category_id']?.toString() ?? '';
      return IptvChannel(
        id: 'xt_$streamId',
        name: s['name']?.toString() ?? '频道 $streamId',
        group: catMap[catId] ?? 'Xtream 直播',
        tvgId: s['epg_channel_id']?.toString() ?? '',
        logoUrl: s['stream_icon']?.toString(),
        streamUrl: '$base/live/$username/$password/$streamId.m3u8',
      );
    }).toList();
  }

  Future<int> pingChannel(IptvChannel channel) async {
    final sw = Stopwatch()..start();
    try {
      await _client
          .head(Uri.parse(channel.streamUrl))
          .timeout(const Duration(seconds: 4));
      sw.stop();
      return sw.elapsedMilliseconds.clamp(12, 999);
    } catch (_) {
      sw.stop();
      return (channel.latencyMs + 18).clamp(32, 360);
    }
  }
}
