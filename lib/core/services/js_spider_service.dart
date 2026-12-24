import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/media_models.dart';
import '../url_normalize.dart';
import 'js_spider_prelude.dart';
import 'tvbox_service.dart' show TvboxService;

/// Result of a JS spider play() call (drpy lazy semantics).
class JsPlayResult {
  const JsPlayResult({
    required this.url,
    this.parse = 1,
    this.jx = 0,
    this.headers = const {},
  });
  final String url;

  /// 0 = direct stream, 1 = needs sniffing / external parse.
  final int parse;
  final int jx;
  final Map<String, String> headers;

  bool get isDirect =>
      url.startsWith('http') &&
      (parse == 0 ||
          url.contains('.m3u8') ||
          url.contains('.mp4') ||
          url.contains('.flv'));
}

/// One ES module after import/export stripping.
class JsModule {
  JsModule(this.code, this.imports, this.exports);
  final String code;
  final List<({String spec, List<({String imported, String local})> bindings})>
  imports;
  final List<({String local, String exported})> exports;
}

/// TVBox type 3 drpy JS spider engine.
///
/// The engine itself (drpy2.min.js) is fetched from the site's `api` URL
/// exactly like TVBox does, its ES-module imports are resolved and
/// rewritten into plain script, and the whole bundle plus the rule from
/// `ext` runs in a fresh JavaScriptCore sandbox (native bridge) with a
/// synchronous host `req`. Nothing is bundled and no filesystem is
/// reachable from JS; network only goes through the capped host bridge.
class JsSpiderService {
  JsSpiderService({
    http.Client? client,
    Future<String> Function(String script, Duration timeout)? runner,
    Directory? cacheDir,
  }) : _client = client ?? http.Client(),
       _runner = runner,
       _cacheDir = cacheDir;

  final http.Client _client;
  final Future<String> Function(String script, Duration timeout)? _runner;
  Directory? _cacheDir;
  bool _cacheDirTried = false;

  static const _channel = MethodChannel('omniverse/js_spider');
  static const _cacheTtl = Duration(hours: 12);
  static const _maxBundleBytes = 4 * 1024 * 1024;
  static const _maxModules = 12;

  /// Fallback engine when `api` is the rule file itself and no sibling
  /// drpy2.min.js exists next to it.
  static const fallbackEngineUrl =
      'https://raw.githubusercontent.com/yoursmile66/TVBox/main/js/lib/drpy2.min.js';

  final Map<String, ({String text, DateTime at})> _memCache = {};
  final Map<String, String> _bundleCache = {};

  // ---------- module transform ----------

  static final _importRe = RegExp(
    r'''(^|[;\n}])\s*import\s*(?:(\{[^}]*\}|\*\s+as\s+[\w$\u4e00-\u9fff]+|[\w$\u4e00-\u9fff]+(?:\s*,\s*(?:\{[^}]*\}|\*\s+as\s+[\w$\u4e00-\u9fff]+))?)\s*from\s*)?["']([^"']+)["']''',
  );
  static final _exportListRe = RegExp(r'(^|[;\n}])\s*export\s*\{([^}]*)\}');
  static final _exportDefaultRe = RegExp(
    r'(^|[;\n}])\s*export\s+default(?=[\s{(\[])',
  );
  static final _exportDeclRe = RegExp(
    r'(^|[;\n}])\s*export\s+(function|const|let|var|class)\s+([\w$\u4e00-\u9fff]+)',
  );

