import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// CatPawOpen （猫爪源） support.
///
/// A CatPaw source is a Node/Fastify bundle: the user pastes the
/// `index.js.md5` address, the shell downloads `index.js` (same
/// directory) plus the optional `index.config.js`, verifies the MD5,
/// and runs the bundle in the embedded Node runtime. The bundle then
/// serves a local HTTP API on 127.0.0.1 (first free port from 9988):
///
///   GET /config                       -> {video:{sites:[...]}}
///   POST {api}/init    {}
///   POST {api}/home    {} -> {class:[...], filters:{...}}
///   POST {api}/category {id,page,filter,filters:{...}}
///   POST {api}/detail  {id}
///   POST {api}/play    {flag,id}
///   POST {api}/search  {wd,page}
/// (Fastify spiders register POST only; GET returns 404.)
///
/// The configuration centre (net-disk cookies etc.) is the bundle's
/// website plugin page: current bundles mount it under `/website/`
/// (root `/` 404s), older ones served it at the root. The shell
/// probes the candidate paths and opens the first HTML page.
///
/// The embedded Node runtime can only be started once per app run, so
/// switching to a different source only takes effect after a full app
/// restart. The selected source is persisted; the next launch starts
/// the selected one. [CatpawService.ensureStarted] enforces this and
/// throws a [CatpawException] with `needsRestart` when a different
/// source is already running.

class CatpawException implements Exception {
  const CatpawException(this.message, {this.needsRestart = false});

  final String message;

  /// True when the embedded Node is already running another source
  /// (or a previous start attempt did not come up): the only way
  /// forward is a full app restart.
  final bool needsRestart;

  @override
  String toString() => message;
}

/// One imported CatPaw source. Persisted by AppState (like WeBox
/// sources); the downloaded bundle lives in
/// `<documents>/catpaw/<id>/`.
class CatpawSource {
  const CatpawSource({
    required this.id,
    required this.name,
    required this.md5Url,
    required this.addedAt,
  });

  final String id;
  final String name;

  /// Canonical `index.js.md5` address (derived when the user pasted
  /// the `index.js` address instead).
  final String md5Url;
  final DateTime addedAt;

  CatpawSource copyWith({String? name, DateTime? addedAt}) => CatpawSource(
    id: id,
    name: name ?? this.name,
    md5Url: md5Url,
    addedAt: addedAt ?? this.addedAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'md5Url': md5Url,
    'addedAt': addedAt.toIso8601String(),
  };

  factory CatpawSource.fromJson(Map<String, dynamic> j) => CatpawSource(
    id: '${j['id'] ?? ''}',
    name: '${j['name'] ?? ''}',
    md5Url: '${j['md5Url'] ?? ''}',
    addedAt:
        DateTime.tryParse('${j['addedAt'] ?? ''}') ??
        DateTime.fromMillisecondsSinceEpoch(
          j['addedAt'] is num ? (j['addedAt'] as num).toInt() : 0,
        ),
  );
}

/// Addresses derived from whatever the user pasted.
class CatpawUrls {
  const CatpawUrls({
    required this.md5Url,
    required this.scriptUrl,
    required this.configUrl,
    required this.inputWasMd5,
  });

  final String md5Url;
  final String scriptUrl;
  final String configUrl;

  /// The user pasted the `.md5` address itself, so the MD5 file must
  /// exist and match. When they pasted `index.js`, the sibling `.md5`
  /// is verified when present but its absence is tolerated.
  final bool inputWasMd5;
}

/// One site inside a running CatPaw bundle (`/config` entry).
class CatpawSite {
  const CatpawSite({
    required this.key,
    required this.name,
    required this.api,
    this.type = 3,
    this.indexs,
    this.searchableFlag,
  });

  final String key;
  final String name;

  /// Site API base, usually a path like `/spider/<key>/3` on the
  /// local service; an absolute URL is also accepted.
  final String api;
  final int type;

  /// CatPaw protocol: `indexs: 1` marks a discovery/index site
  /// (e.g. 豆瓣首页） whose items have no playable detail — tapping
  /// an item jumps to an aggregate search by title instead.
  final int? indexs;

  /// Explicit `searchable` flag from `/config`, when present.
  final bool? searchableFlag;

  bool get isIndex => indexs == 1;

  /// Eligible for aggregate search: every normal site unless the
  /// config explicitly disables search; index sites never are.
  bool get searchable => !isIndex && searchableFlag != false;
}

class CatpawCategory {
  const CatpawCategory({required this.id, required this.name, this.flag});
  final String id;
  final String name;
  final int? flag;
}

class CatpawFilterOption {
  const CatpawFilterOption({required this.name, required this.value});
  final String name;
  final String value;
}

class CatpawFilterGroup {
  const CatpawFilterGroup({
    required this.key,
    required this.name,
    required this.options,
  });
  final String key;
  final String name;
  final List<CatpawFilterOption> options;
}

class CatpawEpisode {
  const CatpawEpisode({required this.name, required this.id});

  final String name;

  /// Episode id handed to `/play` as `id`. May be a `push://...`
  /// share link for net-disk sites; it is passed through untouched.
  final String id;

  bool get isPush => id.startsWith('push://');
}

class CatpawPlayGroup {
  const CatpawPlayGroup({required this.from, required this.episodes});

  /// Line name, handed to `/play` as `flag`.
  final String from;
  final List<CatpawEpisode> episodes;
}

class CatpawVod {
  const CatpawVod({
    required this.id,
    required this.name,
    this.pic = '',
    this.remarks = '',
    this.year = '',
    this.area = '',
    this.actor = '',
    this.director = '',
    this.content = '',
    this.typeName = '',
    this.tag = '',
    this.siteKey = '',
    this.siteName = '',
    this.playGroups = const [],
    this.toast,
  });

  /// May be a `push://...` share link; pass to `/detail` untouched.
  final String id;
  final String name;
  final String pic;
  final String remarks;
  final String year;
  final String area;
  final String actor;
  final String director;
  final String content;
  final String typeName;

  /// `vod_tag` when present (e.g. folder/file on net-disk sites).
  final String tag;
  final String siteKey;
  final String siteName;
  final List<CatpawPlayGroup> playGroups;

  /// Toast carried by the detail response, when present.
  final String? toast;

  CatpawVod copyWith({String? toast}) => CatpawVod(
    id: id,
    name: name,
    pic: pic,
    remarks: remarks,
    year: year,
    area: area,
    actor: actor,
    director: director,
    content: content,
    typeName: typeName,
    tag: tag,
    siteKey: siteKey,
    siteName: siteName,
    playGroups: playGroups,
    toast: toast ?? this.toast,
  );

  bool get isPush => id.startsWith('push://');
}

class CatpawHome {
  const CatpawHome({
    this.categories = const [],
    this.filters = const {},
    this.list = const [],
    this.toast,
  });

  final List<CatpawCategory> categories;

