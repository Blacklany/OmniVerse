import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'js_spider_prelude.dart';
import 'package:http/http.dart' as http;
import '../models/media_models.dart';

/// User-added music plugins: Eclipse Addon HTTP protocol
/// (/manifest.json, /search, /stream/{id}) and SpotiFLAC registry import.
/// The app ships no builtin music source.
/// All failures throw readable reasons — no fake health, no silent empty.
class MusicPluginService {
  MusicPluginService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const Duration _timeout = Duration(seconds: 12);

  String _normalize(String rawUrl) {
    var url = rawUrl.trim();
    // Tolerate pasted text around the link and trailing punctuation.
    final match = RegExp(r'https?://\S+', caseSensitive: false)
        .firstMatch(url);
    if (match != null) url = match.group(0)!;
    url = url.replaceAll(RegExp(r'[\s，。；、）)】》>]+$'), '');
    if (url.isEmpty) throw const FormatException('请先粘贴插件链接');
    // Scheme is case-insensitive: Https:// must not become
    // https://Https://...
    final scheme = RegExp(r'^(https?)://', caseSensitive: false)
        .firstMatch(url);
    if (scheme != null) {
      url = '${scheme.group(1)!.toLowerCase()}://${url.substring(scheme.end)}';
    } else {
      url = 'https://$url';
    }
    final host = Uri.parse(url).host.toLowerCase();
    if (host.endsWith('.local') ||
        host.endsWith('.invalid') ||
        host == 'example.com' ||
        host.endsWith('.example.com')) {
      throw const FormatException('这个链接是占位/示例地址，无法添加，请粘贴真实的插件 manifest 链接');
    }
    return url;
  }

  Future<MusicPlugin> installFromUrl(String rawUrl) async {
    final url = _normalize(rawUrl);
    // JS script plugin link (iMusic-style .js): fetch and install
    // as a local script plugin, not an Eclipse HTTP addon.
    if (url.toLowerCase().split('?').first.endsWith('.js')) {
      final res = await _client.get(Uri.parse(url)).timeout(_timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('HTTP ${res.statusCode}：无法下载 JS 插件脚本');
      }
      return installFromScript(utf8.decode(res.bodyBytes));
    }

    if (url.contains('.spotiflac-ext') ||
        url.toLowerCase().contains('registry.json')) {
      final res = await _client.get(Uri.parse(url)).timeout(_timeout);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('HTTP ${res.statusCode}：无法读取 SpotiFLAC 扩展清单');
      }
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      final entries = <Map<String, dynamic>>[];
      if (decoded is List) {
        entries.addAll(decoded.whereType<Map<String, dynamic>>());
      } else if (decoded is Map<String, dynamic>) {
        final inner = decoded['extensions'] ?? decoded['registry'] ?? decoded['items'];
        if (inner is List) {
          entries.addAll(inner.whereType<Map<String, dynamic>>());
        } else {
          entries.add(decoded);
        }
      }
      final valid = entries
          .where((e) => (e['id']?.toString().isNotEmpty ?? false) || (e['name']?.toString().isNotEmpty ?? false))
          .toList();
      if (valid.isEmpty) {
        throw const FormatException('清单里没有可识别的 SpotiFLAC 扩展（缺少 id/name）');
      }
      final first = valid.first;
      return MusicPlugin(
        id: first['id']?.toString() ?? 'spotiflac_${url.hashCode}',
        name: valid.length > 1
            ? 'SpotiFLAC 扩展库（${valid.length} 个扩展）'
            : (first['name']?.toString() ?? 'SpotiFLAC 扩展源'),
        version: first['version']?.toString() ?? '1.0.0',
        url: url,
        format: MusicPluginFormat.spotiflac,
        description:
            first['description']?.toString() ??
            'SpotiFLAC 扩展清单已导入；扩展本体为脚本，App 内暂不支持直接执行搜索，播放请添加 Eclipse 插件',
        resources: const ['metadata'],
        healthy: true,
      );
    }

