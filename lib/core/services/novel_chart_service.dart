import 'dart:convert';

import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

/// Novel charts from Qidian (mobile site SSR JSON) and Zongheng
/// (desktop rank page DOM). Chart data only — reading still goes
/// through the user's own Legado book sources, never scraped paid text.
class NovelChartEntry {
  const NovelChartEntry({
    required this.rank,
    required this.title,
    required this.author,
    this.coverUrl,
    this.category = '',
    this.metric = '',
  });
  final int rank;
  final String title;
  final String author;
  final String? coverUrl;
  final String category;

  /// e.g. "6.49万月票" / word count.
  final String metric;
}

class NovelChart {
  const NovelChart({required this.id, required this.name, required this.entries});
  final String id;
  final String name;
  final List<NovelChartEntry> entries;
}

class NovelChartService {
  NovelChartService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const Duration _timeout = Duration(seconds: 15);
  static const String _mobileUa =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 '
      'Mobile/15E148 Safari/604.1';
  static const String _desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0 Safari/537.36';

  static List<NovelChartEntry> parseQidian(String html) {
    final entries = <NovelChartEntry>[];
    // Preferred: SSR pageContext JSON with pageProps.pageData.records.
    final script = RegExp(
      r'vite-plugin-ssr_pageContext[^>]*>(.*?)</script>',
      dotAll: true,
    ).firstMatch(html);
    if (script != null) {
      try {
        final data = jsonDecode(script.group(1)!) as Map<String, dynamic>;
        final records =
            (((data['pageContext'] as Map?)?['pageProps'] as Map?)?['pageData']
                    as Map?)?['records']
                as List?;
        for (final r in (records ?? const []).whereType<Map>()) {
          final title = (r['bName'] ?? '').toString().trim();
          if (title.isEmpty) continue;
          final bid = (r['bid'] ?? '').toString();
          entries.add(
            NovelChartEntry(
              rank: int.tryParse('${r['rankNum'] ?? entries.length + 1}') ??
                  entries.length + 1,
              title: title,
              author: (r['bAuth'] ?? '').toString().trim(),
              coverUrl: bid.isEmpty
                  ? null
                  : 'https://bookcover.yuewen.com/qdbimg/349573/$bid/150',
              category: (r['cat'] ?? '').toString(),
              metric: (r['rankCnt'] ?? r['cnt'] ?? '').toString(),
            ),
          );
        }
      } catch (_) {}
    }
    if (entries.isNotEmpty) return entries.take(25).toList();
    // Fallback: regex over bName/bAuth pairs if the SSR shape changes.
    for (final m in RegExp(
      r'"bName":"([^"]+)".*?"bAuth":"([^"]*)"',
      dotAll: true,
    ).allMatches(html)) {
      entries.add(
        NovelChartEntry(
          rank: entries.length + 1,
          title: m.group(1)!,
          author: m.group(2) ?? '',
        ),
      );
      if (entries.length >= 25) break;
    }
    return entries;
  }

  Future<NovelChart> fetchQidian(String slug, String name) async {
    final res = await _client
        .get(
          Uri.parse('https://m.qidian.com/rank/$slug'),
          headers: {'User-Agent': _mobileUa},
        )
        .timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception('起点$name加载失败：HTTP ${res.statusCode}');
    }
    final entries = parseQidian(utf8.decode(res.bodyBytes));
    if (entries.isEmpty) {
      throw Exception('起点$name解析为空，页面结构可能已变化');
    }
    return NovelChart(id: 'qidian_$slug', name: '起点$name', entries: entries);
  }

  /// First rank module on the Zongheng rank page is the monthly-ticket
  /// chart (top 10 rendered in DOM; author/cover present when the page
  /// includes the hover card).
  static List<NovelChartEntry> parseZongheng(String html) {
    final doc = html_parser.parse(html);
    final books = doc.querySelectorAll('.zh-modules-rank-book');
    final entries = <NovelChartEntry>[];
    for (final book in books.take(10)) {
      final titleEl =
          book.querySelector('.book-rank--title-text a') ??
          book.querySelector('a.bookeName');
      final title =
          (titleEl?.attributes['title'] ?? titleEl?.text ?? '').trim();
      if (title.isEmpty) continue;
      var author = '';
      for (final a in book.querySelectorAll('a[href*="userInfo"]')) {
        if (a.text.trim().isNotEmpty) {
          author = a.text.trim();
          break;
        }
      }
      final cover = book.querySelector('img.animation-img')?.attributes['src'];
      final metric =
          book.querySelector('.rank-content-default__rank-text')?.text.trim() ??
          '';
      entries.add(
        NovelChartEntry(
          rank: entries.length + 1,
          title: title,
          author: author,
          coverUrl: cover == null || cover.isEmpty
              ? null
              : (cover.startsWith('//') ? 'https:$cover' : cover),
          metric: metric.isEmpty ? '' : '$metric 月票',
        ),
      );
    }
    return entries;
  }

  Future<NovelChart> fetchZongheng() async {
    final res = await _client
        .get(
          Uri.parse('https://www.zongheng.com/rank'),
          headers: {'User-Agent': _desktopUa},
        )
        .timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception('纵横月票榜加载失败：HTTP ${res.statusCode}');
    }
    final entries = parseZongheng(utf8.decode(res.bodyBytes));
    if (entries.isEmpty) {
      throw Exception('纵横月票榜解析为空，页面结构可能已变化');
    }
    return NovelChart(id: 'zongheng_monthly', name: '纵横月票榜', entries: entries);
  }
}