  /// Filter groups keyed by category id.
  final Map<String, List<CatpawFilterGroup>> filters;

  /// Recommended items when the site returns them with `/home`.
  final List<CatpawVod> list;
  final String? toast;
}

class CatpawPage {
  const CatpawPage({
    required this.vods,
    this.page = 1,
    this.pageCount = 1,
    this.total = 0,
    this.filters = const [],
    this.toast,
  });

  final List<CatpawVod> vods;
  final int page;
  final int pageCount;
  final int total;

  /// Filter groups echoed back by `/category` (may be empty).
  final List<CatpawFilterGroup> filters;
  final String? toast;

  bool get hasMore => page < pageCount;
}

class CatpawSearchResult {
  const CatpawSearchResult({
    required this.vods,
    this.errors = const [],
    this.toast,
  });

  final List<CatpawVod> vods;

  /// Per-site failures, `站点名：原因`.
  final List<String> errors;
  final String? toast;
}

class CatpawPlayOption {
  const CatpawPlayOption({required this.name, required this.url});
  final String name;
  final String url;

  bool get isPush => url.startsWith('push://');
  bool get isHttp => url.startsWith('http://') || url.startsWith('https://');
  bool get isHls => url.split('?').first.toLowerCase().endsWith('.m3u8');
}

class CatpawPlayResult {
  const CatpawPlayResult({
    required this.options,
    this.headers = const {},
    this.toast,
    this.parse = 0,
    this.extra = const {},
  });

  final List<CatpawPlayOption> options;

  /// Headers the player must send with the stream request.
  final Map<String, String> headers;
  final String? toast;

  /// `parse: 1` means the URL is a play page needing sniffing; most
  /// CatPaw sites return a direct (often 127.0.0.1 proxy) URL with
  /// `parse: 0`.
  final int parse;
  final Map<String, dynamic> extra;
}

/// A running CatPaw bundle: which source, on which local port, with
/// the sites its `/config` reported.
class CatpawSession {
  CatpawSession({
    required this.sourceId,
    required this.port,
    required this.sites,
  });

  final String sourceId;
  final int port;
  List<CatpawSite> sites;

  String get baseUrl => 'http://127.0.0.1:$port';

  /// Candidate paths for the configuration centre page. Bundles
  /// differ: some serve the page at the root `/` (browser-verified
  /// on device), current ones mount the website plugin under
  /// `/website/` (root 404s; its APIs live at
  /// `/website/<service>/...`). The shell probes in this order and
  /// opens the first path that answers with HTML.
  static const configCenterPaths = ['/', '/website/', '/website'];

  /// Probed configuration centre URL, cached once resolved.
  String? resolvedConfigCenterUrl;

  /// Configuration centre web page (net-disk cookies live here).
  /// Defaults to the current-bundle `/website/` path until
  /// [CatpawService.resolveConfigCenterUrl] probes the service.
  String get configCenterUrl =>
      resolvedConfigCenterUrl ?? '$baseUrl/website/';
}

class CatpawService {
  CatpawService({
    http.Client? client,
    Future<Directory> Function()? documentsDir,
    Future<void> Function(String scriptPath, String workDir)? nativeStarter,
    this.startTimeout = const Duration(seconds: 45),
  }) : _client = client ?? http.Client(),
       _documentsDir = documentsDir ?? getApplicationDocumentsDirectory,
       _nativeStarter = nativeStarter;

  final http.Client _client;
  final Future<Directory> Function() _documentsDir;
  final Future<void> Function(String scriptPath, String workDir)?
  _nativeStarter;

  /// How long to probe 127.0.0.1:9988..9998 for `/config` after the
  /// native start call before giving up.
  final Duration startTimeout;

  static const _channel = MethodChannel('omniverse/catpaw');
  static const firstPort = 9988;
  static const lastPort = 9998;
  static const maxScriptBytes = 64 * 1024 * 1024;
  static const maxConfigBytes = 8 * 1024 * 1024;

  static const _downloadHeaders = {
    'User-Agent':
        'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) '
        'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 '
        'Mobile/15E148 Safari/604.1',
  };

  CatpawSession? _session;

  /// Source the embedded Node was started with (set as soon as the
  /// native start is invoked, even if probing later fails: the Node
  /// may still be running that bundle).
  String? _startedSourceId;
  Future<CatpawSession>? _starting;
  String? _startingSourceId;
  final Set<String> _initAttempted = {};

  /// Short-lived search cache (site key + keyword + page): repeat
  /// searches and aggregate re-runs answer instantly instead of
  /// re-hitting every spider. Cleared when a new session starts.
  final Map<String, ({DateTime at, CatpawPage page})> _searchCache = {};
  static const _searchCacheTtl = Duration(minutes: 5);

  CatpawSession? get session => _session;
  String? get runningSourceId => _session?.sourceId;
  String? get startedSourceId => _startedSourceId;
  int? get port => _session?.port;
  String? get baseUrl => _session?.baseUrl;
  String? get configCenterUrl => _session?.configCenterUrl;

  bool isRunning(String sourceId) => _session?.sourceId == sourceId;

  /// Probe the running bundle for its configuration centre page
  /// and cache the first candidate path that answers with HTML.
  /// Falls back to the default `/website/` URL when nothing
  /// answers (the WebView then shows whatever the bundle returns).
  Future<String> resolveConfigCenterUrl(CatpawSession session) async {
    final cached = session.resolvedConfigCenterUrl;
    if (cached != null) return cached;
    // Two rounds: the website routes may lag `/config` by a beat
    // right after the bundle starts.
    for (var round = 0; round < 2; round++) {
      if (round > 0) {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      for (final path in CatpawSession.configCenterPaths) {
        final url = '${session.baseUrl}$path';
        try {
          final resp = await _client
              .get(Uri.parse(url))
              .timeout(const Duration(seconds: 5));
          final type = resp.headers['content-type'] ?? '';
          final body = resp.body.trimLeft().toLowerCase();
          if (resp.statusCode == 200 &&
              (type.contains('text/html') ||
                  body.startsWith('<!doctype html') ||
                  body.startsWith('<html'))) {
            session.resolvedConfigCenterUrl = url;
            return url;
          }
        } catch (_) {
          // Try the next candidate path.
        }
      }
    }
    return session.configCenterUrl;
  }

  /// Whether selecting [source] now can only take effect after a
  /// full app restart.
  bool needsRestartFor(CatpawSource source) =>
      _startedSourceId != null && _startedSourceId != source.id ||
      (_startedSourceId == source.id &&
          _session == null &&
          _starting == null);

  // ---- address derivation -------------------------------------------

  /// Derive the md5/script/config addresses from a pasted
  /// `index.js.md5` address, an `index.js` address, or a directory
  /// address containing them.
  static CatpawUrls deriveUrls(String input) {
    final text = input.trim();
    if (text.isEmpty) {
      throw const CatpawException('请粘贴 index.js.md5 或 index.js 地址');
    }
    final uri = Uri.tryParse(text);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw const CatpawException(
        '地址不对：请粘贴 http(s) 开头的 index.js.md5 或 index.js 地址',
      );
    }
    final clean = uri.removeFragment();
    final segments = clean.pathSegments.where((s) => s.isNotEmpty).toList();
    final last = segments.isEmpty ? '' : segments.last;
    final lower = last.toLowerCase();
    if (lower.endsWith('.config.js')) {
      throw const CatpawException(
        '这是 index.config.js 配置文件地址，请粘贴同目录的 index.js.md5 或 index.js 地址',
      );
    }
    final List<String> dir;
    final String scriptName;
    final bool inputWasMd5;
    if (lower.endsWith('.md5')) {
      inputWasMd5 = true;
      dir = segments.sublist(0, segments.length - 1);
      var base = last.substring(0, last.length - 4);
      if (!base.toLowerCase().endsWith('.js')) base = '$base.js';
      scriptName = base;
    } else if (lower.endsWith('.js')) {
      inputWasMd5 = false;
      dir = segments.sublist(0, segments.length - 1);
      scriptName = last;
    } else {
      // Directory address (or bare host): the bundle lives inside.
      inputWasMd5 = false;
      dir = segments;
      scriptName = 'index.js';
    }
    final configName = scriptName.toLowerCase() == 'index.js'
        ? 'index.config.js'
        : '${scriptName.substring(0, scriptName.length - 3)}.config.js';
    String build(String name) =>
        clean.replace(pathSegments: [...dir, name]).toString();
    return CatpawUrls(
      md5Url: build('$scriptName.md5'),
      scriptUrl: build(scriptName),
      configUrl: build(configName),
      inputWasMd5: inputWasMd5,
    );
  }

