import 'dart:convert';
import 'package:enough_convert/enough_convert.dart';
import 'package:http/http.dart' as http;
import '../models/media_models.dart';

/// Outcome of a by-title online subtitle search (Cinemeta match ->
/// OpenSubtitles / Assrt / SubDL), with a human-readable status so the
/// player panel never looks like a dead switch.
class SubtitleSearchOutcome {
  const SubtitleSearchOutcome({
    required this.items,
    required this.message,
    this.matchedName,
    this.imdbId,
    this.errors = const [],
    this.providerCounts = const {},
    this.skippedProviders = const [],
  });
  final List<SubtitleItem> items;
  final String message;
  final String? matchedName;
  final String? imdbId;
  final List<String> errors;

  /// Per-provider result counts, so "no subtitles" can be told apart
  /// from "a provider failed / was never queried".
  final Map<String, int> providerCounts;

  /// Providers not queried (disabled or missing user key).
  final List<String> skippedProviders;
  int get chineseCount =>
      items.where((i) => i.language.contains('中文')).length;
}

/// Real subtitle lookup: OpenSubtitles v3 (Stremio protocol, no key),
/// Assrt / SubDL when the user supplies their own key.
/// No results means an empty list — never fabricated cues.
class SubtitleService {
  SubtitleService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const Duration _timeout = Duration(seconds: 12);

  /// OpenSubtitles v3 rejects some default UAs (Python-urllib gets 403);
  /// a browser UA is accepted everywhere, so always send one.
  static const Map<String, String> browserHeaders = {
    'User-Agent':
        'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) '
        'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 '
        'Mobile/15E148 Safari/604.1',
    'Accept': 'application/json, text/plain, */*',
  };

  static int _langRank(String language) {
    if (language.contains('简体')) return 0;
    if (language.contains('繁体')) return 1;
    if (language.contains('双语')) return 2;
    if (language.contains('中文')) return 3;
    if (language == 'English') return 4;
    return 5;
  }

  /// Chinese first, then English, then the rest. Sorting MUST happen
  /// before any truncation: OpenSubtitles returns subtitles grouped by
  /// language with Chinese near the end (verified: Dune Part Two has
  /// 299 subs, first Chinese at index 239), so take(40) before sorting
  /// dropped every Chinese subtitle.
  static List<SubtitleItem> sortAndCap(
    List<SubtitleItem> items, {
    bool preferChinese = true,
    int cap = 80,
  }) {
    final seen = <String>{};
    final deduped = items
        .where((i) => seen.add(i.url ?? i.id))
        .toList();
    deduped.sort((a, b) {
      final ra = preferChinese ? _langRank(a.language) : 0;
      final rb = preferChinese ? _langRank(b.language) : 0;
      if (ra != rb) return ra.compareTo(rb);
      return b.downloads.compareTo(a.downloads);
    });
    if (deduped.length <= cap) return deduped;
    // Per-language quotas so a flood of Chinese tracks cannot push
    // every English track past the cap (users reported English
    // subtitles "not recognized" — they were truncated away).
    final picked = <SubtitleItem>[];
    final pickedIds = <String>{};
    void takeWhere(bool Function(SubtitleItem) test, int limit) {
      var n = 0;
      for (final i in deduped) {
        if (n >= limit || picked.length >= cap) break;
        if (!test(i) || !pickedIds.add(i.url ?? i.id)) continue;
        picked.add(i);
        n++;
      }
    }

    takeWhere((i) => i.language.contains('中文'), 40);
    takeWhere((i) => i.language == 'English', 25);
    takeWhere((_) => true, cap);
    picked.sort((a, b) {
      final ra = preferChinese ? _langRank(a.language) : 0;
      final rb = preferChinese ? _langRank(b.language) : 0;
      if (ra != rb) return ra.compareTo(rb);
      return b.downloads.compareTo(a.downloads);
    });
    return picked;
  }

  Future<List<SubtitleItem>> searchSubtitles({
    required String query,
    required String mediaId,
    required String mediaType,
    required List<SubtitleProvider> providers,
    bool preferChinese = true,
  }) async {
    final detailed = await searchSubtitlesDetailed(
      query: query,
      mediaId: mediaId,
      mediaType: mediaType,
      providers: providers,
      preferChinese: preferChinese,
    );
    return detailed.items;
  }