    // 8SPINE modules: single .8spine file (private 8SM1-encoded JS),
    // a plain .js module, or an index.json module source listing many
    // modules under category:* keys. Recognized and imported for
    // management; the JS execution engine is a later phase, so these
    // are labelled honestly instead of failing with a manifest error.
    // Detect by path so query strings / fragments / trailing slashes
    // in pasted links still work; a bare module-source root
    // (https://8spine-modules.pages.dev/) resolves to its index.json.
    var fetchUrl = url;
    var path = Uri.parse(url).path.toLowerCase();
    final isRoot = path.isEmpty || path == '/';
    if (isRoot) {
      // A bare root address is ambiguous: Eclipse addons (e.g.
      // SpotiFLAC/ClaudiFLAC) live at the root with /manifest.json,
      // 8SPINE module sources with /index.json. The Eclipse branch
      // below runs first for roots; only when it finds no valid
      // manifest does installFromUrl fall back to the 8SPINE index.
      fetchUrl = Uri.parse(url).replace(path: '/index.json').toString();
      path = '/index.json';
    }
    final isSpine = path.endsWith('.8spine') ||
        path.endsWith('.js') ||
        path.endsWith('/index.json') ||
        path.endsWith('/source.json');
    if (isSpine && !isRoot) {
      http.Response? res;
      Object? lastError;
      for (var attempt = 0; attempt < 2 && res == null; attempt++) {
        try {
          res = await _client.get(
            Uri.parse(fetchUrl),
            headers: const {
              'User-Agent':
                  'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15',
            },
          ).timeout(const Duration(seconds: 20));
        } catch (e) {
          lastError = e;
        }
      }
      if (res == null) {
        throw Exception(
          '连不上 8SPINE 模块服务器（已重试一次）：$lastError。'
          '请检查网络/代理后重试，链接本身格式没问题',
        );
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception(
          'HTTP ${res.statusCode}：读不到这个 8SPINE 模块，请确认链接完整',
        );
      }
      final body = utf8.decode(res.bodyBytes, allowMalformed: true);
      final fileName = Uri.parse(url).pathSegments.isEmpty
          ? 'module'
          : Uri.parse(url).pathSegments.last;
      if (path.endsWith('.8spine') && !body.trimLeft().startsWith('8SM1.')) {
        return installFromScript(body);
      }
      if (path.endsWith('.8spine')) {
        final encoded = body.trimLeft().startsWith('8SM1.');
        return MusicPlugin(
          id: 'spine8_${url.hashCode}',
          name: fileName.replaceAll('.8spine', ''),
          version: '8SPINE',
          url: url,
          format: MusicPluginFormat.spine8,
          description: encoded
              ? '已添加。8SM1 加密模块的解码引擎待支持（公开渠道无解码算法），当前还不能用它搜歌，播放请添加 Eclipse 插件。'
              : '已添加。JS 执行引擎待支持，当前还不能用它搜歌。',
          resources: const ['metadata'],
          enabled: true,
          healthy: true,
        );
      }
      if (path.endsWith('.js')) {
        return installFromScript(body);
      }
      Object? decoded;
      try {
        decoded = jsonDecode(body);
      } catch (_) {
        throw const FormatException('index.json 不是有效 JSON，无法识别 8SPINE 模块源');
      }
      final modules = <Map<String, dynamic>>[];
      if (decoded is Map) {
        for (final entry in decoded.entries) {
          if ('${entry.key}'.startsWith('category:') && entry.value is List) {
            modules.addAll(
              (entry.value as List)
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e)),
            );
          }
        }
      }
      if (modules.isEmpty) {
        throw const FormatException(
          '这个 index.json 里没有 8SPINE 模块列表（category:*），请确认是 8SPINE 模块源地址',
        );
      }
      final names = modules
          .map((m) => '${m['name'] ?? m['id'] ?? ''}')
          .where((n) => n.isNotEmpty)
          .take(6)
          .join('、');
      return MusicPlugin(
        id: 'spine8_src_${url.hashCode}',
        name: '8SPINE 模块源（${modules.length} 个模块）',
        version: '8SPINE',
        url: url,
        format: MusicPluginFormat.spine8,
        description:
            '已添加。包含：$names 等。模块为 JS/8SM1 编码，解码/执行引擎待支持，当前还不能用它们搜歌，播放请添加 Eclipse 插件。',
        resources: const ['metadata'],
        enabled: true,
        healthy: true,
      );
    }

    final manifestUrl = _manifestUrlFor(url);
    final sw = Stopwatch()..start();
    http.Response? res;
    Object? lastError;
    // Retry once with a longer timeout: plugin hosts on dynamic-DNS
    // domains (dpdns.org etc.) are often slow/blocked on direct
    // connections, and a single 12s attempt read as "cannot install".
    for (var attempt = 0; attempt < 2 && res == null; attempt++) {
      try {
        res = await _client.get(
          Uri.parse(manifestUrl),
          headers: const {
            'User-Agent':
                'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15',
            'Accept': 'application/json',
          },
        ).timeout(const Duration(seconds: 20));
      } catch (e) {
        lastError = e;
      }
    }
    sw.stop();
    if (res == null) {
      throw Exception(
        '连不上插件服务器（已重试一次）：${Uri.parse(manifestUrl).host} '
        '无响应。这类域名直连常被拦，开代理/VPN 后再点添加；'
        '链接格式本身没问题。原始错误：$lastError',
      );
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      if (isRoot) return installFromUrl(fetchUrl);
      throw Exception(
        'HTTP ${res.statusCode}：读不到 manifest.json，请确认链接是 Eclipse 插件地址（以 /manifest.json 结尾或插件根地址）',
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      if (isRoot) return installFromUrl(fetchUrl);
      throw const FormatException('插件返回的不是 JSON，不是有效的 Eclipse manifest');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('manifest 应为 JSON 对象，不是有效的 Eclipse 插件');
    }
    final data = decoded;
    final name =
        '${data['name'] ?? data['displayName'] ?? data['title'] ?? ''}'.trim();
    if (name.isEmpty) {
      if (isRoot) {
        // Not an Eclipse manifest at the root: maybe an 8SPINE
        // module source. Retry through the index.json path.
        return installFromUrl(fetchUrl);
      }
      throw const FormatException('manifest 缺少 name，不是有效的 Eclipse 插件');
    }
    final schema = _parseSettings(data['settings']);
    return MusicPlugin(
      id: data['id']?.toString() ?? 'eclipse_${manifestUrl.hashCode}',
      name: name,
      version: data['version']?.toString() ?? '1.0.0',
      url: manifestUrl,
      format: MusicPluginFormat.eclipse,
      description: data['description']?.toString() ?? 'Eclipse Addon 插件',
      resources: _parseResources(data['resources']),
      contentType: data['contentType']?.toString() ?? 'music',
      healthy: true,
      latencyMs: sw.elapsedMilliseconds,
      settingsSchema: schema,
      settingsValues: {
        for (final s in schema) s.key: s.defaultValue,
        ...Uri.parse(manifestUrl).queryParameters,
      },
    );
  }

  /// Manifest address for a pasted addon URL, preserving any query
  /// string (tokenised addon links carry ?token=...; appending
  /// /manifest.json after the query would break them).
  static String _manifestUrlFor(String url) {
    final uri = Uri.parse(url);
    if (uri.path.toLowerCase().endsWith('/manifest.json')) return url;
    final basePath = uri.path.endsWith('/')
        ? '${uri.path}manifest.json'
        : '${uri.path}/manifest.json';
    return uri.replace(path: basePath).toString();
  }

  static List<MusicPluginSetting> _parseSettings(Object? raw) {
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((e) => MusicPluginSetting.fromJson(
              Map<String, dynamic>.from(e)))
          .toList();
    }
    if (raw is Map) {
      // Some addons ship settings as an object keyed by setting key.
      return raw.entries
          .where((e) => e.value is Map)
          .map((e) => MusicPluginSetting.fromJson({
                'key': '${e.key}',
                ...Map<String, dynamic>.from(e.value as Map),
              }))
          .toList();
    }
    return const [];
  }

  static List<String> _parseResources(Object? raw) {
    if (raw is List) return raw.map((e) => '$e').toList();
    if (raw is Map) return raw.keys.map((e) => '$e').toList();
    if (raw is String && raw.isNotEmpty) return [raw];
    return const ['search', 'stream'];
  }

  static const _jsChannel = MethodChannel('omniverse/js_spider');
  static const scriptKey = '__script';

  /// Install a JS script plugin from pasted/file content
  /// (iMusic-style: var manifest={...}; search/resolve/lyric
  /// functions using sync $http.get/post). Runs in the JSC
  /// sandbox; nothing is bundled with the app.
  Future<MusicPlugin> installFromScript(String script) async {
    final code = script.trim();
    if (code.isEmpty) throw const FormatException('脚本内容为空');
    if (code.length > 512 * 1024) {
      throw const FormatException('脚本超过 512KB，已拒绝');
    }
    if (!code.contains('search')) {
      throw const FormatException('脚本里没有 search 函数，不是音乐插件脚本');
    }
    final out = await _runScript(code, 'manifest');
    final m = out is Map ? out : const {};
    final name = m['name']?.toString() ?? 'JS 脚本插件';
    final id = 'script_${m['id']?.toString() ?? name.hashCode}';
    return MusicPlugin(
      id: id,
      name: name,
      version: m['version']?.toString() ?? '1.0',
      url: '',
      format: MusicPluginFormat.script,
      description: m['description']?.toString() ?? '用户导入的 JS 脚本插件',
      settingsValues: {scriptKey: code},
    );
  }

  Future<Object?> _runScript(
    String code,
    String action, [
    List<Object?> args = const [],
    Duration timeout = const Duration(seconds: 30),
  ]) async {
    final driver =
        '$jsSpiderPrelude\n'
        'globalThis.\$http = {\n'
        '  get: function(url, headers) { var r = req(url, {headers: headers || {}}); return {status: r.status, body: r.content, headers: r.headers}; },\n'
        "  post: function(url, body, headers) { var r = req(url, {method: 'POST', headers: headers || {}, body: typeof body === 'string' ? body : JSON.stringify(body || {})}); return {status: r.status, body: r.content, headers: r.headers}; }\n"
        '};\n'
        '$code\n'
        'var __out;\n'
        'try {\n'
        '  var __action = ${jsonEncode(action)};\n'
        "  if (__action === 'manifest') __out = (typeof manifest !== 'undefined') ? manifest : null;\n"
        "  else if (__action === 'search') __out = search.apply(null, ${jsonEncode(args)});\n"
        "  else if (__action === 'resolve') __out = resolve.apply(null, ${jsonEncode(args)});\n"
        "  else if (__action === 'lyric') __out = (typeof lyric === 'function') ? lyric.apply(null, ${jsonEncode(args)}) : null;\n"
        '} catch (e) { __out = {__error: String(e && e.message || e)}; }\n'
        'JSON.stringify(__out == null ? null : __out);';
    try {
      // Native deadline = timeout (its host req() is capped by the
      // remaining time, so a hung upstream like Kuwo's nmobi fails
      // inside the budget); Dart cuts 1s later so the UI never
      // waits on an orphaned script thread.
      final result = await _jsChannel
          .invokeMethod<String>('run', {
            'script': driver,
            'timeoutMs': timeout.inMilliseconds,
          })
          .timeout(timeout + const Duration(seconds: 1));
      final decoded = jsonDecode(result ?? 'null');
      if (decoded is Map && decoded['__error'] != null) {
        throw Exception('脚本执行失败：${decoded['__error']}');
      }
      return decoded;
    } on MissingPluginException {
      throw Exception('JS 引擎只在 iOS 版可用');
    } on TimeoutException {
      throw Exception('脚本执行超时，已熔断');
    } on PlatformException catch (e) {
      throw Exception('JS 引擎执行失败：${e.message ?? e.code}');
    }
  }

  String _scriptOf(MusicPlugin plugin) =>
      plugin.settingsValues[scriptKey]?.toString() ?? '';

  Future<(bool, int)> healthCheck(MusicPlugin plugin) async {
    final sw = Stopwatch()..start();
    if (plugin.format == MusicPluginFormat.script) {
      return (_scriptOf(plugin).isNotEmpty, 0);
    }
    try {
      final res = await _client
          .get(Uri.parse(plugin.url))
          .timeout(const Duration(seconds: 8));
      sw.stop();
      return (res.statusCode >= 200 && res.statusCode < 400, sw.elapsedMilliseconds);
    } catch (_) {
      return (false, 0);
    }
  }

  Future<List<MusicTrack>> searchTracks(MusicPlugin plugin, String query) async {
    if (!plugin.enabled) return const [];
    if (plugin.format == MusicPluginFormat.script) {
      final out = await _runScript(_scriptOf(plugin), 'search', [query]);
      final list = out is List ? out : const [];
      return list.whereType<Map>().map((t) {
        return MusicTrack(
          id: '${plugin.id}:${t['id']}',
          title: (t['title'] ?? t['name'] ?? '未知曲目').toString(),
          artist: t['artist']?.toString() ?? '未知艺人',
          album: t['album']?.toString() ?? '',
          durationSeconds:
              int.tryParse('${t['duration'] ?? t['durationSeconds'] ?? 0}') ?? 0,
          paletteStart: 0xFF1E293B,
          paletteEnd: 0xFF09090B,
          artworkUrl: (t['picUrl'] ?? t['artworkUrl'] ?? t['cover'])?.toString(),
          sourcePluginName: plugin.name,
          source: plugin.id,
        );
      }).toList();
    }
    if (plugin.format != MusicPluginFormat.eclipse) {
      throw Exception('${plugin.name} 暂不支持 App 内直接搜索');
    }
    final params = <String, String>{
      'q': query,
      for (final entry in plugin.settingsValues.entries)
        if (entry.value != null && '${entry.value}'.isNotEmpty)
          entry.key: entry.value is bool
              ? (entry.value as bool).toString()
              : '${entry.value}',
    };
    final uri = Uri.parse('${plugin.baseUrl}/search').replace(queryParameters: params);
    final res = await _client.get(uri).timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception(
        '${plugin.name} 插件服务端拒绝或暂不可用（HTTP ${res.statusCode}），插件本身已添加成功，可能是链接过期、地区限制或上游服务故障',
      );
    }
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    final List<dynamic> rawTracks;
    if (decoded is List) {
      rawTracks = decoded;
    } else if (decoded is Map<String, dynamic>) {
      rawTracks =
          (decoded['tracks'] as List?) ??
          (decoded['results'] as List?) ??
          (decoded['data'] as List?) ??
          const [];
    } else {
      rawTracks = const [];
    }
    return rawTracks.whereType<Map<String, dynamic>>().map((t) {
      final format = (t['format']?.toString() ?? 'mp3').toUpperCase();
      final artistRaw = t['artist'] ?? t['artists'];
      final artist = artistRaw is List
          ? artistRaw
                .map((a) => a is Map ? a['name']?.toString() ?? '' : a.toString())
                .where((s) => s.isNotEmpty)
                .join('/')
          : artistRaw?.toString() ?? '未知艺人';
      return MusicTrack(
        id: '${plugin.id}:${t['id']}',
        title: (t['title'] ?? t['name'] ?? '未知曲目').toString(),
        artist: artist,
        album: t['album']?.toString() ?? '',
        durationSeconds: int.tryParse(
              '${t['duration'] ?? t['durationSeconds'] ?? 0}',
            ) ??
            0,
        paletteStart: 0xFF1E293B,
        paletteEnd: 0xFF09090B,
        artworkUrl:
            (t['artworkURL'] ?? t['artworkUrl'] ?? t['cover'] ?? t['picUrl'])
                ?.toString(),
        streamUrl: (t['streamURL'] ?? t['streamUrl'] ?? t['url'])?.toString(),
        isrc: t['isrc']?.toString(),
        codec: format,
        sampleRate: format == 'FLAC' ? 48000 : 44100,
        bitDepth: format == 'FLAC' ? 24 : 16,
        bitrateLabel: format == 'FLAC' ? 'FLAC' : '$format',
        sourcePluginName: plugin.name,
        source: plugin.id,
      );
    }).toList();
  }

  /// Quality strings script plugins expect, best first. iMusic-style
  /// scripts key on '320k'/'192k'/'128k' — a bare '320' matches no
  /// branch in e.g. the Kuwo/Netease scripts and resolves to null,
  /// which read as "plugin cannot play" even though search worked.
  /// Retrying down the ladder also covers songs with no 320k file
  /// (Kuwo in particular often only serves a lower bitrate).
  static const List<String> scriptResolveQualities = ['320k', '192k', '128k'];

  /// Per-quality resolve budget and whole-resolve budget. A hung
  /// upstream (Kuwo's nmobi with no response) used to spin on
  /// "正在取播放链接" for the full 30s script deadline — and with
  /// quality retries that would have tripled. Now one tier gets
  /// 6s, all tiers together 15s, then playback fails with a
  /// timeout message instead of spinning.
  static const Duration scriptResolveAttemptTimeout = Duration(seconds: 6);
  static const Duration scriptResolveTotalTimeout = Duration(seconds: 15);

  /// Budget for the next resolve attempt given time already spent:
  /// the per-attempt cap, clipped to what is left of the total.
  /// Zero/negative means stop retrying. Pure + testable.
  static Duration resolveAttemptBudget(Duration elapsed) {
    final remaining = scriptResolveTotalTimeout - elapsed;
    if (remaining <= Duration.zero) return Duration.zero;
    return remaining < scriptResolveAttemptTimeout
        ? remaining
        : scriptResolveAttemptTimeout;
  }

  static bool _looksLikeTimeout(Object e) {
    final text = '$e'.toLowerCase();
    return text.contains('timeout') || text.contains('超时');
  }

  static const String _streamUa =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 '
      'Mobile/15E148 Safari/604.1';

  /// Headers a resolved stream URL needs at playback/download time.
  /// Kuwo/Netease CDNs reject the player's default (no-UA / no-Referer)
  /// request, so a successfully resolved link still failed to play.
  /// Host decides first; [sourceHint] (plugin id/name) only breaks the
  /// tie for CDN alias hosts that carry no source name. Pure + testable.
  static Map<String, String> streamHeadersFor(
    String url, {
    String sourceHint = '',
  }) {
    final host = (Uri.tryParse(url)?.host ?? '').toLowerCase();
    final hint = sourceHint.toLowerCase();
    final headers = <String, String>{'User-Agent': _streamUa};
    String? referer;
    if (host.endsWith('.music.126.net') ||
        host == 'music.126.net' ||
        host.contains('163.com')) {
      referer = 'https://music.163.com/';
    } else if (host.contains('kuwo.cn') || host.contains('kwcdn')) {
      referer = 'https://www.kuwo.cn/';
    } else if (host.contains('gtimg.cn') || host.contains('qqmusic')) {
      referer = 'https://y.qq.com/';
    } else if (host.contains('kugou.com')) {
      referer = 'https://www.kugou.com/';
    } else if (hint.contains('netease') || hint.contains('网易')) {
      referer = 'https://music.163.com/';
    } else if (hint.contains('kuwo') || hint.contains('酷我')) {
      referer = 'https://www.kuwo.cn/';
    }
    if (referer != null) headers['Referer'] = referer;
    return headers;
  }

  /// Whether [plugin] is a Netease script plugin, judged from its
  /// id/name and the script body itself (manifest names vary; the
  /// script always names its upstream). A bare GDStudio mention is
  /// not enough — that API also serves other sources.
  static bool looksLikeNeteasePlugin(MusicPlugin plugin) {
    final hay =
        '${plugin.id} ${plugin.name} '
        '${plugin.settingsValues[scriptKey] ?? ''}'
            .toLowerCase();
    return hay.contains('netease') ||
        hay.contains('网易') ||
        hay.contains('music.163.com') ||
        hay.contains('163.com');
  }

  /// Netease outer-link fallback for when the plugin's own resolve
  /// (GDStudio etc.) returns nothing: the public outer URL plays the
  /// free-tier file for a numeric song id. Null for non-Netease
  /// plugins and non-numeric ids, so it can never fabricate a link
  /// for another source. Pure + testable.
  static String? neteaseOuterUrl(MusicPlugin plugin, String trackId) {
    final id = trackId.trim();
    if (!RegExp(r'^\d+$').hasMatch(id)) return null;
    if (!looksLikeNeteasePlugin(plugin)) return null;
    return 'https://music.163.com/song/media/outer/url?id=$id.mp3';
  }

  Future<String?> resolveStreamUrl(MusicPlugin plugin, String rawTrackId) async {
    final prefix = '${plugin.id}:';
    final trackId = rawTrackId.startsWith(prefix)
        ? rawTrackId.substring(prefix.length)
        : rawTrackId.contains(':')
        ? rawTrackId.substring(rawTrackId.indexOf(':') + 1)
        : rawTrackId;
    if (plugin.format == MusicPluginFormat.script) {
      // Walk the quality ladder: a null/throw at one bitrate (no
      // such file, region block on that tier, upstream hiccup) must
      // not end playback when a lower tier would resolve. Each tier
      // is time-boxed and the whole walk has a total budget, so a
      // slow/dead upstream fails fast into the next tier and then
      // into an explicit timeout error — never an endless spinner.
      final stopwatch = Stopwatch()..start();
      var timedOut = false;
      for (final quality in scriptResolveQualities) {
        final budget = resolveAttemptBudget(stopwatch.elapsed);
        if (budget < const Duration(seconds: 1)) break;
        Object? out;
        try {
          out = await _runScript(_scriptOf(plugin), 'resolve', [
            trackId,
            quality,
          ], budget);
        } catch (e) {
          if (_looksLikeTimeout(e)) timedOut = true;
          continue;
        }
        final url = out is Map
            ? (out['url'] ?? out['streamUrl'])?.toString()
            : out is String
            ? out
            : null;
        if (url != null && url.startsWith('http')) return url;
      }
      // Every tier came back empty: Netease still has the public
      // outer link; other sources honestly return null so the UI
      // can say the plugin failed to resolve (not "no source").
      final outer = neteaseOuterUrl(plugin, trackId);
      if (outer != null) return outer;
      if (timedOut) {
        throw Exception(
          '插件「${plugin.name}」取链超时：音源接口无响应'
          '（已多档重试，${scriptResolveTotalTimeout.inSeconds} 秒内未返回），'
          '请检查网络/代理后重试或换一首',
        );
      }
      return null;
    }
    final params = <String, String>{
      for (final entry in plugin.settingsValues.entries)
        if (entry.value != null && '${entry.value}'.isNotEmpty)
          entry.key: entry.value is bool
              ? (entry.value as bool).toString()
              : '${entry.value}',
    };
    final uri = Uri.parse(
      '${plugin.baseUrl}/stream/${Uri.encodeComponent(trackId)}',
    ).replace(queryParameters: params.isEmpty ? null : params);
    final res = await _client.get(uri).timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception('${plugin.name} 取链失败：HTTP ${res.statusCode}');
    }
    final body = utf8.decode(res.bodyBytes).trim();
    if (body.startsWith('http://') || body.startsWith('https://')) return body;
    final decoded = jsonDecode(body);
    if (decoded is Map<String, dynamic>) {
      final direct = decoded['url']?.toString();
      if (direct != null && direct.isNotEmpty) return direct;
      final stream = decoded['stream'];
      if (stream is Map && (stream['url']?.toString().isNotEmpty ?? false)) {
        return stream['url'].toString();
      }
    }
    return null;
  }
}