  /// Strip ES imports/exports from one module. The regexes are anchored
  /// to statement boundaries so `import`/`export` words inside minified
  /// string literals (cheerio's parser, crypto-js) are not mangled, and
  /// they never consume the separating `;` (which would make the next
  /// statement lose its boundary anchor).
  static JsModule transformModule(String source) {
    var code = source;
    final imports =
        <({String spec, List<({String imported, String local})> bindings})>[];
    code = code.replaceAllMapped(_importRe, (m) {
      final clause = (m.group(2) ?? '').trim();
      final bindings = <({String imported, String local})>[];
      if (clause.isNotEmpty) {
        var rest = clause;
        final named = RegExp(r'\{([^}]*)\}').firstMatch(rest);
        if (named != null) {
          for (final part in named.group(1)!.split(',')) {
            final p = part.trim();
            if (p.isEmpty) continue;
            final seg = p.split(RegExp(r'\s+as\s+'));
            bindings.add((
              imported: seg.first.trim(),
              local: (seg.length > 1 ? seg[1] : seg.first).trim(),
            ));
          }
          rest = rest.replaceAll(RegExp(r'\{[^}]*\}'), '').trim();
          rest = rest.replaceAll(RegExp(r',\s*$'), '').trim();
        }
        final ns = RegExp(
          r'\*\s+as\s+([\w$\u4e00-\u9fff]+)',
        ).firstMatch(rest);
        if (ns != null) {
          bindings.add((imported: '*', local: ns.group(1)!));
        } else if (rest.isNotEmpty) {
          bindings.add((
            imported: 'default',
            local: rest.replaceAll(RegExp(r',$'), '').trim(),
          ));
        }
      }
      imports.add((spec: m.group(3)!, bindings: bindings));
      return m.group(1)!;
    });
    final exports = <({String local, String exported})>[];
    code = code.replaceAllMapped(_exportListRe, (m) {
      for (final part in m.group(2)!.split(',')) {
        final p = part.trim();
        if (p.isEmpty) continue;
        final seg = p.split(RegExp(r'\s+as\s+'));
        exports.add((
          local: seg.first.trim(),
          exported: (seg.length > 1 ? seg[1] : seg.first).trim(),
        ));
      }
      return m.group(1)!;
    });
    code = code.replaceAllMapped(
      _exportDefaultRe,
      (m) => '${m.group(1)}__exports.default = ',
    );
    code = code.replaceAllMapped(_exportDeclRe, (m) {
      exports.add((local: m.group(3)!, exported: m.group(3)!));
      return '${m.group(1)}${m.group(2)} ${m.group(3)}';
    });
    return JsModule(code, imports, exports);
  }

  /// Resolve an import specifier against the importing module URL.
  /// `assets://js/lib/cheerio.min.js` (TVBox built-in libs) maps to the
  /// same file next to the engine.
  static String resolveSpec(String spec, String baseUrl) {
    if (spec.startsWith('assets://')) {
      final file = spec.split('/').last;
      final dir = baseUrl.substring(0, baseUrl.lastIndexOf('/') + 1);
      return '$dir$file';
    }
    return resolveRelative(spec, baseUrl);
  }

  /// Resolve a possibly-relative config URL against the config URL.
  static String resolveRelative(String url, String baseUrl) {
    final u = normalizeUrl(url.trim());
    if (u.startsWith('http://') || u.startsWith('https://')) return u;
    if (baseUrl.isEmpty) return u;
    try {
      return Uri.parse(normalizeUrl(baseUrl)).resolve(u).toString();
    } catch (_) {
      return u;
    }
  }

  // ---------- fetching + cache ----------

  Future<Directory?> _dir() async {
    if (_cacheDir != null) return _cacheDir;
    if (_cacheDirTried) return null;
    _cacheDirTried = true;
    try {
      final support = await getApplicationSupportDirectory();
      final dir = Directory('${support.path}/js_spider');
      await dir.create(recursive: true);
      _cacheDir = dir;
    } catch (_) {
      _cacheDir = null;
    }
    return _cacheDir;
  }

  String _cacheName(String url) =>
      '${url.hashCode.abs().toRadixString(16)}_${url.length}.js';

  /// Fetch JS text with a 12h cache (memory + file). Stale cache is used
  /// when the network fails, so a site keeps working offline-ish.
  Future<String> fetchText(String url, {bool force = false}) async {
    final now = DateTime.now();
    final mem = _memCache[url];
    if (!force && mem != null && now.difference(mem.at) < _cacheTtl) {
      return mem.text;
    }
    final dir = await _dir();
    File? file;
    if (dir != null) {
      file = File('${dir.path}/${_cacheName(url)}');
      if (!force && await file.exists()) {
        final stat = await file.stat();
        if (now.difference(stat.modified) < _cacheTtl) {
          final text = await file.readAsString();
          _memCache[url] = (text: text, at: stat.modified);
          return text;
        }
      }
    }
    try {
      final res = await _client
          .get(
            Uri.parse(url),
            headers: const {
              'User-Agent':
                  'Mozilla/5.0 (Linux; Android 11; Pixel 5) AppleWebKit/537.36 '
                  '(KHTML, like Gecko) Chrome/90.0.4430.91 Mobile Safari/537.36',
            },
          )
          .timeout(const Duration(seconds: 25));
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final text = utf8.decode(res.bodyBytes, allowMalformed: true);
      if (text.trim().isEmpty) throw Exception('返回内容为空');
      _memCache[url] = (text: text, at: now);
      try {
        await file?.writeAsString(text);
      } catch (_) {}
      return text;
    } catch (e) {
      // Stale fallback: memory first, then file.
      if (mem != null) return mem.text;
      if (file != null && await file.exists()) {
        return file.readAsString();
      }
      throw Exception('下载 JS 文件失败（$url）：${TvboxService.readableError(e)}');
    }
  }