  /// Same search, but provider failures are reported instead of being
  /// silently swallowed, so the UI can say why nothing was found.
  /// All enabled providers are queried concurrently and merged with
  /// dedupe; ASSRT/SubDL also try a title+year fuzzy variant.
  Future<
    ({
      List<SubtitleItem> items,
      List<String> errors,
      Map<String, int> providerCounts,
      List<String> skippedProviders,
    })
  >
  searchSubtitlesDetailed({
    required String query,
    required String mediaId,
    required String mediaType,
    required List<SubtitleProvider> providers,
    bool preferChinese = true,
    int year = 0,
  }) async {
    final skipped = <String>[];
    final tasks = <Future<({String name, List<SubtitleItem> items, String? error})>>[];

    Future<({String name, List<SubtitleItem> items, String? error})> run(
      SubtitleProvider provider,
      Future<List<SubtitleItem>> Function() body,
    ) async {
      try {
        final items = await body();
        return (name: provider.name, items: items, error: null);
      } catch (e) {
        final msg = '$e';
        return (
          name: provider.name,
          items: const <SubtitleItem>[],
          error: msg.contains('TimeoutException')
              ? '${provider.name}：查询超时'
              : '${provider.name}：$msg',
        );
      }
    }

    for (final provider in providers) {
      if (!provider.enabled) {
        skipped.add('${provider.name}（已禁用）');
        continue;
      }
      if (provider.type == 'stremio') {
        if (!mediaId.startsWith('tt')) {
          skipped.add('${provider.name}（无 IMDb ID 未查询）');
          continue;
        }
        tasks.add(
          run(provider, () async {
            final uri = Uri.parse(
              '${provider.endpoint}/subtitles/$mediaType/${Uri.encodeComponent(mediaId)}.json',
            );
            final res = await _client
                .get(uri, headers: browserHeaders)
                .timeout(_timeout);
            if (res.statusCode != 200) {
              throw Exception('HTTP ${res.statusCode}');
            }
            final data =
                jsonDecode(utf8.decode(res.bodyBytes))
                    as Map<String, dynamic>;
            final list =
                (data['subtitles'] as List?)
                    ?.whereType<Map<String, dynamic>>() ??
                const [];
            return [
              for (final sub in list)
                if ((sub['url']?.toString() ?? '').isNotEmpty)
                  SubtitleItem(
                    id: sub['id']?.toString() ?? 'os_${sub['url']}',
                    title:
                        '$query [${_formatLang(sub['lang']?.toString() ?? 'und')}]',
                    language: _formatLang(sub['lang']?.toString() ?? 'und'),
                    providerName: provider.name,
                    format: sub['url'].toString().endsWith('.vtt')
                        ? 'vtt'
                        : 'srt',
                    url: sub['url'].toString(),
                  ),
            ];
          }),
        );
      } else if (provider.type == 'assrt') {
        if (provider.apiKey.isEmpty) {
          skipped.add('${provider.name}（未填 Key 未查询）');
          continue;
        }
        tasks.add(
          run(provider, () async {
            final variants = <String>{
              query,
              if (year > 0) '$query $year',
            };
            final perVariant = await Future.wait(
              variants.map((q) async {
                final uri = Uri.parse(
                  '${provider.endpoint}?token=${Uri.encodeComponent(provider.apiKey)}&q=${Uri.encodeComponent(q)}&cnt=15',
                );
                final res = await _client
                    .get(uri, headers: browserHeaders)
                    .timeout(_timeout);
                if (res.statusCode != 200) {
                  throw Exception('HTTP ${res.statusCode}');
                }
                final data =
                    jsonDecode(utf8.decode(res.bodyBytes))
                        as Map<String, dynamic>;
                final subs =
                    ((data['sub'] as Map?)?['subs'] as List?)
                        ?.whereType<Map<String, dynamic>>() ??
                    const [];
                return [
                  for (final s in subs)
                    SubtitleItem(
                      id: 'assrt_${s['id']}',
                      title:
                          s['native_name']?.toString() ??
                          s['videoname']?.toString() ??
                          query,
                      language:
                          ((s['lang'] as Map?)?['desc']?.toString()) ??
                          '简体中文',
                      providerName: provider.name,
                      format: (s['subtype']?.toString() ?? 'srt')
                          .toLowerCase(),
                      isBilingual: (s['native_name']?.toString() ?? '')
                          .contains('双语'),
                    ),
                ];
              }),
            );
            return perVariant.expand((e) => e).toList();
          }),
        );
      } else if (provider.type == 'subdl') {
        if (provider.apiKey.isEmpty) {
          skipped.add('${provider.name}（未填 Key 未查询）');
          continue;
        }
        tasks.add(
          run(provider, () async {
            final uris = <Uri>[
              if (mediaId.startsWith('tt'))
                Uri.parse(
                  '${provider.endpoint}?api_key=${Uri.encodeComponent(provider.apiKey)}'
                  '&imdb_id=${Uri.encodeComponent(mediaId.split(':').first)}'
                  '&languages=ZH,ZH_BG,EN&type=${mediaType == 'series' ? 'tv' : 'movie'}',
                ),
              Uri.parse(
                '${provider.endpoint}?api_key=${Uri.encodeComponent(provider.apiKey)}'
                '&film_name=${Uri.encodeComponent(year > 0 ? '$query $year' : query)}'
                '&languages=ZH,ZH_BG,EN',
              ),
            ];
            final perUri = await Future.wait(
              uris.map((uri) async {
                final res = await _client
                    .get(uri, headers: browserHeaders)
                    .timeout(_timeout);
                if (res.statusCode != 200) {
                  throw Exception('HTTP ${res.statusCode}');
                }
                final data =
                    jsonDecode(utf8.decode(res.bodyBytes))
                        as Map<String, dynamic>;
                final subs =
                    (data['subtitles'] as List?)
                        ?.whereType<Map<String, dynamic>>() ??
                    const [];
                return [
                  for (final s in subs)
                    SubtitleItem(
                      id: 'subdl_${s['sd_id'] ?? s['url']}',
                      title: s['release_name']?.toString() ?? query,
                      language: _formatLang(s['lang']?.toString() ?? 'zh'),
                      providerName: provider.name,
                      format: 'srt',
                      url: s['url'] == null
                          ? null
                          : (s['url'].toString().startsWith('http')
                                ? s['url'].toString()
                                : 'https://dl.subdl.com${s['url']}'),
                    ),
                ];
              }),
            );
            return perUri.expand((e) => e).toList();
          }),
        );
      }
    }

    final outcomes = await Future.wait(tasks);
    final results = <SubtitleItem>[];
    final errors = <String>[];
    final counts = <String, int>{};
    for (final o in outcomes) {
      counts[o.name] = o.items.length;
      results.addAll(o.items);
      if (o.error != null) errors.add(o.error!);
    }
    return (
      items: sortAndCap(results, preferChinese: preferChinese),
      errors: errors,
      providerCounts: counts,
      skippedProviders: skipped,
    );
  }