  /// Stable id for a source address (re-importing the same address
  /// updates the same source instead of duplicating it).
  static String sourceIdFor(String md5Url) =>
      md5.convert(utf8.encode(md5Url)).toString().substring(0, 16);

  /// Display name guessed from the address, e.g.
  /// `example.com/catpaw` or just the host.
  static String deriveName(String md5Url) {
    final uri = Uri.tryParse(md5Url);
    if (uri == null || uri.host.isEmpty) return '猫爪源';
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.length >= 2) return '${uri.host}/${segments[segments.length - 2]}';
    return uri.host;
  }

  /// First 32-hex token in an `.md5` file body, lower-cased.
  static String? extractMd5(String body) {
    final match = RegExp(r'[0-9a-fA-F]{32}').firstMatch(body);
    return match?.group(0)?.toLowerCase();
  }

  // ---- import / on-disk bundle --------------------------------------

  Future<Directory> _sourceDir(String sourceId) async {
    // Ids come from our own hash, but a restored backup could carry
    // anything; never let it escape the catpaw directory.
    final safe = sourceId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final docs = await _documentsDir();
    return Directory('${docs.path}/catpaw/$safe');
  }

  Future<List<int>> _download(
    String url, {
    required String what,
    required int maxBytes,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    http.Response res;
    try {
      res = await _client
          .get(Uri.parse(url), headers: _downloadHeaders)
          .timeout(timeout);
    } on TimeoutException {
      throw CatpawException('下载$what超时，检查网络后重试');
    } catch (e) {
      if (e is CatpawException) rethrow;
      throw CatpawException('下载$what失败：$e');
    }
    if (res.statusCode != 200) {
      throw CatpawException('下载$what失败：HTTP ${res.statusCode}');
    }
    if (res.bodyBytes.length > maxBytes) {
      throw CatpawException('$what过大（>${maxBytes ~/ 1024 ~/ 1024}MB），已拒绝');
    }
    return res.bodyBytes;
  }

  /// Download `index.js`, verifying it against the sibling `.md5`
  /// when [requireMd5] or when the md5 file is reachable.
  Future<List<int>> _downloadScript(
    CatpawUrls urls, {
    required bool requireMd5,
  }) async {
    String? expected;
    try {
      final md5Bytes = await _download(
        urls.md5Url,
        what: ' index.js.md5',
        maxBytes: 64 * 1024,
        timeout: const Duration(seconds: 25),
      );
      expected = extractMd5(utf8.decode(md5Bytes, allowMalformed: true));
      if (expected == null && requireMd5) {
        throw const CatpawException(
          'index.js.md5 内容里没有有效的 MD5 值，源地址可能不对',
        );
      }
    } on CatpawException {
      if (requireMd5) rethrow;
      expected = null;
    }
    final script = await _download(
      urls.scriptUrl,
      what: ' index.js',
      maxBytes: maxScriptBytes,
    );
    if (script.isEmpty) {
      throw const CatpawException('下载到的 index.js 是空文件，源地址可能不对');
    }
    if (expected != null) {
      final actual = md5.convert(script).toString();
      if (actual != expected) {
        throw const CatpawException(
          'index.js 的 MD5 校验不通过（文件与 index.js.md5 不一致），已放弃导入，请确认源地址或稍后重试',
        );
      }
    }
    return script;
  }

  /// Optional `index.config.js`; null when the source ships none.
  Future<List<int>?> _downloadConfig(CatpawUrls urls) async {
    try {
      return await _download(
        urls.configUrl,
        what: ' index.config.js',
        maxBytes: maxConfigBytes,
        timeout: const Duration(seconds: 12),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeAtomic(File file, List<int> bytes) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(file.path);
  }

  /// Import a source from a pasted md5 / index.js / directory
  /// address: download + verify the bundle into
  /// `documents/catpaw/<id>/` and return the source record. The
  /// caller persists it (AppState.addCatpawSource).
  Future<CatpawSource> importInput(String input, {String? name}) async {
    final urls = deriveUrls(input);
    final script = await _downloadScript(
      urls,
      requireMd5: urls.inputWasMd5,
    );
    final config = await _downloadConfig(urls);
    final id = sourceIdFor(urls.md5Url);
    final dir = await _sourceDir(id);
    await _writeAtomic(File('${dir.path}/index.js'), script);
    if (config != null) {
      // Keep an existing index.config.js: the configuration centre
      // may have written user cookies into the local copy, and a
      // re-import must not wipe them.
      final configFile = File('${dir.path}/index.config.js');
      if (!await configFile.exists()) {
        await _writeAtomic(configFile, config);
      }
    }
    final trimmedName = name?.trim() ?? '';
    return CatpawSource(
      id: id,
      name: trimmedName.isEmpty ? deriveName(urls.md5Url) : trimmedName,
      md5Url: urls.md5Url,
      addedAt: DateTime.now(),
    );
  }

  /// Make sure the bundle files for [source] are on disk before
  /// starting Node. Re-downloads when missing (e.g. after a backup
  /// restore on a new device) and, when a local copy exists, checks
  /// the remote md5 for an update first (best effort: offline keeps
  /// the local copy).
  Future<({String scriptPath, String workDir})> _ensureFiles(
    CatpawSource source,
  ) async {
    final dir = await _sourceDir(source.id);
    final scriptFile = File('${dir.path}/index.js');
    final urls = deriveUrls(source.md5Url);
    if (await scriptFile.exists()) {
      try {
        final md5Bytes = await _download(
          urls.md5Url,
          what: ' index.js.md5',
          maxBytes: 64 * 1024,
          timeout: const Duration(seconds: 5),
        );
        final expected = extractMd5(
          utf8.decode(md5Bytes, allowMalformed: true),
        );
        final local = await scriptFile.readAsBytes();
        if (expected != null && md5.convert(local).toString() != expected) {
          final script = await _downloadScript(urls, requireMd5: true);
          await _writeAtomic(scriptFile, script);
        }
      } catch (_) {
        // Offline / md5 endpoint gone: run the local copy as-is.
      }
    } else {
      final script = await _downloadScript(urls, requireMd5: false);
      await _writeAtomic(scriptFile, script);
    }
    final configFile = File('${dir.path}/index.config.js');
    if (!await configFile.exists()) {
      final config = await _downloadConfig(urls);
      if (config != null) await _writeAtomic(configFile, config);
    }
    return (scriptPath: scriptFile.path, workDir: dir.path);
  }

  /// Delete a source's downloaded bundle. Skipped (returns false)
  /// while that source is the running one: Node may still write
  /// configuration into its work directory.
  Future<bool> deleteFiles(CatpawSource source) async {
    if (_startedSourceId == source.id) return false;
    try {
      final dir = await _sourceDir(source.id);
      if (await dir.exists()) await dir.delete(recursive: true);
      return true;
    } catch (_) {
      return false;
    }
  }

  // ---- start / probe -------------------------------------------------

  /// Start the embedded Node with [source] (once per app run) and
  /// wait for its `/config` to answer on 127.0.0.1:9988..9998.
  ///
  /// Calling again with the running source returns the live session.
  /// Calling with a different source after Node has started throws
  /// [CatpawException] with `needsRestart`: persist the selection
  /// and let the next app launch start it.
  Future<CatpawSession> ensureStarted(CatpawSource source) async {
    final live = _session;
    if (live != null && live.sourceId == source.id) return live;
    final starting = _starting;
    if (starting != null) {
      final startingSourceId = _startingSourceId;
      Object? startError;
      try {
        await starting;
      } catch (e) {
        startError = e;
      }
      // A failed start for this same source must not be retried
      // in-process (Node may be half-started); report it as-is.
      if (startError != null && startingSourceId == source.id) {
        throw startError;
      }
      return ensureStarted(source);
    }
    if (_startedSourceId != null) {
      throw CatpawException(
        _startedSourceId == source.id
            ? '猫爪服务上次启动没有成功响应，内嵌 Node 只能启动一次，请完全退出并重启 App 后重试'
            : '猫爪服务正在运行其他源，内嵌 Node 只能启动一次。已保存你的选择，完全退出并重启 App 后将使用「${source.name}」',
        needsRestart: true,
      );
    }
    final future = _start(source);
    _starting = future;
    _startingSourceId = source.id;
    try {
      return await future;
    } finally {
      if (identical(_starting, future)) {
        _starting = null;
        _startingSourceId = null;
      }
    }
  }

  Future<CatpawSession> _start(CatpawSource source) async {
    final files = await _ensureFiles(source);
    _startedSourceId = source.id;
    Object? nativeError;
    try {
      if (_nativeStarter != null) {
        await _nativeStarter(files.scriptPath, files.workDir);
      } else {
        await _channel.invokeMethod<String>('start', {
          'scriptPath': files.scriptPath,
          'workDir': files.workDir,
        });
      }
    } on MissingPluginException {
      // No native bridge in this build: nothing was started, so a
      // later attempt (other build) is not blocked.
      _startedSourceId = null;
      throw const CatpawException(
        '当前版本没有内嵌 Node 运行时（猫爪源只在带原生桥的 iOS 版可用）',
      );
    } catch (e) {
      // The native side may have started Node before reporting an
      // error; probe the ports before declaring failure.
      nativeError = e;
    }
    final deadline = DateTime.now().add(startTimeout);
    while (true) {
      for (var p = firstPort; p <= lastPort; p++) {
        final sites = await _probeConfig(p);
        if (sites != null) {
          final session = CatpawSession(
            sourceId: source.id,
            port: p,
            sites: sites,
          );
          _session = session;
          _initAttempted.clear();
          return session;
        }
      }
      if (DateTime.now().isAfter(deadline)) break;
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    var logTail = '';
    try {
      final status = await _channel.invokeMapMethod<String, dynamic>('status');
      final tail = '${status?['logTail'] ?? ''}'.trim();
      if (tail.isNotEmpty) {
        logTail = '\nNode 日志（尾部）：\n'
            '${tail.length > 1200 ? tail.substring(tail.length - 1200) : tail}';
      }
    } catch (_) {}
    throw CatpawException(
      '猫爪服务启动后 ${startTimeout.inSeconds} 秒内没有在 '
      '127.0.0.1:$firstPort..$lastPort 响应 /config'
      '${nativeError == null ? '' : '（原生启动报错：$nativeError）'}。'
      '源脚本可能有问题或需要先在配置中心填网盘 Cookie；'
      '内嵌 Node 只能启动一次，请完全退出并重启 App 后重试$logTail',
      needsRestart: true,
    );
  }

  /// One `/config` probe; null when nothing CatPaw-shaped answers.
  Future<List<CatpawSite>?> _probeConfig(int port) async {
    try {
      final res = await _client
          .get(Uri.parse('http://127.0.0.1:$port/config'))
          .timeout(const Duration(milliseconds: 700));
      if (res.statusCode != 200) return null;
      return parseConfigSites(
        jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true)),
      );
    } catch (_) {
      return null;
    }
  }

  /// Re-read `/config` from the running service (sites can change
  /// after the configuration centre is filled in).
  Future<List<CatpawSite>> refreshConfig() async {
    final live = _requireSession();
    final map = await _getJson(
      Uri.parse('${live.baseUrl}/config'),
      timeout: const Duration(seconds: 15),
    );
    live.sites = parseConfigSites(map);
    // Cookies may have changed in the configuration centre:
    // cached searches (e.g. empty net-disk results) must not stick.
    _searchCache.clear();
    return live.sites;
  }

  CatpawSession _requireSession() {
    final live = _session;
    if (live == null) {
      throw const CatpawException('猫爪服务还没有启动，请先进入猫爪源页面启动');
    }
    return live;
  }

  static int? _intOf(Object? v) =>
      v is num ? v.toInt() : int.tryParse('${v ?? ''}');

  // ---- parsing (static, unit-tested) --------------------------------

  /// Parse `/config` into sites. Throws [FormatException] when the
  /// payload is not a CatPaw config at all (used by the port probe
  /// to skip unrelated local services).
  static List<CatpawSite> parseConfigSites(Object? decoded) {
    if (decoded is! Map) {
      throw const FormatException('config 不是 JSON 对象');
    }
    final video = decoded['video'];
    if (video is! Map) {
      throw const FormatException('config 缺少 video');
    }
    final rawSites = video['sites'];
    if (rawSites is! List) {
      throw const FormatException('config 缺少 video.sites');
    }
    final sites = <CatpawSite>[];
    final seen = <String>{};
    for (final raw in rawSites.whereType<Map>()) {
      final j = Map<String, dynamic>.from(raw);
      final key = '${j['key'] ?? ''}';
      final api = '${j['api'] ?? ''}';
      if (key.isEmpty || api.isEmpty || !seen.add(key)) continue;
      final type = _intOf(j['type']) ?? 3;
      // Only type 3 (spider) sites speak the home/category/detail
      // protocol; anything else in the list is not browsable here.
      if (type != 3) continue;
      final indexsRaw = j['indexs'];
      final searchableRaw = j['searchable'];
      sites.add(
        CatpawSite(
          key: key,
          name: '${j['name'] ?? key}',
          api: api,
          type: type,
          indexs: indexsRaw is bool ? (indexsRaw ? 1 : 0) : _intOf(indexsRaw),
          searchableFlag: searchableRaw is bool
              ? searchableRaw
              : (_intOf(searchableRaw) == null
                    ? null
                    : _intOf(searchableRaw) != 0),
        ),
      );
    }
    return sites;
  }

  /// Toast message carried by a response `action`, when present:
  /// `{action:{action:'toast',message:'...'}}`,
  /// `{action:'toast',message:'...'}` or `{toast:'...'}`.
  static String? extractToast(Map<String, dynamic> map) {
    String? pick(Map<dynamic, dynamic> m) {
      for (final k in ['message', 'msg', 'content', 'text']) {
        final v = m[k]?.toString().trim() ?? '';
        if (v.isNotEmpty) return v;
      }
      return null;
    }

    final action = map['action'];
    if (action is Map) {
      final kind = '${action['action'] ?? action['type'] ?? ''}';
      if (kind.isEmpty || kind == 'toast') {
        final msg = pick(action);
        if (msg != null) return msg;
      }
    } else if (action is String) {
      if (action == 'toast') {
        final msg = pick(map);
        if (msg != null) return msg;
      } else if (action.startsWith('toast:')) {
        final msg = action.substring(6).trim();
        if (msg.isNotEmpty) return msg;
      }
    }
    final toast = map['toast']?.toString().trim() ?? '';
    return toast.isEmpty ? null : toast;
  }

  static String _resolveLocal(String value, String baseUrl) {
    final v = value.trim();
    if (v.isEmpty || baseUrl.isEmpty) return v;
    if (v.startsWith('http://') ||
        v.startsWith('https://') ||
        v.startsWith('push://') ||
        v.startsWith('magnet:') ||
        v.startsWith('data:')) {
      return v;
    }
    if (v.startsWith('/')) return '$baseUrl$v';
    return '$baseUrl/$v';
  }

  /// `vod_play_from` / `vod_play_url`: lines split by `$$$`,
  /// episodes by `#`, each episode `集名$集id`. Episode ids are kept
  /// verbatim (including `push://` share links).
  static List<CatpawPlayGroup> parsePlayGroups(String from, String url) {
    if (url.trim().isEmpty) return const [];
    final froms = from.split(r'$$$');
    final groups = url.split(r'$$$');
    final result = <CatpawPlayGroup>[];
    for (var i = 0; i < groups.length; i++) {
      final episodes = <CatpawEpisode>[];
      for (final part in groups[i].split('#')) {
        final seg = part.trim();
        if (seg.isEmpty) continue;
        final idx = seg.indexOf(r'$');
        if (idx == -1) {
          episodes.add(CatpawEpisode(name: '播放', id: seg));
        } else {
          final name = seg.substring(0, idx).trim();
          final id = seg.substring(idx + 1).trim();
          if (id.isEmpty) continue;
          episodes.add(
            CatpawEpisode(name: name.isEmpty ? '播放' : name, id: id),
          );
        }
      }
      if (episodes.isEmpty) continue;
      final line = i < froms.length ? froms[i].trim() : '';
      result.add(
        CatpawPlayGroup(
          from: line.isEmpty ? '线路${i + 1}' : line,
          episodes: episodes,
        ),
      );
    }
    return result;
  }

  /// Clean a net-disk filename into a display title:
  /// `某片.2024.2160p.WEB-DL.x265.HDR.mkv` -> `某片 2024`.
  /// Only touches names that look like filenames (video extension
  /// or release tags); normal titles pass through untouched.
  /// Returns (cleanTitle, qualityLabel).
  static (String, String) cleanVodTitle(String raw) {
    var name = raw.trim();
    if (name.isEmpty) return (name, '');
    final lower = name.toLowerCase();
    final looksFile = RegExp(
          r'\.(mkv|mp4|avi|mov|wmv|flv|ts|m2ts|iso|rmvb|webm)$',
        ).hasMatch(lower) ||
        RegExp(
          r'(2160p|1080p|720p|480p|4k|8k|x26[45]|h\.?26[45]|hevc|avc|web-?dl|webrip|bluray|bdrip|hdr10?\+?|dolby|atmos|dts|aac|flac|中字|字幕|双语|国语|粤语|无删减|导演剪辑)',
          caseSensitive: false,
        ).hasMatch(name);
    if (!looksFile) return (name, '');
    var quality = '';
    final q = RegExp(r'(2160p|1080p|720p|480p|4K|8K)', caseSensitive: false)
        .firstMatch(name);
    if (q != null) quality = q.group(0)!.toUpperCase().replaceAll('P', 'p');
    name = name.replaceAll(
      RegExp(r'\.(mkv|mp4|avi|mov|wmv|flv|ts|m2ts|iso|rmvb|webm|srt|ass)$',
          caseSensitive: false),
      '',
    );
    // Drop bracketed release-group / tag segments.
    name = name.replaceAll(RegExp(r'\[[^\]]*\]|【[^】]*】|\([^)]*(字幕|中字|双语)[^)]*\)'), ' ');
    final parts = name
        .split(RegExp(r'[._\s]+'))
        .where((t) => t.isNotEmpty)
        .toList();
    final kept = <String>[];
    final tagRe = RegExp(
      r'^(2160p|1080p|720p|480p|4k|8k|x26[45]|h26[45]|hevc|avc|web|dl|webrip|bluray|bdrip|hdr10?|hdr|dolby|vision|atmos|dts|aac|flac|remux|proper|repack|internal|中字|字幕组?|双语|国语|粤语|无删减|导演剪辑版?|complete|season|episode)$',
      caseSensitive: false,
    );
    for (final t in parts) {
      if (tagRe.hasMatch(t)) break;
      if (RegExp(r'^(S\d{1,2}E\d{1,3}|EP?\d{1,3}|第\d+集)$', caseSensitive: false)
          .hasMatch(t)) {
        kept.add(t.toUpperCase());
        break;
      }
      kept.add(t);
    }
    final cleaned = kept.join(' ').trim();
    return (cleaned.isEmpty ? raw.trim() : cleaned, quality);
  }

  static CatpawVod parseVod(
    Map<String, dynamic> j, {
    String siteKey = '',
    String siteName = '',
    String baseUrl = '',
  }) {
    final id = '${j['vod_id'] ?? ''}';
    var name = '${j['vod_name'] ?? ''}'.trim();
    if (name.isEmpty && id.startsWith('push://')) {
      // Net-disk search results sometimes carry only the share link.
      final tail = id.substring(7).split('/').where((s) => s.isNotEmpty);
      name = tail.isEmpty ? '推送链接' : Uri.decodeComponent(tail.last);
    }
    final (cleanName, quality) = cleanVodTitle(name);
    final remarks = '${j['vod_remarks'] ?? ''}';
    return CatpawVod(
      id: id,
      name: cleanName,
      pic: _resolveLocal('${j['vod_pic'] ?? ''}', baseUrl),
      remarks: remarks.isNotEmpty ? remarks : quality,
      year: '${j['vod_year'] ?? ''}',
      area: '${j['vod_area'] ?? ''}',
      actor: '${j['vod_actor'] ?? ''}',
      director: '${j['vod_director'] ?? ''}',
      content: '${j['vod_content'] ?? j['vod_blurb'] ?? ''}',
      typeName: '${j['type_name'] ?? ''}',
      tag: '${j['vod_tag'] ?? ''}',
      siteKey: siteKey,
      siteName: siteName,
      playGroups: parsePlayGroups(
        '${j['vod_play_from'] ?? ''}',
        '${j['vod_play_url'] ?? ''}',
      ),
    );
  }

  static List<CatpawVod> _parseVodList(
    Object? raw, {
    String siteKey = '',
    String siteName = '',
    String baseUrl = '',
  }) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map(
          (e) => parseVod(
            Map<String, dynamic>.from(e),
            siteKey: siteKey,
            siteName: siteName,
            baseUrl: baseUrl,
          ),
        )
        .where((v) => v.id.isNotEmpty && v.name.isNotEmpty)
        .toList();
  }

  /// TVBox filter shape: `[{key,name,value:[{n,v},...]}, ...]`.
  /// Plain string options are tolerated.
  static List<CatpawFilterGroup> parseFilterGroups(Object? raw) {
    if (raw is! List) return const [];
    final groups = <CatpawFilterGroup>[];
    for (final entry in raw.whereType<Map>()) {
      final j = Map<String, dynamic>.from(entry);
      final key = '${j['key'] ?? ''}';
      if (key.isEmpty) continue;
      final options = <CatpawFilterOption>[];
      final rawOptions = j['value'];
      if (rawOptions is List) {
        for (final o in rawOptions) {
          if (o is Map) {
            final value = '${o['v'] ?? o['value'] ?? ''}';
            final name = '${o['n'] ?? o['name'] ?? value}';
            options.add(CatpawFilterOption(name: name, value: value));
          } else if (o != null) {
            options.add(CatpawFilterOption(name: '$o', value: '$o'));
          }
        }
      }
      if (options.isEmpty) continue;
      groups.add(
        CatpawFilterGroup(
          key: key,
          name: '${j['name'] ?? key}',
          options: options,
        ),
      );
    }
    return groups;
  }

  static CatpawHome parseHome(
    Map<String, dynamic> map, {
    String siteKey = '',
    String siteName = '',
    String baseUrl = '',
  }) {
    final categories = <CatpawCategory>[];
    final rawClass = map['class'];
    if (rawClass is List) {
      for (final entry in rawClass.whereType<Map>()) {
        final j = Map<String, dynamic>.from(entry);
        final id = '${j['type_id'] ?? ''}';
        if (id.isEmpty) continue;
        categories.add(
          CatpawCategory(
            id: id,
            name: '${j['type_name'] ?? id}',
            flag: _intOf(j['type_flag']),
          ),
        );
      }
    }
    final filters = <String, List<CatpawFilterGroup>>{};
    final rawFilters = map['filters'];
    if (rawFilters is Map) {
      rawFilters.forEach((k, v) {
        final groups = parseFilterGroups(v);
        if (groups.isNotEmpty) filters['$k'] = groups;
      });
    }
    return CatpawHome(
      categories: categories,
      filters: filters,
      list: _parseVodList(
        map['list'],
        siteKey: siteKey,
        siteName: siteName,
        baseUrl: baseUrl,
      ),
      toast: extractToast(map),
    );
  }

  static CatpawPage parsePage(
    Map<String, dynamic> map, {
    String siteKey = '',
    String siteName = '',
    String baseUrl = '',
    int fallbackPage = 1,
  }) {
    int intOf(Object? v, int fallback) => _intOf(v) ?? fallback;
    return CatpawPage(
      vods: _parseVodList(
        map['list'],
        siteKey: siteKey,
        siteName: siteName,
        baseUrl: baseUrl,
      ),
      page: intOf(map['page'], fallbackPage),
      pageCount: intOf(map['pagecount'] ?? map['pageCount'], 1),
      total: intOf(map['total'], 0),
      filters: parseFilterGroups(map['filter']),
      toast: extractToast(map),
    );
  }

  /// `/play` url field: a plain string, `[画质名, 地址, 画质名, 地址]`
  /// pairs, a list of bare URLs, or `[{name,url}, ...]`.
  static List<CatpawPlayOption> parsePlayOptions(Object? raw) {
    if (raw is String) {
      final url = raw.trim();
      return url.isEmpty
          ? const []
          : [CatpawPlayOption(name: '播放', url: url)];
    }
    if (raw is! List || raw.isEmpty) return const [];
    if (raw.every((e) => e is Map)) {
      return raw
          .whereType<Map>()
          .map(
            (e) => CatpawPlayOption(
              name: '${e['name'] ?? e['n'] ?? '播放'}',
              url: '${e['url'] ?? e['v'] ?? ''}'.trim(),
            ),
          )
          .where((o) => o.url.isNotEmpty)
          .toList();
    }
    final parts = raw.map((e) => '${e ?? ''}'.trim()).toList();
    bool looksLikeUrl(String s) =>
        s.startsWith('http://') ||
        s.startsWith('https://') ||
        s.startsWith('push://') ||
        s.startsWith('/');
    if (parts.every((p) => p.isEmpty || looksLikeUrl(p))) {
      final urls = parts.where((p) => p.isNotEmpty).toList();
      return [
        for (var i = 0; i < urls.length; i++)
          CatpawPlayOption(
            name: urls.length == 1 ? '播放' : '画质${i + 1}',
            url: urls[i],
          ),
      ];
    }
    final options = <CatpawPlayOption>[];
    for (var i = 0; i + 1 < parts.length; i += 2) {
      final name = parts[i];
      final url = parts[i + 1];
      if (url.isEmpty) continue;
      options.add(
        CatpawPlayOption(
          name: name.isEmpty ? '画质${options.length + 1}' : name,
          url: url,
        ),
      );
    }
    return options;
  }

  static Map<String, String> _parseHeaders(Object? raw) {
    if (raw is! Map) return const {};
    final out = <String, String>{};
    raw.forEach((k, v) {
      if (v == null) return;
      out['$k'] = v is List ? v.map((e) => '$e').join('; ') : '$v';
    });
    return out;
  }

  static CatpawPlayResult parsePlay(
    Map<String, dynamic> map, {
    String baseUrl = '',
  }) {
    final extra = map['extra'] is Map
        ? Map<String, dynamic>.from(map['extra'] as Map)
        : const <String, dynamic>{};
    final headers = <String, String>{
      ..._parseHeaders(extra['header'] ?? extra['headers']),
      ..._parseHeaders(map['header'] ?? map['headers']),
    };
    return CatpawPlayResult(
      options: parsePlayOptions(map['url'])
          .map(
            (o) => CatpawPlayOption(
              name: o.name,
              url: _resolveLocal(o.url, baseUrl),
            ),
          )
          .toList(),
      headers: headers,
      toast: extractToast(map),
      parse: _intOf(map['parse']) ?? 0,
      extra: extra,
    );
  }

  // ---- site API -------------------------------------------------------

  Uri _siteUri(CatpawSite site, String endpoint) {
    final live = _requireSession();
    final api = site.api.trim();
    final Uri base;
    if (api.startsWith('http://') || api.startsWith('https://')) {
      base = Uri.parse(api);
    } else {
      base = Uri.parse('${live.baseUrl}/${api.replaceAll(RegExp(r'^/+'), '')}');
    }
    final path = '${base.path.replaceAll(RegExp(r'/+$'), '')}$endpoint';
    return base.replace(path: path);
  }

  /// Human wording for site-API failures (v1.2.1): never surface a
  /// raw `HTTP 500` / `socket hang up` to the user. A meaningful
  /// message from the bundle itself （如「剩余空间不足，无法转存」)
  /// is kept verbatim.
  static String humanError({int? status, String detail = '', Object? error}) {
    final d = detail.trim();
    final all = '$d ${error ?? ''}'.toLowerCase();
    if (d.contains('转存') || d.contains('空间不足') || d.contains('容量')) {
      return d;
    }
    if (all.contains('socket hang up') ||
        all.contains('connection closed') ||
        all.contains('connection reset') ||
        all.contains('broken pipe')) {
      return '连接中断了（源服务没响应完就断开），点重试再试一次；'
          '反复出现就换个站点或重启 App 后再进猫爪源';
    }
    if (status == 403 || all.contains('403') || all.contains('forbidden')) {
      return '站点拒绝访问（可能需要先在配置中心填网盘 Cookie，'
          '或该站暂时限制访问），稍后重试或换个站点';
    }
    if (status == 404) {
      return '站点接口不存在（源可能已更新），换个站点或重新导入源试试';
    }
    if (status != null && status >= 500) {
      return d.isNotEmpty
          ? '站点内部出错：$d。稍后重试或换个站点'
          : '站点内部出错，稍后重试或换个站点';
    }
    if (d.isNotEmpty) return d;
    return '站点请求失败，稍后重试或换个站点';
  }

  Future<Map<String, dynamic>> _getJson(
    Uri uri, {
    Duration timeout = const Duration(seconds: 60),
  }) async {
    http.Response res;
    try {
      res = await _client
          .get(uri, headers: const {'Accept': 'application/json'})
          .timeout(timeout);
    } on TimeoutException {
      throw CatpawException(
        '猫爪站点请求超时（${timeout.inSeconds} 秒），网盘搜索可能较慢，请重试',
      );
    } catch (e) {
      if (e is CatpawException) rethrow;
      throw CatpawException(humanError(error: e));
    }
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
    } catch (_) {
      decoded = null;
    }
    if (res.statusCode != 200) {
      var detail = '';
      if (decoded is Map) {
        final m = Map<String, dynamic>.from(decoded);
        detail =
            extractToast(m) ??
            '${m['message'] ?? m['msg'] ?? m['error'] ?? ''}';
      }
      throw CatpawException(
        humanError(status: res.statusCode, detail: detail),
      );
    }
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    if (decoded is List) return {'list': decoded};
    throw const CatpawException('站点返回了无法解析的结果，换个站点试试');
  }

  /// POST a site endpoint. Transient failures (403/5xx, socket hang
  /// up from the local Node service closing a keep-alive connection)
  /// are retried twice with backoff — except `/play`, whose net-disk
  /// transfer side effect must never be silently repeated.
  Future<Map<String, dynamic>> _postJson(
    Uri uri, [
    Map<String, dynamic> body = const {},
    Duration timeout = const Duration(seconds: 60),
  ]) async {
    final retryable = !uri.path.endsWith('/play');
    Object? lastError;
    for (var attempt = 0; attempt < (retryable ? 3 : 1); attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(Duration(milliseconds: 600 * attempt));
      }
      try {
        return await _postJsonOnce(uri, body, timeout);
      } catch (e) {
        lastError = e;
        final msg = '$e';
        // Meaningful bundle errors （转存/空间/Cookie 等） won't heal
        // by retrying; only transient transport/5xx/403 do.
        final transient = msg.contains('连接中断') ||
            msg.contains('拒绝访问') ||
            msg.contains('内部出错') ||
            msg.contains('请求超时');
        if (!retryable || !transient) rethrow;
      }
    }
    throw lastError ?? const CatpawException('站点请求失败，稍后重试');
  }

  Future<Map<String, dynamic>> _postJsonOnce(
    Uri uri,
    Map<String, dynamic> body,
    Duration timeout,
  ) async {
    http.Response res;
    try {
      res = await _client
          .post(
            uri,
            headers: const {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
              // Align with the official shell's WebView-ish identity;
              // some spiders 403 unknown/empty UAs. Connection is
              // left to the HTTP client's keep-alive pool.
              'User-Agent':
                  'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) '
                  'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 '
                  'Mobile/15E148 Safari/604.1',
            },
            body: jsonEncode(body),
          )
          .timeout(timeout);
    } on TimeoutException {
      throw CatpawException(
        '站点请求超时（${timeout.inSeconds} 秒），网盘搜索可能较慢，点重试再试一次',
      );
    } catch (e) {
      if (e is CatpawException) rethrow;
      throw CatpawException(humanError(error: e));
    }
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(res.bodyBytes, allowMalformed: true));
    } catch (_) {
      decoded = null;
    }
    if (res.statusCode != 200) {
      var detail = '';
      if (decoded is Map) {
        final m = Map<String, dynamic>.from(decoded);
        detail =
            extractToast(m) ??
            '${m['message'] ?? m['msg'] ?? m['error'] ?? ''}';
      }
      throw CatpawException(
        humanError(status: res.statusCode, detail: detail),
      );
    }
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    if (decoded is List) return {'list': decoded};
    if (decoded == null) return {};
    throw const CatpawException('站点返回了无法解析的结果，换个站点试试');
  }

  /// `POST {api}/init`, once per site per run (force after filling
  /// the configuration centre). Returns a toast message when the
  /// site sends one; throws on HTTP failure.
  Future<String?> initSite(CatpawSite site, {bool force = false}) async {
    if (!force && _initAttempted.contains(site.key)) return null;
    _initAttempted.add(site.key);
    final map = await _postJson(
      _siteUri(site, '/init'),
      const {},
      const Duration(seconds: 30),
    );
    return extractToast(map);
  }

  Future<void> _autoInit(CatpawSite site) async {
    try {
      await initSite(site);
    } catch (_) {
      // Many spiders initialise lazily on first real request; a
      // failed /init must not block browsing.
    }
  }

  Future<CatpawHome> home(CatpawSite site) async {
    await _autoInit(site);
    final map = await _postJson(_siteUri(site, '/home'));
    return parseHome(
      map,
      siteKey: site.key,
      siteName: site.name,
      baseUrl: _requireSession().baseUrl,
    );
  }

  Future<CatpawPage> category(
    CatpawSite site, {
    required String categoryId,
    int page = 1,
    Map<String, String> filters = const {},
  }) async {
    await _autoInit(site);
    final active = Map<String, String>.from(filters)
      ..removeWhere((_, v) => v.isEmpty);
    final map = await _postJson(_siteUri(site, '/category'), {
      'id': categoryId,
      'page': page,
      'filter': active.isNotEmpty,
      'filters': active,
    });
    return parsePage(
      map,
      siteKey: site.key,
      siteName: site.name,
      baseUrl: _requireSession().baseUrl,
      fallbackPage: page,
    );
  }

  /// Detail for a list item. [id] is passed verbatim, including
  /// `push://` share links.
  Future<CatpawVod> detail(CatpawSite site, String id) async {
    await _autoInit(site);
    final map = await _postJson(_siteUri(site, '/detail'), {'id': id});
    final vods = _parseVodList(
      map['list'],
      siteKey: site.key,
      siteName: site.name,
      baseUrl: _requireSession().baseUrl,
    );
    if (vods.isEmpty) {
      final toast = extractToast(map);
      throw CatpawException(toast ?? '该条目没有返回详情');
    }
    return vods.first.copyWith(toast: extractToast(map));
  }

  /// Whether a play line is a net-disk （夸克/阿里/UC/115/123/天翼/
  /// 移动/百度） line. Net-disk spiders resolve playback by saving
  /// (转存） the shared file into the user's own drive first — the
  /// CatPaw protocol has no "do not transfer" play parameter, and
  /// the cleanup/auto-delete switches live in each bundle's private
  /// configuration centre (no standard config API), so the shell
  /// cannot turn transfer off. It can only refuse to play such
  /// lines until the user explicitly opts in (see CatpawScreen).
  static bool isNetDiskPlay({
    required String flag,
    required String id,
    String siteName = '',
  }) {
    final f = flag.toLowerCase();
    const flagKeys = [
      '夸克', 'quark', '阿里', 'aliyun', 'ali', 'uc', '115', '123',
      '天翼', '移动', '百度', 'baidu', '网盘', 'push', '推送',
    ];
    if (flagKeys.any(f.contains)) return true;
    final i = id.toLowerCase();
    if (i.startsWith('push://')) return true;
    const hosts = [
      'pan.quark.cn', 'aliyundrive.com', 'alipan.com', 'drive.uc.cn',
      '115.com', '123pan', 'cloud.189.cn', 'caiyun.139.com',
      'pan.baidu.com',
    ];
    if (hosts.any(i.contains)) return true;
    final sn = siteName.toLowerCase();
    return sn.contains('网盘') || sn.contains('推送');
  }

  Future<CatpawPlayResult> play(
    CatpawSite site, {
    required String flag,
    required String id,
  }) async {
    await _autoInit(site);
    final map = await _postJson(
      _siteUri(site, '/play'),
      {'flag': flag, 'id': id},
      const Duration(seconds: 90),
    );
    return parsePlay(map, baseUrl: _requireSession().baseUrl);
  }

  Future<CatpawPage> search(
    CatpawSite site,
    String keyword, {
    int page = 1,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final cacheKey = '${site.key}|$keyword|$page';
    final cached = _searchCache[cacheKey];
    if (cached != null &&
        DateTime.now().difference(cached.at) < _searchCacheTtl) {
      return cached.page;
    }
    await _autoInit(site);
    final map = await _postJson(_siteUri(site, '/search'), {
      'wd': keyword,
      'page': page,
    }, timeout);
    final result = parsePage(
      map,
      siteKey: site.key,
      siteName: site.name,
      baseUrl: _requireSession().baseUrl,
      fallbackPage: page,
    );
    if (result.vods.isNotEmpty) {
      _searchCache[cacheKey] = (at: DateTime.now(), page: result);
    }
    return result;
  }

  /// Aggregate search across searchable sites (normal sites;
  /// discovery/index sites such as 豆瓣 are excluded). All sites
  /// run in parallel with a short per-site timeout — one slow
  /// net-disk spider must not hold the whole result list hostage
  /// (previously batches of 6 × 60s timeouts meant minutes of
  /// spinner with results already in hand). [onProgress] fires
  /// with the cumulative, site-ordered results as each site
  /// answers so the UI renders progressively. Per-site failures
  /// (e.g. net-disk sites without a cookie) are collected
  /// silently for the caller to ignore.
  Future<CatpawSearchResult> searchAll(
    List<CatpawSite> sites,
    String keyword, {
    void Function(List<CatpawVod> vods)? onProgress,
  }) async {
    var candidates = sites.where((s) => s.searchable).toList();
    if (candidates.isEmpty) {
      candidates = sites.where((s) => !s.isIndex).toList();
    }
    final order = {
      for (var i = 0; i < candidates.length; i++) candidates[i].key: i,
    };
    final vods = <CatpawVod>[];
    final errors = <String>[];
    String? toast;
    List<CatpawVod> sorted() => [...vods]..sort(
      (a, b) => (order[a.siteKey] ?? 0).compareTo(order[b.siteKey] ?? 0),
    );
    await Future.wait(
      candidates.map((site) async {
        try {
          final page = await search(
            site,
            keyword,
            timeout: const Duration(seconds: 20),
          );
          if (page.vods.isNotEmpty) {
            vods.addAll(page.vods);
            onProgress?.call(sorted());
          }
          toast ??= page.toast;
        } catch (e) {
          errors.add('${site.name}：$e');
        }
      }),
    );
    return CatpawSearchResult(vods: sorted(), errors: errors, toast: toast);
  }
}
