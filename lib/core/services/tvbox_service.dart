import 'dart:convert';
import 'dart:io' show GZipCodec;

import 'package:http/http.dart' as http;

import '../models/media_models.dart';
import '../url_normalize.dart';
import 'iptv_service.dart';
import 'js_spider_service.dart';

/// TVBox config compatibility for iOS-feasible parts:
/// - config import (URL / JSON text, multi-warehouse `urls`)
/// - type 0 XML / type 1,4 JSON AppleCMS collection sites
/// - type 1 JSON parses; type 0 sniffing is NOT supported (labelled)
/// - lives M3U/TXT import into IPTV
/// - type 3 drpy JS sites run in the JavaScriptCore sandbox
///   (JsSpiderService); Python/JAR spiders stay labelled unsupported
class TvboxService {
  TvboxService({http.Client? client, JsSpiderService? jsSpider})
    : _client = client ?? http.Client(),
      jsSpider = jsSpider ?? JsSpiderService(client: client);
  final http.Client _client;
  final JsSpiderService jsSpider;

  static const _headers = {
    'User-Agent':
        'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15',
    'Accept': 'application/json,text/xml,text/plain,*/*',
  };

  /// Multi-warehouse configs: {"urls":[{"name":..,"url":..},...]}
  static List<({String name, String url})> warehouseUrls(String jsonText) {
    try {
      final decoded = jsonDecode(sanitizeJsonc(decodeConfigText(jsonText)));
      if (decoded is Map && decoded['urls'] is List) {
        return (decoded['urls'] as List)
            .whereType<Map>()
            .map((e) => (
                  name: '${e['name'] ?? '仓库'}',
                  url: normalizeUrl('${e['url'] ?? ''}'),
                ))
            .where((e) => e.url.isNotEmpty)
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  /// TVBox configs in the wild are JSONC, not strict JSON: `//` and
  /// `/* */` comments (e.g. xhztv.top/4k.json), trailing commas, and
  /// literal control characters inside strings ("优\n酷"). Strip/escape
  /// them without touching `https://` inside string values.
  static String sanitizeJsonc(String text) {
    final out = StringBuffer();
    var i = 0;
    var inString = false;
    var escaped = false;
    while (i < text.length) {
      final c = text[i];
      if (inString) {
        if (escaped) {
          out.write(c);
          escaped = false;
        } else if (c == '\\') {
          out.write(c);
          escaped = true;
        } else if (c == '"') {
          out.write(c);
          inString = false;
        } else if (c == '\n') {
          out.write(r'\n');
        } else if (c == '\r') {
          out.write(r'\r');
        } else if (c == '\t') {
          out.write(r'\t');
        } else if (c.codeUnitAt(0) < 0x20) {
          // Drop other raw control characters inside strings.
        } else {
          out.write(c);
        }
        i++;
        continue;
      }
      if (c == '"') {
        inString = true;
        out.write(c);
        i++;
      } else if (c == '/' && i + 1 < text.length && text[i + 1] == '/') {
        while (i < text.length && text[i] != '\n') {
          i++;
        }
      } else if (c == '/' && i + 1 < text.length && text[i + 1] == '*') {
        i += 2;
        while (i + 1 < text.length && !(text[i] == '*' && text[i + 1] == '/')) {
          i++;
        }
        i += 2;
      } else {
        out.write(c);
        i++;
      }
    }
    // Trailing commas before } or ].
    return out
        .toString()
        .replaceAllMapped(RegExp(r',(\s*[}\]])'), (m) => m.group(1)!)
        .trim();
  }

  /// Human-readable error: never surface raw FormatException text.
  static String readableError(Object e) {
    var msg = '$e'
        .replaceFirst('FormatException: ', '')
        .replaceFirst('Exception: ', '');
    if (msg.contains('link-local') || msg.contains('contains %')) {
      msg = '地址里的中文域名格式不兼容，已尝试自动转换仍失败，请检查配置地址';
    }
    return msg;
  }

  TvboxConfig parseConfig(
    String jsonText, {
    String name = '',
    String url = '',
  }) {
    final cleaned = sanitizeJsonc(decodeConfigText(jsonText));
    Object? decoded;
    try {
      decoded = jsonDecode(cleaned);
    } catch (e) {
      throw const FormatException('TVBox 配置不是有效 JSON（已容忍注释与尾随逗号），请确认链接返回的是配置内容');
    }
    if (decoded is! Map) {
      throw const FormatException('TVBox 配置格式不对：顶层应是 JSON 对象');
    }
    final root = Map<String, dynamic>.from(decoded);
    final video = root['video'] is Map
        ? Map<String, dynamic>.from(root['video'] as Map)
        : const <String, dynamic>{};
    final sitesRaw = (root['sites'] ?? video['sites']) as List?;
    if (sitesRaw == null || sitesRaw.isEmpty) {
      if (warehouseUrls(jsonText).isNotEmpty) {
        throw const FormatException('这是多仓配置，请选择其中一条仓库导入');
      }
      throw const FormatException('配置里没有 sites 站点列表');
    }
    var skipped = 0;
    List<T> tolerant<T>(
      Object? raw,
      T Function(Map<String, dynamic>) parse,
      bool Function(T) valid,
    ) {
      final result = <T>[];
      if (raw is! List) return result;
      for (final e in raw) {
        if (e is! Map) {
          skipped++;
          continue;
        }
        try {
          final item = parse(Map<String, dynamic>.from(e));
          if (valid(item)) {
            result.add(item);
          } else {
            skipped++;
          }
        } catch (_) {
          skipped++; // One bad entry must not abort the whole import.
        }
      }
      return result;
    }

    final sites = tolerant(
      sitesRaw,
      TvboxSite.fromJson,
      (s) => s.api.isNotEmpty,
    ).map((s) => s.baseUrl.isEmpty && url.isNotEmpty
        ? s.copyWith(baseUrl: url)
        : s).toList();
    if (sites.isEmpty) {
      throw const FormatException('配置里的站点都没有 api 地址');
    }
    final parses = tolerant(
      root['parses'] ?? video['parses'],
      TvboxParse.fromJson,
      (p) => p.url.isNotEmpty,
    );
    final lives = tolerant(
      root['lives'] ?? video['lives'],
      TvboxLive.fromJson,
      (l) => l.url.isNotEmpty,
    );
    final flags = ((root['flags'] ?? video['flags']) as List? ?? const [])
        .map((e) => e is Map ? '${e['name'] ?? e['flag'] ?? ''}' : '$e')
        .where((f) => f.isNotEmpty)
        .toList();
    final id = url.isNotEmpty
        ? 'tvbox_${url.hashCode.abs()}'
        : 'tvbox_${DateTime.now().millisecondsSinceEpoch}';
    return TvboxConfig(
      id: id,
      name: name.isNotEmpty ? name : (url.isNotEmpty ? 'TVBox 配置' : '粘贴的 TVBox 配置'),
      url: url,
      sites: sites,
      parses: parses,
      lives: lives,
      flags: flags,
      skippedEntries: skipped,
    );
  }

  Future<TvboxConfig> fetchConfig(String url, {String name = ''}) async {
    var u = normalizeUrl(url.trim());
    if (!u.toLowerCase().startsWith('http')) u = 'https://$u';
    final res = await _client
        .get(Uri.parse(u), headers: _headers)
        .timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      throw Exception('TVBox 配置下载失败：HTTP ${res.statusCode}');
    }
    return parseConfig(
      utf8.decode(res.bodyBytes, allowMalformed: true),
      name: name,
      url: u,
    );
  }

  String _apiUrl(TvboxSite site, Map<String, String> params) {
    final base = normalizeUrl(site.api.trim());
    final uri = Uri.parse(base);
    final merged = {...uri.queryParameters, ...params};
    // T4 sites expect their ext payload Base64-encoded in the query.
    if (site.type == 4 && site.ext.isNotEmpty) {
      merged['ext'] = base64Encode(utf8.encode(site.ext));
    }
    return uri.replace(queryParameters: merged).toString();
  }

  /// TVBox configs in the wild are often obfuscated: pure Base64,
  /// marker-prefixed Base64 (`xxxx**<base64>`), hex, or Base64+gzip.
  /// Try each known public format and validate the result looks like a
  /// config; throw a clear error instead of failing silently.
  static String decodeConfigText(String text) {
    final trimmed = sanitizeJsonc(text);
    if (trimmed.startsWith('{')) return trimmed;
    bool looksConfig(String candidate) =>
        candidate.contains('"sites"') || candidate.contains('"urls"');
    String? tryBase64(String input) {
      try {
        final normalized = input.replaceAll(RegExp(r'\s+'), '');
        final padded = normalized.padRight(
          (normalized.length + 3) ~/ 4 * 4,
          '=',
        );
        final bytes = base64Decode(padded);
        final plain = utf8.decode(bytes, allowMalformed: true);
        if (looksConfig(plain)) return plain;
        try {
          final unzipped = utf8.decode(
            GZipCodec().decode(bytes),
            allowMalformed: true,
          );
          if (looksConfig(unzipped)) return unzipped;
        } catch (_) {}
      } catch (_) {}
      return null;
    }

    final attempts = <String>[
      trimmed,
      if (trimmed.contains('**')) trimmed.split('**').last,
      if (trimmed.contains('**')) trimmed.split('**').first,
    ];
    for (final attempt in attempts) {
      final decoded = tryBase64(attempt);
      if (decoded != null) return decoded;
    }
    // Hex-encoded JSON.
    if (RegExp(r'^[0-9a-fA-F\s]+$').hasMatch(trimmed) &&
        trimmed.replaceAll(RegExp(r'\s+'), '').length.isEven) {
      try {
        final hex = trimmed.replaceAll(RegExp(r'\s+'), '');
        final bytes = [
          for (var i = 0; i < hex.length; i += 2)
            int.parse(hex.substring(i, i + 2), radix: 16),
        ];
        final plain = utf8.decode(bytes, allowMalformed: true);
        if (looksConfig(plain)) return plain;
      } catch (_) {}
    }
    throw const FormatException(
      '配置疑似加密且无法自动解码（已尝试 Base64 / 标记格式 / hex / gzip），请换明文或 Base64 配置',
    );
  }

  Future<String> _get(String url) async {
    final res = await _client
        .get(Uri.parse(normalizeUrl(url)), headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw Exception('请求失败：HTTP ${res.statusCode}');
    }
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }

  Future<List<TvboxCategory>> categories(TvboxSite site) async {
    if (!site.supported) {
      throw Exception('${site.name}：${site.supportLabel}');
    }
    if (site.isJsSpider) return jsSpider.categories(site);
    final body = await _get(_apiUrl(site, {'ac': 'list'}));
    if (site.type == 0) return _parseXmlCategories(body);
    final decoded = jsonDecode(body);
    final list = decoded is Map ? decoded['class'] : null;
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((e) => TvboxCategory(
              id: '${e['type_id'] ?? ''}',
              name: '${e['type_name'] ?? ''}',
            ))
        .where((c) => c.id.isNotEmpty && c.name.isNotEmpty)
        .toList();
  }

  Future<List<TvboxVod>> listVods(
    TvboxSite site, {
    String? typeId,
    int page = 1,
    String? keyword,
  }) async {
    if (!site.supported) {
      throw Exception('${site.name}：${site.supportLabel}');
    }
    if (site.isJsSpider) {
      if (keyword != null && keyword.isNotEmpty) {
        return jsSpider.search(site, keyword, page: page);
      }
      if (typeId != null && typeId.isNotEmpty) {
        return jsSpider.category(site, typeId, page: page);
      }
      final home = await jsSpider.homeVods(site);
      if (home.isNotEmpty) return home;
      final cats = await jsSpider.categories(site);
      if (cats.isEmpty) return const [];
      return jsSpider.category(site, cats.first.id, page: page);
    }
    final params = <String, String>{'ac': 'detail', 'pg': '$page'};
    if (keyword != null && keyword.isNotEmpty) {
      params['wd'] = keyword;
    } else if (typeId != null && typeId.isNotEmpty) {
      params['t'] = typeId;
    }
    final body = await _get(_apiUrl(site, params));
    return site.type == 0
        ? _parseXmlVods(body, site)
        : _parseJsonVods(body, site);
  }

  Future<TvboxVod?> detail(TvboxSite site, String vodId) async {
    if (!site.supported) {
      throw Exception('${site.name}：${site.supportLabel}');
    }
    if (site.isJsSpider) return jsSpider.detail(site, vodId);
    final body = await _get(_apiUrl(site, {'ac': 'detail', 'ids': vodId}));
    final vods =
        site.type == 0 ? _parseXmlVods(body, site) : _parseJsonVods(body, site);
    return vods.isEmpty ? null : vods.first;
  }

  /// Aggregate search over searchable supported sites; per-site errors
  /// are collected, unsupported spider sites are skipped explicitly.
  Future<({List<TvboxVod> vods, List<String> errors})> searchAll(
    List<TvboxSite> sites,
    String keyword,
  ) async {
    final all = sites.where((s) => s.supported && s.searchable).toList();
    // JS spiders each spin up an engine; cap how many join one aggregate
    // search so a config with dozens of JS sites cannot stall the UI.
    final jsTargets = all.where((s) => s.isJsSpider).take(12).toList();
    final targets = [
      ...all.where((s) => !s.isJsSpider),
      ...jsTargets,
    ];
    final errors = <String>[];
    if (all.where((s) => s.isJsSpider).length > jsTargets.length) {
      errors.add('JS 站点较多，聚合搜索只查了前 ${jsTargets.length} 个');
    }
    final results = await Future.wait(targets.map((site) async {
      try {
        return await listVods(site, keyword: keyword)
            .timeout(const Duration(seconds: 50));
      } catch (e) {
        errors.add('${site.name}：${readableError(e)}');
        return const <TvboxVod>[];
      }
    }));
    return (vods: results.expand((e) => e).toList(), errors: errors);
  }

  List<TvboxVod> _parseJsonVods(String body, TvboxSite site) {
    final decoded = jsonDecode(body);
    final list = decoded is Map ? decoded['list'] : null;
    if (list is! List) return const [];
    return list.whereType<Map>().map((raw) {
      final e = Map<String, dynamic>.from(raw);
      return TvboxVod(
        id: '${e['vod_id'] ?? ''}',
        name: '${e['vod_name'] ?? ''}',
        pic: '${e['vod_pic'] ?? ''}',
        remarks: '${e['vod_remarks'] ?? ''}',
        year: '${e['vod_year'] ?? ''}',
        area: '${e['vod_area'] ?? ''}',
        actor: '${e['vod_actor'] ?? ''}',
        director: '${e['vod_director'] ?? ''}',
        content: _stripHtml('${e['vod_content'] ?? ''}'),
        typeName: '${e['type_name'] ?? ''}',
        siteKey: site.key,
        siteName: site.name,
        playGroups: parsePlayGroups(
          '${e['vod_play_from'] ?? ''}',
          '${e['vod_play_url'] ?? ''}',
        ),
      );
    }).where((v) => v.id.isNotEmpty && v.name.isNotEmpty).toList();
  }

  List<TvboxCategory> _parseXmlCategories(String body) {
    final cats = <TvboxCategory>[];
    for (final m in RegExp(r'<ty\s+id="([^"]+)"[^>]*>([^<]+)</ty>')
        .allMatches(body)) {
      cats.add(TvboxCategory(id: m.group(1)!, name: m.group(2)!.trim()));
    }
    return cats;
  }

  List<TvboxVod> _parseXmlVods(String body, TvboxSite site) {
    String field(String block, String tag) {
      final m = RegExp('<$tag>(?:<!\\[CDATA\\[)?(.*?)(?:\\]\\]>)?</$tag>',
              dotAll: true)
          .firstMatch(block);
      return m?.group(1)?.trim() ?? '';
    }

    final vods = <TvboxVod>[];
    for (final m in RegExp(r'<video>(.*?)</video>', dotAll: true)
        .allMatches(body)) {
      final block = m.group(1)!;
      // XML CMS play urls: <dl><dd flag="from">name$url#...</dd></dl>
      final froms = <String>[];
      final urls = <String>[];
      for (final dd in RegExp(r'<dd\s+flag="([^"]*)"[^>]*>(?:<!\[CDATA\[)?(.*?)(?:\]\]>)?</dd>',
              dotAll: true)
          .allMatches(block)) {
        froms.add(dd.group(1)!);
        urls.add(dd.group(2)!.trim());
      }
      final vod = TvboxVod(
        id: field(block, 'id'),
        name: field(block, 'name'),
        pic: field(block, 'pic'),
        remarks: field(block, 'note'),
        year: field(block, 'year'),
        area: field(block, 'area'),
        actor: field(block, 'actor'),
        director: field(block, 'director'),
        content: _stripHtml(field(block, 'des')),
        typeName: field(block, 'type'),
        siteKey: site.key,
        siteName: site.name,
        playGroups: parsePlayGroups(froms.join(r'$$$'), urls.join(r'$$$')),
      );
      if (vod.id.isNotEmpty && vod.name.isNotEmpty) vods.add(vod);
    }
    return vods;
  }

  /// vod_play_from / vod_play_url: groups split by $$$, episodes by #,
  /// episode name$url.
  static List<TvboxPlayGroup> parsePlayGroups(String from, String url) {
    if (url.trim().isEmpty) return const [];
    final froms = from.contains(r'$$$') ? from.split(r'$$$') : from.split(',');
    final groups = url.split(r'$$$');
    final result = <TvboxPlayGroup>[];
    for (var i = 0; i < groups.length; i++) {
      final episodes = <TvboxEpisode>[];
      for (final part in groups[i].split('#')) {
        final seg = part.trim();
        if (seg.isEmpty) continue;
        final idx = seg.indexOf(r'$');
        if (idx == -1) {
          episodes.add(TvboxEpisode(name: '播放', url: seg));
        } else {
          episodes.add(TvboxEpisode(
            name: seg.substring(0, idx).trim().isEmpty
                ? '播放'
                : seg.substring(0, idx).trim(),
            url: seg.substring(idx + 1).trim(),
          ));
        }
      }
      if (episodes.isNotEmpty) {
        result.add(TvboxPlayGroup(
          from: i < froms.length && froms[i].trim().isNotEmpty
              ? froms[i].trim()
              : '线路${i + 1}',
          episodes: episodes,
        ));
      }
    }
    return result;
  }

  /// type 1 JSON parse: GET {parse.url}{playPageUrl} -> {"url": "..."}.
  /// type 0 sniffing needs a WebView sniffer and is not supported.
  Future<String> resolveParse(TvboxParse parse, String playPageUrl) async {
    if (parse.type != 1) {
      throw Exception('解析「${parse.name}」是 type ${parse.type} 嗅探解析，iOS 版不支持');
    }
    final target = parse.url.contains('{url}')
        ? parse.url.replaceAll('{url}', Uri.encodeComponent(playPageUrl))
        : '${parse.url}${Uri.encodeComponent(playPageUrl)}';
    final body = await _get(target);
    final decoded = jsonDecode(body);
    if (decoded is Map) {
      final url = '${decoded['url'] ?? ''}';
      if (url.startsWith('http')) return url;
    }
    throw Exception('解析「${parse.name}」未返回可播放地址');
  }

  /// TVBox lives: M3U or TXT (group,#genre# / name,url) -> IPTV channels.
  Future<List<IptvChannel>> fetchLiveChannels(TvboxLive live) async {
    final body = await _get(live.url);
    if (body.contains('#EXTINF')) {
      return IptvService.parseM3u(body);
    }
    return parseLiveTxt(body);
  }

  static List<IptvChannel> parseLiveTxt(String text) {
    final channels = <IptvChannel>[];
    var group = '直播';
    for (final raw in text.split('\n')) {
      final line = raw.trim().replaceAll('，', ',');
      if (line.isEmpty) continue;
      final idx = line.indexOf(',');
      if (idx == -1) continue;
      final name = line.substring(0, idx).trim();
      final rest = line.substring(idx + 1).trim();
      if (rest.contains('#genre#')) {
        group = name;
        continue;
      }
      // A line may carry several urls separated by '#'.
      for (final url in rest.split('#')) {
        final u = url.trim();
        if (!u.startsWith('http')) continue;
        channels.add(IptvChannel(
          id: 'tvbox_live_${u.hashCode.abs()}',
          name: name,
          group: group,
          streamUrl: u,
          resolution: '',
          fps: '',
          latencyMs: 0,
        ));
      }
    }
    return channels;
  }

  static String _stripHtml(String text) => text
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&nbsp;', ' ')
      .trim();
}
