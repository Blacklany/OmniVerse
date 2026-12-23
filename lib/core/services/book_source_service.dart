import 'dart:convert';
import 'package:html/parser.dart' as html_parser;
import 'package:html/dom.dart' as dom;
import 'package:enough_convert/enough_convert.dart';
import 'package:http/http.dart' as http;
import '../models/media_models.dart';

/// Legado (阅读 3.0) book source engine: import, search, TOC, content.
/// Supports the common rule subset: CSS selectors with @text/@html/@href/@src,
/// `||` alternatives, class./id./tag. prefixes, ##replaceRegex## purification,
/// searchUrl {{key}}/{{page}}, relative URLs, JSON headers, and the
/// `url,{"method":"POST","body":"..."}` search form. JS rules are not
/// executed; sources needing them will return empty with a clear error
/// surfaced by callers.
class BookSourceService {
  BookSourceService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const Duration _timeout = Duration(seconds: 15);
  static const Map<String, String> _defaultHeaders = {
    'User-Agent':
        'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1',
  };

  List<LegadoBookSource> parseLegadoJson(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw const FormatException('内容为空，请粘贴 Legado 书源 JSON 或订阅链接');
    }
    final decoded = jsonDecode(trimmed);
    final List<dynamic> list = decoded is List
        ? decoded
        : (decoded is Map<String, dynamic> ? [decoded] : const []);
    final sources = list
        .whereType<Map>()
        .map(
          (m) => LegadoBookSource.fromJson(
            m.cast<String, dynamic>(),
          // Import means use: sources shipped with enabled:false in the
          // JSON must not silently stay disabled and unsearchable.
          ).copyWith(enabled: true),
        )
        .where(
          (s) =>
              s.bookSourceName.isNotEmpty &&
              s.bookSourceName != '未命名书源' &&
              (s.bookSourceUrl.startsWith('http://') ||
                  s.bookSourceUrl.startsWith('https://')),
        )
        .toList();
    if (sources.isEmpty) {
      throw const FormatException(
        '没有识别出有效书源：每条需包含 bookSourceName 与 http(s) 的 bookSourceUrl',
      );
    }
    return sources;
  }

  Future<List<LegadoBookSource>> importFromUrl(String rawUrl) async {
    var url = rawUrl.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'https://$url';
    }
    final res = await _client
        .get(Uri.parse(url), headers: _defaultHeaders)
        .timeout(_timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}：无法拉取书源订阅');
    }
    return parseLegadoJson(decodeBody(res.bodyBytes, contentType: res.headers['content-type']));
  }

  static final _gbk = GbkCodec(allowInvalid: true);

  /// Many Legado sources serve GBK/GB2312 pages; decode by declared
  /// charset (header or meta), falling back to GBK when UTF-8 is garbled.
  static String decodeBody(List<int> bytes, {String? contentType}) {
    final head = String.fromCharCodes(bytes.take(2048)).toLowerCase();
    final declared = '${contentType ?? ''} $head';
    if (declared.contains('gbk') ||
        declared.contains('gb2312') ||
        declared.contains('gb18030')) {
      try {
        return _gbk.decode(bytes);
      } catch (_) {}
    }
    final utf = utf8.decode(bytes, allowMalformed: true);
    final replacements = '\uFFFD'.allMatches(utf).length;
    if (replacements > 8) {
      try {
        return _gbk.decode(bytes);
      } catch (_) {}
    }
    return utf;
  }

  static String _encodeKeyword(String keyword, String? charset) {
    if (charset != null && charset.toLowerCase().contains('gb')) {
      try {
        return _gbk
            .encode(keyword)
            .map((b) => '%${b.toRadixString(16).padLeft(2, '0').toUpperCase()}')
            .join();
      } catch (_) {}
    }
    return Uri.encodeComponent(keyword);
  }

  Map<String, String> _headersFor(LegadoBookSource source) {
    final headers = Map<String, String>.of(_defaultHeaders);
    if (source.header.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(source.header);
        if (decoded is Map) {
          decoded.forEach((k, v) => headers[k.toString()] = v.toString());
        }
      } catch (_) {}
    }
    return headers;
  }

  Future<String> _fetch(
    LegadoBookSource source,
    String rawUrl, {
    String? keyword,
  }) async {
    // Legado URL options suffix: url,{"method":"POST",...} or the
    // JS-object form url,{'webView': true} / url,{webView:true}.
    final (cleanUrl, options) = parseUrlOptions(rawUrl);
    var url = cleanUrl;
    final charset = options?['charset']?.toString();
    if (keyword != null) {
      final encoded = _encodeKeyword(keyword, charset);
      url = url
          .replaceAll('{{key}}', encoded)
          .replaceAll('{{page}}', '1')
          .replaceAll('searchKey', encoded);
    }
    final resolved = _resolveUrl(source.bookSourceUrl, url);
    if (resolved.isEmpty) {
      throw Exception('链接无效：书源规则提取到的不是网址，请换一个书源重试');
    }
    final headers = _headersFor(source);
    final method = (options?['method']?.toString() ?? 'GET').toUpperCase();
    final http.Response res;
    if (method == 'POST') {
      var body = options?['body']?.toString() ?? '';
      if (keyword != null) {
        body = body
            .replaceAll('{{key}}', _encodeKeyword(keyword, charset))
            .replaceAll('{{page}}', '1');
      }
      headers.putIfAbsent(
        'Content-Type',
        () => 'application/x-www-form-urlencoded',
      );
      res = await _client
          .post(Uri.parse(resolved), headers: headers, body: body)
          .timeout(_timeout);
    } else {
      res = await _client
          .get(Uri.parse(resolved), headers: headers)
          .timeout(_timeout);
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}');
    }
    return decodeBody(res.bodyBytes, contentType: res.headers['content-type']);
  }

  Future<List<BookItem>> searchBooks(
    LegadoBookSource source,
    String query,
  ) async {
    if (!source.enabled) return const [];
    if (source.searchUrl.isEmpty) {
      throw Exception('书源「${source.bookSourceName}」没有 searchUrl，无法搜索');
    }
    final listRule = source.ruleSearch['bookList']?.toString() ?? '';
    if (listRule.isEmpty) {
      throw Exception('书源「${source.bookSourceName}」缺少 ruleSearch.bookList 规则');
    }
    final criticalRules = [
      source.searchUrl,
      listRule,
      source.ruleSearch['name']?.toString() ?? '',
      source.ruleSearch['bookUrl']?.toString() ?? '',
    ].join(' ');
    if (criticalRules.contains('@js:') ||
        criticalRules.contains('<js>') ||
        criticalRules.contains('@xpath:') ||
        listRule.trim().startsWith('//')) {
      throw Exception('含 JS/XPath 规则，iOS 不支持该源');
    }
    final html = await _fetch(
      source,
      source.searchUrl,
      keyword: query,
    ).timeout(const Duration(seconds: 8));
    final trimmed = html.trimLeft();
    if (listRule.trim().startsWith(r'$') ||
        trimmed.startsWith('{') ||
        trimmed.startsWith('[')) {
      return _searchBooksJson(source, html, listRule);
    }
    final doc = html_parser.parse(html);
    final nodes = _queryAll(doc, listRule);
    final results = <BookItem>[];
    for (var i = 0; i < nodes.length && i < 30; i++) {
      final node = nodes[i];
      final title = _extractRule(node, source.ruleSearch['name']?.toString());
      if (title.isEmpty) continue;
      final author = _extractRule(node, source.ruleSearch['author']?.toString());
      var bookUrl = _extractRule(node, source.ruleSearch['bookUrl']?.toString());
      if (bookUrl.isEmpty || !isLikelyUrl(bookUrl)) {
        // Common variants: bookUrl rule missing/odd, but the title link
        // or first anchor in the result node points at the book page.
        bookUrl = _extractRule(node, 'a@href');
      }
      if (bookUrl.isEmpty) continue; // no detail link: not openable
      final cover = _extractRule(node, source.ruleSearch['coverUrl']?.toString());
      final intro = _extractRule(node, source.ruleSearch['intro']?.toString());
      final resolvedBookUrl = _resolveUrl(source.bookSourceUrl, bookUrl);
      results.add(
        BookItem(
          id: 'book_${resolvedBookUrl.hashCode}_$title',
          title: title,
          author: author.isEmpty ? '未知作者' : author,
          category: source.bookSourceGroup,
          intro: intro,
          sourceName: source.bookSourceName,
          paletteStart: 0xFF334155,
          paletteEnd: 0xFF0F172A,
          bookUrl: resolvedBookUrl.isEmpty ? null : resolvedBookUrl,
          coverUrl: cover.isEmpty
              ? null
              : _resolveUrl(source.bookSourceUrl, cover),
          chapters: const [],
          isFavorite: false,
        ),
      );
    }
    return results;
  }


  List<BookItem> _searchBooksJson(
    LegadoBookSource source,
    String body,
    String listRule,
  ) {
    Object? decoded;
    try {
      decoded = jsonDecode(body);
    } catch (_) {
      throw Exception('书源返回的不是有效 JSON');
    }
    final items = jsonPathValues(decoded, listRule);
    final results = <BookItem>[];
    String field(Object? item, String key) {
      final rule = source.ruleSearch[key]?.toString() ?? '';
      if (rule.isEmpty) return '';
      final values = jsonPathValues(item, rule);
      return values.isEmpty ? '' : '${values.first}'.trim();
    }

    for (final item in items.take(30)) {
      final title = field(item, 'name');
      if (title.isEmpty) continue;
      final bookUrl = _resolveUrl(
        source.bookSourceUrl,
        field(item, 'bookUrl'),
      );
      final cover = field(item, 'coverUrl');
      results.add(
        BookItem(
          id: 'book_${bookUrl.hashCode}_$title',
          title: title,
          author: field(item, 'author').isEmpty
              ? '未知作者'
              : field(item, 'author'),
          category: source.bookSourceGroup,
          intro: field(item, 'intro'),
          sourceName: source.bookSourceName,
          paletteStart: 0xFF334155,
          paletteEnd: 0xFF0F172A,
          bookUrl: bookUrl.isEmpty ? null : bookUrl,
          coverUrl: cover.isEmpty
              ? null
              : _resolveUrl(source.bookSourceUrl, cover),
          chapters: const [],
          isFavorite: false,
        ),
      );
    }
    return results;
  }

  /// Minimal JSONPath: $.a.b, $.a[*], $.a[0], relative $.name / name.
  static List<Object?> jsonPathValues(Object? data, String path) {
    var p = path.trim().split('##').first.trim();
    if (p.startsWith('@json:')) p = p.substring(6);
    if (p.startsWith(r'$.')) {
      p = p.substring(2);
    } else if (p.startsWith(r'$')) {
      p = p.substring(1);
    }
    if (p.isEmpty) return [data];
    var current = <Object?>[data];
    for (final segment in p.split('.')) {
      if (segment.isEmpty) continue;
      final bracket = RegExp(r'^([^\[]*)((?:\[[^\]]+\])*)$').firstMatch(segment);
      final key = bracket?.group(1) ?? segment;
      final indexes = RegExp(r'\[([^\]]+)\]')
          .allMatches(bracket?.group(2) ?? '')
          .map((m) => m.group(1)!)
          .toList();
      final next = <Object?>[];
      for (final item in current) {
        var values = <Object?>[item];
        if (key.isNotEmpty) {
          values = [
            for (final v in values)
              if (v is Map && v.containsKey(key)) v[key],
          ];
        }
        for (final idx in indexes) {
          final expanded = <Object?>[];
          for (final v in values) {
            if (idx == '*') {
              if (v is List) expanded.addAll(v);
              if (v is Map) expanded.addAll(v.values);
            } else {
              final i = int.tryParse(idx);
              if (v is List && i != null) {
                final j = i < 0 ? v.length + i : i;
                if (j >= 0 && j < v.length) expanded.add(v[j]);
              }
            }
          }
          values = expanded;
        }
        next.addAll(values);
      }
      current = next;
      if (current.isEmpty) break;
    }
    return current;
  }

  /// Loads TOC (and book info when rules exist) for a searched book.
  Future<BookItem> fetchBookDetail(
    LegadoBookSource source,
    BookItem book,
  ) async {
    final bookUrl = book.bookUrl ?? '';
    if (bookUrl.isEmpty) {
      throw Exception('这本书没有详情链接，无法加载目录');
    }
    var tocUrl = bookUrl;
    var intro = book.intro;
    var coverUrl = book.coverUrl;
    final infoRule = source.ruleBookInfo;
    if (infoRule.isNotEmpty) {
      try {
        final html = await _fetch(source, bookUrl);
        final doc = html_parser.parse(html);
        final toc = _extractRule(doc.body ?? doc.documentElement!, infoRule['tocUrl']?.toString());
        if (toc.isNotEmpty) tocUrl = _resolveUrl(bookUrl, toc);
        final parsedIntro = _extractRule(
          doc.body ?? doc.documentElement!,
          infoRule['intro']?.toString(),
        );
        if (parsedIntro.isNotEmpty) intro = parsedIntro;
        final parsedCover = _extractRule(
          doc.body ?? doc.documentElement!,
          infoRule['coverUrl']?.toString(),
        );
        if (parsedCover.isNotEmpty) {
          coverUrl = _resolveUrl(bookUrl, parsedCover);
        }
      } catch (_) {
        // Fall through: many sources put the TOC on the book page itself.
      }
    }
    final tocHtml = await _fetch(source, tocUrl);
    final doc = html_parser.parse(tocHtml);
    final listRule = source.ruleToc['chapterList']?.toString() ?? '';
    if (listRule.isEmpty) {
      throw Exception('书源「${source.bookSourceName}」缺少 ruleToc.chapterList 规则');
    }
    final nodes = _queryAll(doc, listRule);
    final chapters = <BookChapter>[];
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      var name = _extractRule(node, source.ruleToc['chapterName']?.toString());
      if (name.isEmpty) name = node.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      var url = _extractRule(node, source.ruleToc['chapterUrl']?.toString());
      if (url.isEmpty || !isLikelyUrl(url)) {
        url = node.attributes['href'] ?? '';
      }
      if (url.isEmpty || !isLikelyUrl(url)) {
        url = _extractRule(node, 'a@href');
      }
      if (name.isEmpty || !isLikelyUrl(url)) continue;
      chapters.add(
        BookChapter(
          index: chapters.length,
          title: name,
          content: '',
          url: _resolveUrl(tocUrl, url),
        ),
      );
    }
    if (chapters.isEmpty) {
      throw Exception('没有解析到章节目录，书源规则可能已失效');
    }
    return book.copyWith(
      chapters: chapters,
      intro: intro,
      coverUrl: coverUrl,
    );
  }

  Future<String> fetchChapterContent(
    LegadoBookSource source,
    BookChapter chapter,
  ) async {
    final url = chapter.url ?? '';
    if (url.isEmpty || !isLikelyUrl(url)) {
      throw Exception('本章链接无效（书源规则提取到的不是网址），请换一个书源重新添加这本书');
    }
    // webView:true sources are fetched with a plain request first —
    // most serve the same HTML; only JS-rendered ones will come back
    // empty and surface the readable error below.
    final String html;
    try {
      html = await _fetch(source, url);
    } on FormatException {
      throw Exception('本章链接无法解析，请换一个书源重新添加这本书');
    }
    final doc = html_parser.parse(html);
    final contentRule = source.ruleContent['content']?.toString() ?? '';
    if (contentRule.isEmpty) {
      throw Exception('书源「${source.bookSourceName}」缺少 ruleContent.content 规则');
    }
    var text = _extractRule(
      doc.body ?? doc.documentElement!,
      contentRule,
      keepBreaks: true,
    );
    text = purifyContent(text, source.ruleContent['replaceRegex']?.toString());
    text = text
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .join('\n');
    if (text.isEmpty) throw Exception('正文解析为空，书源规则可能已失效');
    return text;
  }

  List<dom.Element> _queryAll(dom.Document doc, String rule) {
    for (final alt in rule.split('||')) {
      var cleaned = alt.split('##').first.trim();
      if (cleaned.startsWith('@css:')) cleaned = cleaned.substring(5);
      // Legado chains selectors with @: class.cover@tag.p means
      // descendant p inside .cover. Each segment may carry an index
      // suffix (.0 / !0 / [0] / [-1] / [1:3]).
      final segments = cleaned
          .split('@')
          .map((seg) => seg.trim())
          .where((seg) => seg.isNotEmpty)
          .toList();
      if (segments.isEmpty) continue;
      var current = <dom.Element>[doc.documentElement!];
      var ok = true;
      for (final segment in segments) {
        final (selector, slice) = _parseListSegment(segment);
        if (selector.isEmpty) {
          ok = false;
          break;
        }
        final next = <dom.Element>[];
        for (final root in current) {
          try {
            if (_matchesSelector(root, selector) &&
                root != doc.documentElement) {
              next.add(root);
            }
            next.addAll(root.querySelectorAll(selector));
          } catch (_) {}
        }
        current = _applySlice(next, slice);
        if (current.isEmpty) {
          ok = false;
          break;
        }
      }
      if (ok && current.isNotEmpty) return current;
    }
    return const [];
  }

  /// Parses one list-rule segment into (cssSelector, sliceSpec) where
  /// sliceSpec is Legado index syntax: [0], [-1], [1:3], !0, .0.
  (String, String?) _parseListSegment(String segment) {
    var s = segment.trim();
    String? slice;
    final bracket = RegExp(r'^(.*)\[(-?\d*(?::-?\d*)?)\]$').firstMatch(s);
    if (bracket != null && bracket.group(2)!.isNotEmpty) {
      s = bracket.group(1)!;
      slice = bracket.group(2);
    } else {
      final bang = RegExp(r'^(.*)!([\d:]+)$').firstMatch(s);
      if (bang != null) {
        s = bang.group(1)!;
        slice = '!${bang.group(2)}';
      }
    }
    final (selector, index) = _parseSelector(s);
    if (slice == null && index != null) slice = '$index';
    return (selector, slice);
  }

  List<dom.Element> _applySlice(List<dom.Element> nodes, String? slice) {
    if (slice == null || nodes.isEmpty) return nodes;
    if (slice.startsWith('!')) {
      final excluded = slice
          .substring(1)
          .split(':')
          .map(int.tryParse)
          .whereType<int>()
          .toSet();
      return [
        for (var i = 0; i < nodes.length; i++)
          if (!excluded.contains(i)) nodes[i],
      ];
    }
    if (slice.contains(':')) {
      final parts = slice.split(':');
      var start = int.tryParse(parts[0]) ?? 0;
      var end = parts.length > 1 ? int.tryParse(parts[1]) : null;
      if (start < 0) start = nodes.length + start;
      if (end != null && end < 0) end = nodes.length + end;
      start = start.clamp(0, nodes.length);
      end = (end ?? nodes.length).clamp(start, nodes.length);
      return nodes.sublist(start, end);
    }
    final i = int.tryParse(slice);
    if (i == null) return nodes;
    final j = i < 0 ? nodes.length + i : i;
    return (j >= 0 && j < nodes.length) ? [nodes[j]] : const [];
  }

  /// Returns (cssSelector, index?) — Legado index suffixes like
  /// `tag.a.1` or `a!0` pick the Nth match instead of the first.
  (String, int?) _parseSelector(String selector) {
    var s = selector.trim();
    int? index;
    final bracket = RegExp(r'^(.*)\[(-?\d+)\]$').firstMatch(s);
    if (bracket != null) {
      s = bracket.group(1)!;
      index = int.parse(bracket.group(2)!);
      // Negative indexes resolve against match count at query time via
      // a large sentinel handled in _extractSingle.
      if (index < 0) index = 100000 + index;
    }
    final idxMatch = RegExp(r'^(.*)[.!](\d+)$').firstMatch(s);
    if (idxMatch != null && !s.contains(' ')) {
      // Only treat as index when the head is a shorthand/tag selector,
      // e.g. tag.a.1, class.item.0, a!0 — not a CSS class like .a1.
      final head = idxMatch.group(1)!;
      if (head.startsWith('tag.') ||
          head.startsWith('class.') ||
          head.startsWith('id.') ||
          s.contains('!')) {
        s = head;
        index = int.parse(idxMatch.group(2)!);
      }
    }
    s = s.split(' ').map((part) {
      if (part.startsWith('class.')) return '.${part.substring(6)}';
      if (part.startsWith('id.')) return '#${part.substring(3)}';
      if (part.startsWith('tag.')) return part.substring(4);
      return part;
    }).join(' ');
    return (s, index);
  }


  bool _matchesSelector(dom.Element el, String selector) {
    final sel = selector.trim();
    if (sel.startsWith('.')) {
      return el.classes.contains(sel.substring(1).split('.').first);
    }
    if (sel.startsWith('#')) return el.id == sel.substring(1);
    if (RegExp(r'^[a-zA-Z][a-zA-Z0-9]*$').hasMatch(sel)) {
      return el.localName?.toLowerCase() == sel.toLowerCase();
    }
    return false;
  }

  String _extractRule(
    dom.Element root,
    String? rule, {
    bool keepBreaks = false,
  }) {
    if (rule == null || rule.trim().isEmpty) return '';
    for (final alt in rule.split('||')) {
      // && concatenates several extractions (e.g. author && category).
      final parts = alt
          .split('&&')
          .map((part) => _extractSingle(root, part.trim(), keepBreaks: keepBreaks))
          .where((v) => v.isNotEmpty)
          .toList();
      if (parts.isNotEmpty) {
        return parts.join(keepBreaks ? '\n' : ' ');
      }
    }
    return '';
  }

  String _extractSingle(
    dom.Element root,
    String rule, {
    bool keepBreaks = false,
  }) {
    var cleaned = rule;
    String? replaceRegex;
    final hashIdx = cleaned.indexOf('##');
    if (hashIdx != -1) {
      replaceRegex = cleaned.substring(hashIdx);
      cleaned = cleaned.substring(0, hashIdx).trim();
    }
    if (cleaned.startsWith('@css:')) cleaned = cleaned.substring(5);
    if (cleaned.startsWith('@js:') ||
        cleaned.contains('<js>') ||
        cleaned.contains('java.') ||
        cleaned.startsWith('@xpath:') ||
        cleaned.startsWith('//')) {
      return '';
    }
    final parts = cleaned.split('@');
    // Legado chains selectors with @ too: class.item@tag.a.1@href —
    // every segment except the last is a selector step, last is the attr.
    // A bare attr rule ("href" alone, common for chapterUrl on <a>
    // nodes) means that attribute of the node itself — treating it as
    // text extracted the chapter title as the "URL".
    const bareAttrs = {'href', 'src', 'text', 'html', 'textNodes'};
    final attr = parts.length > 1
        ? parts.last.trim()
        : (bareAttrs.contains(cleaned) ? cleaned : 'text');
    final segments = parts.length > 1
        ? parts.sublist(0, parts.length - 1)
        : (bareAttrs.contains(cleaned) ? const <String>[] : parts);
    final parsed = segments.map((seg) => _parseSelector(seg.trim())).toList();
    final selector = parsed.map((e) => e.$1).where((e) => e.isNotEmpty).join(' ');
    final index = parsed.isEmpty ? null : (parsed.last.$2 ?? parsed.first.$2);
    dom.Element? target;
    if (selector.isEmpty || selector == 'text' || selector == 'href' || selector == 'html') {
      target = root;
    } else {
      try {
        final matches = <dom.Element>[];
        // Self-match: the list element itself may carry the class/tag
        // the rule points at (querySelector only searches descendants).
        if (_matchesSelector(root, selector)) matches.add(root);
        matches.addAll(root.querySelectorAll(selector));
        if (matches.isNotEmpty) {
          var idx = index ?? 0;
          if (idx >= 100000) idx = matches.length + (idx - 100000);
          final i = idx.clamp(0, matches.length - 1);
          target = matches[i];
        }
      } catch (_) {
        target = null;
      }
    }
    if (target == null) return '';
    String value;
    switch (attr) {
      case 'href':
      case 'src':
        value = target.attributes[attr]?.trim() ?? '';
        break;
      case 'html':
        value = keepBreaks
            ? _htmlToText(target)
            : target.innerHtml.trim();
        break;
      case 'textNodes':
      case 'text':
      default:
        value = keepBreaks
            ? _htmlToText(target)
            : target.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    }
    if (replaceRegex != null) value = purifyContent(value, replaceRegex);
    return value.trim();
  }

  String _htmlToText(dom.Element el) {
    var html = el.innerHtml;
    html = html.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
    html = html.replaceAll(RegExp(r'</p\s*>', caseSensitive: false), '\n');
    final doc = html_parser.parse(html);
    return doc.body?.text ?? el.text;
  }

  static String purifyContent(String text, String? replaceRegex) {
    var output = text;
    if (replaceRegex != null && replaceRegex.contains('##')) {
      final parts = replaceRegex.split('##');
      // Format: ##pattern##replacement (parts[0] is empty prefix)
      for (var i = 1; i < parts.length; i += 2) {
        final pattern = parts[i];
        if (pattern.isEmpty) continue;
        final replacement = i + 1 < parts.length ? parts[i + 1] : '';
        try {
          output = output.replaceAll(
            RegExp(pattern, multiLine: true),
            replacement,
          );
        } catch (_) {}
      }
    }
    return output.trim();
  }

  /// Splits a Legado URL options suffix. Handles strict JSON
  /// ({"method":"POST"}), single-quoted ({'webView': true}) and
  /// unquoted-key ({webView:true}) JS-object forms.
  static (String, Map<String, dynamic>) parseUrlOptions(String raw) {
    final trimmed = raw.trim();
    final comma = trimmed.indexOf(',{');
    if (comma == -1) return (trimmed, const {});
    final url = trimmed.substring(0, comma).trim();
    var suffix = trimmed.substring(comma + 1).trim();
    Map<String, dynamic> options = const {};
    try {
      final decoded = jsonDecode(suffix);
      if (decoded is Map<String, dynamic>) options = decoded;
    } catch (_) {
      // Loose JS object -> JSON: quote bare keys, single -> double.
      suffix = suffix
          .replaceAllMapped(
            RegExp(r'([{,]\s*)([A-Za-z_]\w*)\s*:'),
            (m) => '${m.group(1)}"${m.group(2)}":',
          )
          .replaceAll("'", '"');
      try {
        final decoded = jsonDecode(suffix);
        if (decoded is Map<String, dynamic>) options = decoded;
      } catch (_) {}
    }
    return (url, options);
  }

  /// A chapter/book link must look like a URL. Rule misfires can
  /// extract the chapter *title* instead (e.g. "第1章 梦醒,{'webView':
  /// true}"); that must be rejected, not fed to Uri.parse.
  static bool isLikelyUrl(String raw) {
    final (url, _) = parseUrlOptions(raw);
    if (url.isEmpty || url.contains(RegExp(r'\s'))) return false;
    if (url.startsWith('http://') || url.startsWith('https://')) {
      final uri = Uri.tryParse(url);
      return uri != null && uri.host.isNotEmpty;
    }
    if (url.startsWith('/') ||
        url.startsWith('./') ||
        url.startsWith('../') ||
        url.startsWith('?') ||
        url.startsWith('#')) {
      return true;
    }
    // Relative path like read/123.html or 123.html; a bare title has
    // neither a slash nor a dot and usually contains CJK.
    if (!url.contains('/') && !url.contains('.')) return false;
    if (RegExp(r'[\u4e00-\u9fff]').hasMatch(url) && !url.contains('/')) {
      return false;
    }
    return true;
  }

  String _resolveUrl(String base, String relative) {
    final (url, _) = parseUrlOptions(relative);
    if (!isLikelyUrl(url)) return '';
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return url;
    }
    try {
      final resolved = Uri.parse(base).resolve(url);
      if ((resolved.scheme != 'http' && resolved.scheme != 'https') ||
          resolved.host.isEmpty) {
        return '';
      }
      return resolved.toString();
    } catch (_) {
      return '';
    }
  }
}