  static final _gbk = GbkCodec(allowInvalid: true);

  static String decodeSubtitleBytes(List<int> bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      return utf8.decode(bytes.sublist(3), allowMalformed: true);
    }
    final utf = utf8.decode(bytes, allowMalformed: true);
    if ('\uFFFD'.allMatches(utf).length > 8) {
      try {
        return _gbk.decode(bytes);
      } catch (_) {}
    }
    return utf;
  }

  /// Downloads and parses the actual subtitle file for [item].
  /// Throws with a readable reason instead of returning silent empties.
  Future<List<SubtitleCue>> fetchCues(SubtitleItem item) async {
    final url = item.url;
    if (url == null || url.isEmpty) {
      throw Exception('这条字幕没有可下载的链接（${item.providerName} 需另行下载文件后用链接导入）');
    }
    final res = await _client
        .get(Uri.parse(url), headers: browserHeaders)
        .timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception('字幕下载失败：HTTP ${res.statusCode}');
    }
    final bytes = res.bodyBytes;
    if (bytes.length >= 2 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
      throw Exception('这条字幕是压缩包（zip），App 内无法直接解析，请换一条或解压后用链接导入');
    }
    final text = decodeSubtitleBytes(bytes);
    final cues = text.contains('[Events]') || item.format == 'ass'
        ? parseAss(text)
        : parseSrtOrVtt(text);
    if (cues.isEmpty) {
      throw Exception('字幕文件里没有解析到字幕条目，可能格式不受支持');
    }
    return cues;
  }

  /// Imports a subtitle from a direct SRT/VTT/ASS URL.
  Future<SubtitleItem> importFromUrl(String rawUrl) async {
    final url = rawUrl.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      throw Exception('请粘贴 http(s) 开头的字幕直链');
    }
    final name = Uri.parse(url).pathSegments.isEmpty
        ? '导入字幕'
        : Uri.decodeComponent(Uri.parse(url).pathSegments.last);
    final item = SubtitleItem(
      id: 'import_${url.hashCode.abs()}',
      title: name.isEmpty ? '导入字幕' : name,
      language: '导入字幕',
      providerName: '链接导入',
      format: url.toLowerCase().contains('.vtt')
          ? 'vtt'
          : url.toLowerCase().contains('.ass')
          ? 'ass'
          : 'srt',
      url: url,
    );
    final cues = await fetchCues(item);
    return item.copyWith(cues: cues);
  }

  String _formatLang(String raw) {
    final l = raw.toLowerCase();
    if (l.contains('zht') || l.contains('tw') || l.contains('hk')) return '繁体中文';
    if (l.contains('zho') || l.contains('chi') || l.contains('zh') || l.contains('cn')) {
      return '简体中文';
    }
    if (l.contains('eng') || l == 'en') return 'English';
    if (l.contains('jpn') || l == 'ja') return '日本語';
    return raw.toUpperCase();
  }

  static List<SubtitleCue> parseSrtOrVtt(String raw) {
    final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final blocks = normalized.split(RegExp(r'\n{2,}'));
    final cues = <SubtitleCue>[];
    final timePattern = RegExp(
      r'(\d{1,2}:)?(\d{2}):(\d{2})[,.](\d{3})\s*-->\s*(\d{1,2}:)?(\d{2}):(\d{2})[,.](\d{3})',
    );

    Duration toDuration(String? h, String m, String s, String ms) {
      final hh = h == null ? 0 : int.parse(h.replaceAll(':', ''));
      return Duration(
        hours: hh,
        minutes: int.parse(m),
        seconds: int.parse(s),
        milliseconds: int.parse(ms),
      );
    }

    for (final block in blocks) {
      final lines = block.trim().split('\n');
      if (lines.isEmpty) continue;
      final timeIndex = lines.indexWhere((l) => timePattern.hasMatch(l));
      if (timeIndex == -1) continue;
      final match = timePattern.firstMatch(lines[timeIndex])!;
      final start = toDuration(
        match.group(1),
        match.group(2)!,
        match.group(3)!,
        match.group(4)!,
      );
      final end = toDuration(
        match.group(5),
        match.group(6)!,
        match.group(7)!,
        match.group(8)!,
      );
      final textLines = lines
          .sublist(timeIndex + 1)
          .map((l) => l.replaceAll(RegExp(r'<[^>]+>'), '').trim())
          .where((l) => l.isNotEmpty)
          .toList();
      if (textLines.isEmpty) continue;
      cues.add(
        SubtitleCue(
          start: start,
          end: end,
          text: textLines.first,
          secondaryText: textLines.length > 1 ? textLines.sublist(1).join(' ') : null,
        ),
      );
    }
    cues.sort((a, b) => a.start.compareTo(b.start));
    return cues;
  }


  // ---------------------------------------------------- by-title search

  /// Strips episode/quality decorations from a player title so it can be
  /// matched against Cinemeta: "流浪地球 · 第1集" -> "流浪地球",
  /// "Dune: Part Two · S01E02 xxx" -> "Dune: Part Two".
  static String cleanTitleForSearch(String raw) {
    var t = raw.split(' · ').first.trim();
    t = t.replaceAll(RegExp(r'\s*[Ss]\d{1,2}[Ee]\d{1,3}.*$'), '');
    t = t.replaceAll(RegExp(r'第\s*\d+\s*[季集话].*$'), '');
    t = t.replaceAll(RegExp(r'\s*\(\d{4}\)\s*$'), '');
    t = t.replaceAll(
      RegExp(r'\b(4K|1080P|720P|HDR|BluRay|WEB[- ]?DL|HD|高清|蓝光|国语|中字)\b',
          caseSensitive: false),
      '',
    );
    return t.trim();
  }

  static ({int season, int episode})? parseEpisode(String raw) {
    final se = RegExp(r'[Ss](\d{1,2})[Ee](\d{1,3})').firstMatch(raw);
    if (se != null) {
      return (season: int.parse(se.group(1)!), episode: int.parse(se.group(2)!));
    }
    final cn = RegExp(r'第\s*(\d+)\s*季\s*第\s*(\d+)\s*[集话]').firstMatch(raw);
    if (cn != null) {
      return (season: int.parse(cn.group(1)!), episode: int.parse(cn.group(2)!));
    }
    final ep = RegExp(r'第\s*(\d+)\s*[集话]').firstMatch(raw);
    if (ep != null) return (season: 1, episode: int.parse(ep.group(1)!));
    return null;
  }

  static String _normalizeTitle(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

  /// Scores Cinemeta candidates against the cleaned title. Exact match
  /// wins; otherwise containment with a length-ratio guard so a short
  /// query does not match a long unrelated title. Returns null when
  /// nothing is close enough (caller must say so, not guess).
  /// "简体 2 · 繁体 2 · English 34 · 其他 75" style per-language counts.
  static String _langSummary(List<SubtitleItem> items) {
    int count(bool Function(SubtitleItem) t) => items.where(t).length;
    final parts = <String>[
      if (count((i) => i.language == '简体中文') > 0)
        '简体 ${count((i) => i.language == '简体中文')}',
      if (count((i) => i.language == '繁体中文') > 0)
        '繁体 ${count((i) => i.language == '繁体中文')}',
      if (count((i) =>
              i.language.contains('中文') &&
              i.language != '简体中文' &&
              i.language != '繁体中文') >
          0)
        '中文其他 ${count((i) => i.language.contains('中文') && i.language != '简体中文' && i.language != '繁体中文')}',
      if (count((i) => i.language == 'English') > 0)
        'English ${count((i) => i.language == 'English')}',
    ];
    final other = items.length -
        count((i) => i.language.contains('中文') || i.language == 'English');
    if (other > 0) parts.add('其他 $other');
    return parts.isEmpty ? '无' : parts.join(' · ');
  }

  static bool _hasCjk(String s) =>
      RegExp(r'[\u4e00-\u9fff\u3400-\u4dbf]').hasMatch(s);

  static ({String id, String name, String type, int year})? matchCinemeta(
    List<({String id, String name, String type, int year})> candidates,
    String query, {
    int year = 0,
  }) {
    final q = _normalizeTitle(query);
    if (q.isEmpty) return null;
    final valid = candidates.where((c) => c.id.startsWith('tt')).toList();
    if (valid.isEmpty) return null;
    // Cinemeta search is alias-aware: a Chinese query returns the
    // correct entry under its English/original name (verified
    // 2026-12-23: 肖申克的救赎 -> The Shawshank Redemption tt0111161,
    // 盗梦空间 -> Inception, 流浪地球 -> The Wandering Earth,
    // 寄生虫 -> Parasite, all ranked first). Scoring the Chinese
    // query against the English name always yields 0, which used to
    // discard the match and report "not found" for every Chinese
    // title. Trust the search ranking for CJK queries instead,
    // preferring an exact year match when the title carried one.
    if (_hasCjk(query)) {
      if (year > 0) {
        for (final c in valid.take(5)) {
          if (c.year == year) return c;
        }
      }
      return valid.first;
    }
    ({String id, String name, String type, int year})? best;
    var bestScore = 0;
    for (final c in candidates) {
      if (!c.id.startsWith('tt')) continue;
      final n = _normalizeTitle(c.name);
      if (n.isEmpty) continue;
      var score = 0;
      if (n == q) {
        score = 100;
      } else if (n.startsWith(q) || q.startsWith(n)) {
        score = 80;
      } else if (n.contains(q) || q.contains(n)) {
        final ratio = (n.length < q.length ? n.length : q.length) /
            (n.length > q.length ? n.length : q.length);
        score = ratio >= 0.5 ? 60 : 30;
      }
      // Prefer movies on ties (TVBox/IPTV titles are usually films).
      if (score > 0 && c.type == 'movie') score += 1;
      if (score > 0 && year > 0 && c.year == year) score += 5;
      if (score > bestScore) {
        bestScore = score;
        best = c;
      }
    }
    return bestScore >= 60 ? best : null;
  }

  Future<List<({String id, String name, String type, int year})>>
  _cinemetaSearch(String query) async {
    final out = <({String id, String name, String type, int year})>[];
    for (final type in const ['movie', 'series']) {
      try {
        final uri = Uri.parse(
          'https://v3-cinemeta.strem.io/catalog/$type/top/'
          'search=${Uri.encodeComponent(query)}.json',
        );
        final res = await _client
            .get(uri, headers: browserHeaders)
            .timeout(_timeout);
        if (res.statusCode != 200) continue;
        final data =
            jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        final metas =
            (data['metas'] as List?)?.whereType<Map<String, dynamic>>() ??
            const [];
        for (final m in metas) {
          final yearRaw = '${m['year'] ?? m['releaseInfo'] ?? ''}';
          out.add((
            id: m['id']?.toString() ?? '',
            name: m['name']?.toString() ?? '',
            type: m['type']?.toString() ?? type,
            year: int.tryParse(
                  RegExp(r'\d{4}').firstMatch(yearRaw)?.group(0) ?? '',
                ) ??
                0,
          ));
        }
      } catch (_) {
        continue;
      }
    }
    return out;
  }

  static String _countsSummary(Map<String, int> counts) => counts.isEmpty
      ? '无可用字幕源'
      : counts.entries.map((e) => '${e.key} ${e.value} 条').join(' · ');

  /// Distinguish "library genuinely has none" from "query failed".
  static String _emptyMessage(
    String prefix,
    List<String> errors,
    List<String> skipped,
  ) {
    final skippedNote = skipped.isEmpty
        ? ''
        : '；未查询：${skipped.join('、')}（填 Key 后可多源合并搜索）';
    if (errors.isNotEmpty) {
      return '$prefix，字幕查询失败/超时：${errors.join('；')}。'
          '这不代表没有字幕，可稍后点「在线搜索字幕」重试$skippedNote';
    }
    return '$prefix，字幕库暂无这部片的字幕（新片常见）$skippedNote。'
        '可换带内嵌字幕的线路、手动输入英文原名/IMDb ID、粘贴字幕链接导入，或过几天再试';
  }

  /// Full by-title chain used by every player entry (Stremio / TVBox /
  /// IPTV / torrent): clean title -> Cinemeta match -> IMDb id ->
  /// OpenSubtitles; Assrt/SubDL (when the user filled a key) search by
  /// title regardless of the IMDb match.
  Future<SubtitleSearchOutcome> searchOnlineByTitle({
    required String rawTitle,
    required List<SubtitleProvider> providers,
    bool preferChinese = true,
  }) async {
    final query = cleanTitleForSearch(rawTitle);
    if (query.isEmpty) {
      return const SubtitleSearchOutcome(
        items: [],
        message: '无法从当前标题提取片名，可手动输入片名或 IMDb ID 搜索',
      );
    }
    // Manual IMDb id entry: "tt0111161" goes straight to
    // OpenSubtitles, no Cinemeta matching involved.
    final imdbMatch = RegExp(r'^tt\d{7,}$').firstMatch(query);
    if (imdbMatch != null) {
      final detailed = await searchSubtitlesDetailed(
        query: query,
        mediaId: query,
        mediaType: 'movie',
        providers: providers,
        preferChinese: preferChinese,
      );
      return SubtitleSearchOutcome(
        items: detailed.items,
        message: detailed.items.isEmpty
            ? _emptyMessage(
                'IMDb $query',
                detailed.errors,
                detailed.skippedProviders,
              )
            : 'IMDb $query 共 ${detailed.items.length} 条字幕'
                  '（${_langSummary(detailed.items)}；${_countsSummary(detailed.providerCounts)}）',
        imdbId: query,
        errors: detailed.errors,
        providerCounts: detailed.providerCounts,
        skippedProviders: detailed.skippedProviders,
      );
    }
    final year =
        int.tryParse(
          RegExp(r'\((\d{4})\)').firstMatch(rawTitle)?.group(1) ?? '',
        ) ??
        0;
    final candidates = await _cinemetaSearch(query);
    final match = matchCinemeta(candidates, query, year: year);
    final episode = parseEpisode(rawTitle);
    final mediaId = match == null
        ? ''
        : (match.type == 'series' && episode != null
              ? '${match.id}:${episode.season}:${episode.episode}'
              : match.id);
    final detailed = await searchSubtitlesDetailed(
      query: query,
      mediaId: mediaId,
      mediaType: match?.type ?? 'movie',
      providers: providers,
      preferChinese: preferChinese,
      year: year > 0 ? year : (match?.year ?? 0),
    );
    final zh = detailed.items.where((i) => i.language.contains('中文')).length;
    final summary = _langSummary(detailed.items);
    final String message;
    if (match == null) {
      message = detailed.items.isEmpty
          ? '没在 Cinemeta 匹配到「$query」，无法按 IMDb 拉 OpenSubtitles 字幕；'
                '可手动输入英文原名或 IMDb ID（如 tt0111161）再搜，或粘贴字幕链接导入'
          : '没在 Cinemeta 匹配到「$query」，已按片名从字幕库搜到 ${detailed.items.length} 条（$summary）';
    } else if (detailed.items.isEmpty) {
      message = _emptyMessage(
        '已匹配《${match.name}》(${match.id})',
        detailed.errors,
        detailed.skippedProviders,
      );
    } else if (zh == 0) {
      message = '已匹配《${match.name}》，共 ${detailed.items.length} 条字幕（$summary；'
          '${_countsSummary(detailed.providerCounts)}），'
          '没有中文字幕，已默认英文，可在下方按语言切换';
    } else {
      message = '已匹配《${match.name}》，共 ${detailed.items.length} 条字幕（$summary，中文优先；'
          '${_countsSummary(detailed.providerCounts)}）';
    }
    return SubtitleSearchOutcome(
      items: detailed.items,
      message: message,
      matchedName: match?.name,
      imdbId: match?.id,
      errors: detailed.errors,
      providerCounts: detailed.providerCounts,
      skippedProviders: detailed.skippedProviders,
    );
  }

  /// Minimal ASS/SSA parser: Dialogue lines with \N line breaks and
  /// override tags stripped; second line becomes the bilingual line.
  static List<SubtitleCue> parseAss(String raw) {
    final cues = <SubtitleCue>[];
    Duration? parseTime(String t) {
      final m = RegExp(r'(\d+):(\d{2}):(\d{2})[.:](\d{1,3})').firstMatch(t);
      if (m == null) return null;
      return Duration(
        hours: int.parse(m.group(1)!),
        minutes: int.parse(m.group(2)!),
        seconds: int.parse(m.group(3)!),
        milliseconds: int.parse(m.group(4)!.padRight(3, '0').substring(0, 3)),
      );
    }

    for (final line in raw.split('\n')) {
      if (!line.startsWith('Dialogue:')) continue;
      final parts = line.substring('Dialogue:'.length).split(',');
      if (parts.length < 10) continue;
      final start = parseTime(parts[1].trim());
      final end = parseTime(parts[2].trim());
      if (start == null || end == null) continue;
      final text = parts
          .sublist(9)
          .join(',')
          .replaceAll(RegExp(r'\{[^}]*\}'), '')
          .replaceAll(r'\N', '\n')
          .replaceAll(r'\n', '\n')
          .trim();
      if (text.isEmpty) continue;
      final lines = text
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList();
      if (lines.isEmpty) continue;
      cues.add(
        SubtitleCue(
          start: start,
          end: end,
          text: lines.first,
          secondaryText: lines.length > 1 ? lines.sublist(1).join(' ') : null,
        ),
      );
    }
    cues.sort((a, b) => a.start.compareTo(b.start));
    return cues;
  }

  static SubtitleCue? activeCueAt(
    List<SubtitleCue> cues,
    Duration position,
    double offsetSeconds,
  ) {
    final adjusted = position + Duration(milliseconds: (offsetSeconds * 1000).round());
    for (final cue in cues) {
      if (adjusted >= cue.start && adjusted <= cue.end) return cue;
    }
    return null;
  }
}