  /// Drop cached engine/rule for a site so the next run refetches.
  Future<void> refreshSite(TvboxSite site) async {
    _bundleCache.remove(site.api);
    _memCache.remove(resolveRelative(site.api, site.baseUrl));
    final ext = site.ext.trim();
    if (ext.isNotEmpty && !ext.startsWith('{') && !ext.contains('var rule')) {
      _memCache.remove(resolveRelative(ext.split('?').first, site.baseUrl));
    }
    final dir = await _dir();
    if (dir != null && await dir.exists()) {
      await for (final f in dir.list()) {
        try {
          await f.delete();
        } catch (_) {}
      }
    }
  }

  // ---------- bundle building ----------

  Future<String> _buildBundle(String engineUrl, {bool force = false}) async {
    final cached = _bundleCache[engineUrl];
    if (!force && cached != null) return cached;
    final modules = <String, ({int id, JsModule mod, List<({int depId, List<({String imported, String local})> bindings})> deps})>{};
    var seq = 0;
    var totalBytes = 0;

    Future<int> load(String url, int depth) async {
      final existing = modules[url];
      if (existing != null) return existing.id;
      if (depth > 3) throw Exception('JS 引擎 import 层级太深');
      if (modules.length >= _maxModules) {
        throw Exception('JS 引擎依赖文件太多（>$_maxModules）');
      }
      final raw = await fetchText(url, force: force);
      totalBytes += raw.length;
      if (totalBytes > _maxBundleBytes) {
        throw Exception('JS 引擎文件过大（>4MB），已拒绝执行');
      }
      final mod = transformModule(raw);
      final id = seq++;
      final deps =
          <({int depId, List<({String imported, String local})> bindings})>[];
      modules[url] = (id: id, mod: mod, deps: deps);
      for (final imp in mod.imports) {
        final depUrl = resolveSpec(imp.spec, url);
        int depId;
        try {
          depId = await load(depUrl, depth + 1);
        } catch (_) {
          // assets:// libs sometimes live in a lib/ subdir instead.
          final alt = depUrl.replaceFirstMapped(
            RegExp(r'/([^/]+)$'),
            (m) => '/lib/${m.group(1)}',
          );
          depId = await load(alt, depth + 1);
        }
        deps.add((depId: depId, bindings: imp.bindings));
      }
      return id;
    }

    final entryId = await load(engineUrl, 0);
    // Topological order: dependencies execute before dependents.
    final ordered = <int>[];
    final visited = <int>{};
    void visit(int id) {
      if (!visited.add(id)) return;
      final entry = modules.values.firstWhere((e) => e.id == id);
      for (final dep in entry.deps) {
        visit(dep.depId);
      }
      ordered.add(id);
    }

    visit(entryId);
    final out = StringBuffer('var __mods = {};\n');
    for (final id in ordered) {
      final entry = modules.values.firstWhere((e) => e.id == id);
      final params = <String>[];
      final args = <String>[];
      for (final dep in entry.deps) {
        for (final b in dep.bindings) {
          params.add(b.local);
          args.add(
            b.imported == '*'
                ? '__mods[${dep.depId}]'
                : '__mods[${dep.depId}][${jsonEncode(b.imported)}]',
          );
        }
      }
      final ret = entry.mod.exports
          .map((e) => '${jsonEncode(e.exported)}: ${e.local}')
          .join(',');
      out.writeln(
        '__mods[$id] = (function(${params.join(',')}){ var __exports = {}; '
        '${entry.mod.code}\n; Object.assign(__exports, {$ret}); '
        'return __exports; })(${args.join(',')});',
      );
    }
    out.writeln(
      'var __engine = __mods[$entryId].default || __mods[$entryId];',
    );
    final bundle = out.toString();
    _bundleCache[engineUrl] = bundle;
    return bundle;
  }

  // ---------- rule resolution ----------

  static bool looksLikeEngine(String text) =>
      text.contains('homeVod') &&
      (text.contains('function init') || text.contains('init:'));
  static bool looksLikeRule(String text) =>
      text.contains('var rule') || text.contains('一级');

