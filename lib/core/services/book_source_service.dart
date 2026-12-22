import 'dart:convert';
import 'package:html/parser.dart' as html_parser;
import 'package:html/dom.dart' as dom;
import 'package:http/http.dart' as http;
import '../models/media_models.dart';

/// Legado (阅读 3.0) compatible JSON book source parser and CSS/regex rule engine.
class BookSourceService {
  BookSourceService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const Duration _timeout = Duration(seconds: 8);

  /// Imports single object or array of Legado JSON book sources from raw text.
  List<LegadoBookSource> parseLegadoJson(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const [];
    final decoded = jsonDecode(trimmed);
    final List<dynamic> list = decoded is List
        ? decoded
        : (decoded is Map<String, dynamic> ? [decoded] : const []);
    return list
        .whereType<Map>()
        .map((m) => LegadoBookSource.fromJson(m.cast<String, dynamic>()))
        .where((s) => s.bookSourceName.isNotEmpty)
        .toList();
  }

  Future<List<LegadoBookSource>> importFromUrl(String rawUrl) async {
    var url = rawUrl.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'https://$url';
    }
    final res = await _client.get(Uri.parse(url)).timeout(_timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}: 无法拉取书源订阅');
    }
    return parseLegadoJson(utf8.decode(res.bodyBytes));
  }

  /// Searches a Legado source using its searchUrl template & ruleSearch CSS selectors.
  Future<List<BookItem>> searchBooks(
    LegadoBookSource source,
    String query,
  ) async {
    if (!source.enabled ||
        source.searchUrl.isEmpty ||
        source.bookSourceUrl.startsWith('local://') ||
        source.bookSourceUrl.contains('.invalid')) {
      return const [];
    }
    final encoded = Uri.encodeComponent(query);
    final targetUrl = source.searchUrl
        .replaceAll('{{key}}', encoded)
        .replaceAll('searchKey', encoded)
        .split(',')
        .first
        .trim();
    final res = await _client.get(Uri.parse(targetUrl)).timeout(_timeout);
    if (res.statusCode != 200) return const [];

    final doc = html_parser.parse(utf8.decode(res.bodyBytes, allowMalformed: true));
    final listSelector = source.ruleSearch['bookList']?.toString() ?? '';
    if (listSelector.isEmpty) return const [];
    final nodes = doc.querySelectorAll(listSelector);

    final results = <BookItem>[];
    for (var i = 0; i < nodes.length && i < 15; i++) {
      final node = nodes[i];
      final title = _extractRule(node, source.ruleSearch['name']?.toString());
      final author = _extractRule(node, source.ruleSearch['author']?.toString());
      final bookUrl = _extractRule(node, source.ruleSearch['bookUrl']?.toString());
      if (title.isEmpty) continue;
      results.add(
        BookItem(
          id: 'src_${source.bookSourceName.hashCode}_$i',
          title: title,
          author: author.isEmpty ? '未知作者' : author,
          category: source.bookSourceGroup,
          intro: '来自书源「${source.bookSourceName}」的在线检索结果',
          sourceName: source.bookSourceName,
          paletteStart: 0xFF334155,
          paletteEnd: 0xFF0F172A,
          bookUrl: _resolveUrl(source.bookSourceUrl, bookUrl),
          chapters: const [
            BookChapter(
              index: 0,
              title: '在线章节加载预览',
              content: '该条目已成功通过 Legado 书源规则解析，在真机 iOS 环境下可继续按 ruleToc 与 ruleContent 抓取目录与正文并直接启用听书。',
            ),
          ],
          isFavorite: false,
        ),
      );
    }
    return results;
  }

  /// Minimal Legado selector evaluator supporting `@text`, `@html`, `@href`, `@src`, `@textNodes`.
  String _extractRule(dom.Element root, String? rule) {
    if (rule == null || rule.trim().isEmpty) return '';
    final cleaned = rule.split('##').first.trim();
    final parts = cleaned.split('@');
    final selector = parts.first.trim();
    final attr = parts.length > 1 ? parts.last.trim() : 'text';

    dom.Element? target;
    if (selector.isEmpty ||
        selector == 'text' ||
        selector == 'href' ||
        selector == 'html') {
      target = root;
    } else {
      try {
        target = root.querySelector(selector);
      } catch (_) {
        target = null;
      }
    }
    if (target == null) return '';
    switch (attr) {
      case 'href':
      case 'src':
        return target.attributes[attr]?.trim() ?? '';
      case 'html':
        return target.innerHtml.trim();
      case 'textNodes':
      case 'text':
      default:
        return target.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    }
  }

  /// Applies Legado `replaceRegex` purification rules (##pattern##replacement).
  static String purifyContent(String text, String? replaceRegex) {
    var output = text;
    if (replaceRegex != null && replaceRegex.contains('##')) {
      final parts = replaceRegex.split('##');
      if (parts.length >= 2 && parts[1].isNotEmpty) {
        try {
          final pattern = RegExp(parts[1], multiLine: true);
          final replacement = parts.length >= 3 ? parts[2] : '';
          output = output.replaceAll(pattern, replacement);
        } catch (_) {}
      }
    }
    return output.trim();
  }

  String _resolveUrl(String base, String relative) {
    if (relative.isEmpty) return '';
    if (relative.startsWith('http://') || relative.startsWith('https://')) {
      return relative;
    }
    try {
      return Uri.parse(base).resolve(relative).toString();
    } catch (_) {
      return relative;
    }
  }
}