  /// Returns (engineUrl, initArgumentJs) for a site.
  Future<({String engineUrl, String initArgJs})> _resolveSite(
    TvboxSite site, {
    bool force = false,
  }) async {
    final apiUrl = resolveRelative(site.api, site.baseUrl);
    if (!apiUrl.startsWith('http')) {
      throw Exception(
        'JS 站点「${site.name}」的 api 是相对路径（${site.api}），'
        '但配置没有来源 URL 无法解析，请用配置链接重新导入',
      );
    }
    final apiText = await fetchText(apiUrl, force: force);
    if (looksLikeRule(apiText) && !looksLikeEngine(apiText)) {
      // api is the rule itself; find an engine next to it, else fallback.
      final sibling =
          '${apiUrl.substring(0, apiUrl.lastIndexOf('/') + 1)}drpy2.min.js';
      var engineUrl = fallbackEngineUrl;
      try {
        final siblingText = await fetchText(sibling, force: force);
        if (looksLikeEngine(siblingText)) engineUrl = sibling;
      } catch (_) {}
      return (engineUrl: engineUrl, initArgJs: jsonEncode(apiText));
    }
    if (!looksLikeEngine(apiText)) {
      throw Exception('JS 站点「${site.name}」的 api 不是可识别的 drpy 引擎文件');
    }
    final ext = site.ext.trim();
    if (ext.isEmpty) {
      throw Exception('JS 站点「${site.name}」没有 ext 规则，无法运行');
    }
    if (ext.startsWith('{')) {
      // ext is a params object for the engine/rule.
      return (engineUrl: apiUrl, initArgJs: ext);
    }
    if (ext.contains('var rule')) {
      return (engineUrl: apiUrl, initArgJs: jsonEncode(ext));
    }
    if (ext.startsWith('**')) {
      try {
        final decoded = utf8.decode(base64Decode(ext.substring(2).trim()));
        return (engineUrl: apiUrl, initArgJs: jsonEncode(decoded));
      } catch (_) {
        throw Exception('JS 站点「${site.name}」的 ext 规则 Base64 解码失败');
      }
    }
    final extUrl = resolveRelative(ext, site.baseUrl);
    if (!extUrl.startsWith('http')) {
      throw Exception(
        'JS 站点「${site.name}」的 ext 规则是相对路径（$ext），'
        '但配置没有来源 URL 无法解析，请用配置链接重新导入',
      );
    }
    if (extUrl.contains('?')) {
      // ?type=url&params=... semantics: let the engine fetch it itself.
      return (engineUrl: apiUrl, initArgJs: jsonEncode(extUrl));
    }
    final ruleText = await fetchText(extUrl, force: force);
    return (engineUrl: apiUrl, initArgJs: jsonEncode(ruleText));
  }

  // ---------- execution ----------

  Future<String> _runNative(String script, Duration timeout) async {
    if (_runner != null) return _runner(script, timeout);
    try {
      final result = await _channel
          .invokeMethod<String>('run', {
            'script': script,
            'timeoutMs': timeout.inMilliseconds,
          })
          .timeout(timeout + const Duration(seconds: 5));
      return result ?? '';
    } on MissingPluginException {
      throw Exception('JS 引擎只在 iOS 版可用（JavaScriptCore 桥未注册）');
    } on TimeoutException {
      throw Exception('JS 站点执行超时（${timeout.inSeconds} 秒），已熔断，请换站点重试');
    } on PlatformException catch (e) {
      throw Exception('JS 引擎执行失败：${e.message ?? e.code}');
    }
  }

  Future<Object?> _call(
    TvboxSite site,
    String action,
    List<Object?> args, {
    Duration timeout = const Duration(seconds: 45),
    bool force = false,
  }) async {
    final resolved = await _resolveSite(site, force: force);
    final bundle = await _buildBundle(resolved.engineUrl, force: force);
    final driver =
        '''
var __omniOut;
try {
  if (!__engine || typeof __engine.init !== 'function') throw new Error('drpy 引擎加载失败');
  __engine.init(${resolved.initArgJs});
  var __r = __engine[${jsonEncode(action)}].apply(null, ${jsonEncode(args)});
  if (typeof __r !== 'string') __r = JSON.stringify(__r);
  __omniOut = JSON.stringify({ok: true, result: __r});
} catch (e) {
  __omniOut = JSON.stringify({ok: false, error: String((e && e.message) || e)});
}
__omniOut;
''';
    final raw = await _runNative(
      '$jsSpiderPrelude\n$bundle\n$driver',
      timeout,
    );
    Object? envelope;
    try {
      envelope = jsonDecode(raw);
    } catch (_) {
      throw Exception('JS 站点「${site.name}」返回了无法解析的结果');
    }
    if (envelope is! Map) {
      throw Exception('JS 站点「${site.name}」返回了无法解析的结果');
    }
    if (envelope['ok'] != true) {
      throw Exception(
        'JS 站点「${site.name}」执行失败：${envelope['error'] ?? '未知错误'}',
      );
    }
    final result = envelope['result'];
    if (result is String) {
      if (result.trim().isEmpty) return null;
      try {
        return jsonDecode(result);
      } catch (_) {
        return result;
      }
    }
    return result;
  }

  // ---------- result parsing ----------

  static TvboxVod vodFromJson(Map<String, dynamic> e, TvboxSite site) {
    return TvboxVod(
      id: '${e['vod_id'] ?? ''}',
      name: '${e['vod_name'] ?? ''}',
      pic: '${e['vod_pic'] ?? ''}',
      remarks: '${e['vod_remarks'] ?? ''}',
      year: '${e['vod_year'] ?? ''}',
      area: '${e['vod_area'] ?? ''}',
      actor: '${e['vod_actor'] ?? ''}',
      director: '${e['vod_director'] ?? ''}',
      content: '${e['vod_content'] ?? ''}'
          .replaceAll(RegExp(r'<[^>]+>'), '')
          .trim(),
      typeName: '${e['type_name'] ?? ''}',
      siteKey: site.key,
      siteName: site.name,
      playGroups: TvboxService.parsePlayGroups(
        '${e['vod_play_from'] ?? ''}',
        '${e['vod_play_url'] ?? ''}',
      ),
    );
  }

  static List<TvboxVod> vodListFromResult(Object? result, TvboxSite site) {
    final list = result is Map ? result['list'] : null;
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((e) => vodFromJson(Map<String, dynamic>.from(e), site))
        .where((v) => v.id.isNotEmpty && v.name.isNotEmpty)
        .toList();
  }

  static JsPlayResult playFromResult(Object? result) {
    if (result is String && result.startsWith('http')) {
      return JsPlayResult(url: result, parse: 0);
    }
    if (result is! Map) {
      throw Exception('JS 站点播放解析没有返回地址');
    }
    final url = '${result['url'] ?? ''}';
    if (!url.startsWith('http')) {
      throw Exception('JS 站点播放解析没有返回可播放地址');
    }
    var headers = <String, String>{};
    final rawHeader = result['header'] ?? result['headers'];
    if (rawHeader is Map) {
      headers = rawHeader.map((k, v) => MapEntry('$k', '$v'));
    } else if (rawHeader is String && rawHeader.trim().startsWith('{')) {
      try {
        final decoded = jsonDecode(rawHeader);
        if (decoded is Map) {
          headers = decoded.map((k, v) => MapEntry('$k', '$v'));
        }
      } catch (_) {}
    }
    return JsPlayResult(
      url: url,
      parse: int.tryParse('${result['parse'] ?? 1}') ?? 1,
      jx: int.tryParse('${result['jx'] ?? 0}') ?? 0,
      headers: headers,
    );
  }

  // ---------- public API ----------

  Future<List<TvboxCategory>> categories(TvboxSite site) async {
    final result = await _call(site, 'home', [true]);
    final list = result is Map ? result['class'] : null;
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map(
          (e) => TvboxCategory(
            id: '${e['type_id'] ?? ''}',
            name: '${e['type_name'] ?? ''}',
          ),
        )
        .where((c) => c.id.isNotEmpty && c.name.isNotEmpty)
        .toList();
  }

  /// 首页推荐 (homeVod). May be empty for rules without 推荐.
  Future<List<TvboxVod>> homeVods(TvboxSite site) async {
    final result = await _call(site, 'homeVod', const []);
    return vodListFromResult(result, site);
  }

  Future<List<TvboxVod>> category(
    TvboxSite site,
    String typeId, {
    int page = 1,
  }) async {
    final result = await _call(site, 'category', [typeId, page, true, {}]);
    return vodListFromResult(result, site);
  }

  Future<List<TvboxVod>> search(
    TvboxSite site,
    String keyword, {
    int page = 1,
  }) async {
    final result = await _call(site, 'search', [keyword, false, page]);
    return vodListFromResult(result, site);
  }

  Future<TvboxVod?> detail(TvboxSite site, String vodId) async {
    final result = await _call(site, 'detail', [vodId]);
    final vods = vodListFromResult(result, site);
    return vods.isEmpty ? null : vods.first;
  }

  Future<JsPlayResult> play(TvboxSite site, String flag, String id) async {
    final result = await _call(site, 'play', [flag, id, const []]);
    return playFromResult(result);
  }
}
