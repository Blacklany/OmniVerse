import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'js_spider_prelude.dart';
import 'webox_prelude.dart';

/// One settings/filter field declared by a WeBox source.
class WeboxField {
  const WeboxField({
    required this.key,
    required this.label,
    this.type = 'text',
    this.defaultValue,
    this.required = false,
    this.help = '',
    this.placeholder = '',
    this.options = const [],
    this.showWhenKey = '',
    this.showWhenEquals,
    this.showWhenOneOf = const [],
    this.searchable = false,
    this.min,
    this.max,
  });
  final String key;
  final String label;
  final String type; // url|secret|number|select|text
  final Object? defaultValue;
  final bool required;
  final String help;
  final String placeholder;
  final List<({String label, String value, bool home})> options;
  final String showWhenKey;
  final String? showWhenEquals;
  final List<String> showWhenOneOf;
  final bool searchable;
  final num? min;
  final num? max;

  bool visibleFor(Map<String, Object?> values) {
    if (showWhenKey.isEmpty) return true;
    final current = '${values[showWhenKey] ?? ''}';
    if (showWhenOneOf.isNotEmpty) return showWhenOneOf.contains(current);
    if (showWhenEquals != null) return current == showWhenEquals;
    return true;
  }

  Map<String, dynamic> toJson() => {
    'key': key,
    'label': label,
    'type': type,
    'default': defaultValue,
    'required': required,
    'help': help,
    'placeholder': placeholder,
    'options': options
        .map((o) => {'label': o.label, 'value': o.value, 'home': o.home})
        .toList(),
    'showWhen': showWhenKey.isEmpty
        ? null
        : {
            'key': showWhenKey,
            'equals': showWhenEquals,
            'oneOf': showWhenOneOf,
          },
    'searchable': searchable,
    'min': min,
    'max': max,
  };

  factory WeboxField.fromJson(Map<String, dynamic> j) {
    final showWhen = j['showWhen'] is Map
        ? Map<String, dynamic>.from(j['showWhen'] as Map)
        : const <String, dynamic>{};
    return WeboxField(
      key: '${j['key'] ?? ''}',
      label: '${j['label'] ?? j['key'] ?? ''}',
      type: '${j['type'] ?? 'text'}',
      defaultValue: j['default'],
      required: j['required'] == true,
      help: '${j['help'] ?? ''}',
      placeholder: '${j['placeholder'] ?? ''}',
      options: ((j['options'] as List?) ?? const [])
          .whereType<Map>()
          .map(
            (o) => (
              label: '${o['label'] ?? o['value'] ?? ''}',
              value: '${o['value'] ?? ''}',
              home: o['home'] != false,
            ),
          )
          .toList(),
      showWhenKey: '${showWhen['key'] ?? ''}',
      showWhenEquals: showWhen['equals']?.toString(),
      showWhenOneOf: ((showWhen['oneOf'] as List?) ?? const [])
          .map((e) => '$e')
          .toList(),
      searchable: j['searchable'] == true,
      min: j['min'] as num?,
      max: j['max'] as num?,
    );
  }
}

/// An imported plain-text WeBox source (`.webox.js`).
class WeboxSource {
  const WeboxSource({
    required this.id,
    required this.name,
    required this.script,
    this.version = '',
    this.icon = '',
    this.api = '',
    this.requires = const [],
    this.cacheList = 120,
    this.cacheDetail = 60,
    this.cacheFilters = 3600,
    this.settingsFields = const [],
    this.settings = const {},
    this.sourceUrl = '',
    this.generation = 1,
  });
  final String id;
  final String name;
  final String script;
  final String version;
  final String icon;
  final String api;
  final List<String> requires;
  final int cacheList;
  final int cacheDetail;
  final int cacheFilters;
  final List<WeboxField> settingsFields;

  /// User values; may contain secrets (cookies) — never log these.
  final Map<String, Object?> settings;
  final String sourceUrl;

  /// Bumped when settings change so scripts drop their snapshots.
  final int generation;

  bool get needsCompute => requires.contains('compute');

  /// Settings with field defaults filled in, as scripts expect.
  Map<String, Object?> get effectiveSettings {
    final out = <String, Object?>{};
    for (final f in settingsFields) {
      if (f.defaultValue != null) out[f.key] = f.defaultValue;
    }
    out.addAll(settings);
    return out;
  }

  WeboxSource copyWith({
    Map<String, Object?>? settings,
    int? generation,
    String? script,
    String? name,
    String? sourceUrl,
  }) => WeboxSource(
    id: id,
    name: name ?? this.name,
    script: script ?? this.script,
    version: version,
    icon: icon,
    api: api,
    requires: requires,
    cacheList: cacheList,
    cacheDetail: cacheDetail,
    cacheFilters: cacheFilters,
    settingsFields: settingsFields,
    settings: settings ?? this.settings,
    sourceUrl: sourceUrl ?? this.sourceUrl,
    generation: generation ?? this.generation,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'script': script,
    'version': version,
    'icon': icon,
    'api': api,
    'requires': requires,
    'cacheList': cacheList,
    'cacheDetail': cacheDetail,
    'cacheFilters': cacheFilters,
    'settingsFields': settingsFields.map((f) => f.toJson()).toList(),
    'settings': settings,
    'sourceUrl': sourceUrl,
    'generation': generation,
  };

  factory WeboxSource.fromJson(Map<String, dynamic> j) => WeboxSource(
    id: '${j['id'] ?? ''}',
    name: '${j['name'] ?? j['id'] ?? ''}',
    script: '${j['script'] ?? ''}',
    version: '${j['version'] ?? ''}',
    icon: '${j['icon'] ?? ''}',
    api: '${j['api'] ?? ''}',
    requires: ((j['requires'] as List?) ?? const []).map((e) => '$e').toList(),
    cacheList: (j['cacheList'] as num?)?.toInt() ?? 120,
    cacheDetail: (j['cacheDetail'] as num?)?.toInt() ?? 60,
    cacheFilters: (j['cacheFilters'] as num?)?.toInt() ?? 3600,
    settingsFields: ((j['settingsFields'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => WeboxField.fromJson(Map<String, dynamic>.from(e)))
        .toList(),
    settings: j['settings'] is Map
        ? Map<String, Object?>.from(j['settings'] as Map)
        : const {},
    sourceUrl: '${j['sourceUrl'] ?? ''}',
    generation: (j['generation'] as num?)?.toInt() ?? 1,
  );
}

class WeboxItem {
  const WeboxItem({
    required this.id,
    required this.title,
    this.kind = 'unknown',
    this.poster = '',
    this.subtitle = '',
    this.ratingLabel = '',
  });
  final String id;
  final String title;
  final String kind;
  final String poster;
  final String subtitle;
  final String ratingLabel;

  factory WeboxItem.fromJson(Map<String, dynamic> j) {
    final rating = j['rating'] is Map
        ? Map<String, dynamic>.from(j['rating'] as Map)
        : const <String, dynamic>{};
    final value = rating['value'];
    return WeboxItem(
      id: '${j['id'] ?? ''}',
      title: '${j['title'] ?? ''}',
      kind: '${j['kind'] ?? 'unknown'}',
      poster: '${j['poster'] ?? ''}',
      subtitle: '${j['subtitle'] ?? ''}',
      ratingLabel: value == null
          ? ''
          : '${rating['label'] ?? '评分'} $value',
    );
  }
}

class WeboxPage {
  const WeboxPage({required this.items, this.nextCursor});
  final List<WeboxItem> items;
  final String? nextCursor;
}

class WeboxEpisode {
  const WeboxEpisode({required this.id, required this.name});
  final String id;
  final String name;
}

class WeboxGroup {
  const WeboxGroup({required this.id, required this.name, required this.episodes});
  final String id;
  final String name;
  final List<WeboxEpisode> episodes;
}

class WeboxDetail {
  const WeboxDetail({
    required this.id,
    this.title = '',
    this.poster = '',
    this.summary = '',
    this.groups = const [],
  });
  final String id;
  final String title;
  final String poster;
  final String summary;
  final List<WeboxGroup> groups;
}

class WeboxPlaySource {
  const WeboxPlaySource({
    required this.id,
    required this.name,
    required this.url,
    this.mime = '',
    this.headers = const {},
  });
  final String id;
  final String name;
  final String url;
  final String mime;
  final Map<String, String> headers;
  bool get isHls =>
      mime.contains('mpegurl') || url.split('?').first.endsWith('.m3u8');
}

/// Structured error from a WeBox script's `ctx.fail`.
class WeboxException implements Exception {
  const WeboxException(this.code, this.message, {this.details});
  final String code;
  final String message;
  final Map<String, dynamic>? details;

  List<String> get fields =>
      ((details?['fields'] as List?) ?? const []).map((e) => '$e').toList();

  String get userMessage {
    switch (code) {
      case 'CONFIG_REQUIRED':
        return '源配置不完整：$message（点源设置补齐）';
      case 'AUTH_REQUIRED':
        return '站点要求验证/登录：$message（可在源设置里填 Cookie）';
      case 'RATE_LIMITED':
        final retry = details?['retryAfterSeconds'];
        return '站点限流：$message${retry == null ? '' : '，约 $retry 秒后重试'}';
      case 'NOT_FOUND':
        return '内容不存在：$message';
      case 'UNSUPPORTED':
        return '不支持：$message';
      case 'TIMEOUT':
        return '请求超时：$message';
      case 'NETWORK':
        return '网络失败：$message';
      case 'CANCELLED':
        return '已取消';
      default:
        return message;
    }
  }

  @override
  String toString() => userMessage;
}

/// Runs plain-text WeBox sources in the JavaScriptCore sandbox.
/// Same native bridge and safety caps as the drpy engine; results are
/// cached per the source's declared `cache` seconds.
class WeboxService {
  WeboxService({
    http.Client? client,
    Future<String> Function(String script, Duration timeout)? runner,
  }) : _client = client ?? http.Client(),
       _runner = runner;

  final http.Client _client;
  final Future<String> Function(String script, Duration timeout)? _runner;

  static const _channel = MethodChannel('omniverse/js_spider');
  static const maxScriptBytes = 2 * 1024 * 1024;

  final Map<String, ({Object? value, DateTime at})> _resultCache = {};

  /// True for encrypted WeBox scripts, which we refuse to run.
  static bool isEncrypted(String text) =>
      text.trimLeft().startsWith('WBXJS1.');

  static String encryptedMessage =
      '这是加密的 WeBox 源（.webox.enc / WBXJS1），密钥在 WeBox App 内，'
      '星幕无法解密运行。请导入明文 .webox.js 源。';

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
      throw const WeboxException(
        'UNSUPPORTED',
        'WeBox 源只在 iOS 版可用（JavaScriptCore 桥未注册）',
      );
    } on TimeoutException {
      throw WeboxException(
        'TIMEOUT',
        '源执行超时（${timeout.inSeconds} 秒），已熔断，请重试或换源',
      );
    } on PlatformException catch (e) {
      throw WeboxException('INVALID_RESPONSE', 'JS 引擎执行失败：${e.message ?? e.code}');
    }
  }

  Future<Object?> _call(
    WeboxSource source,
    String method,
    Map<String, Object?> req, {
    Duration timeout = const Duration(seconds: 60),
    int cacheSeconds = 0,
    bool refresh = false,
  }) async {
    // Cache key hashes settings (may hold cookies) instead of storing
    // them in plain text.
    final cacheKey =
        '${source.id}|$method|${jsonEncode(req)}|'
        '${jsonEncode(source.effectiveSettings).hashCode}';
    if (cacheSeconds > 0 && !refresh) {
      final hit = _resultCache[cacheKey];
      if (hit != null &&
          DateTime.now().difference(hit.at).inSeconds < cacheSeconds) {
        return hit.value;
      }
    }
    final driver =
        '__omniWeboxRun(${jsonEncode(method)}, '
        '${jsonEncode(jsonEncode(req))}, '
        '${jsonEncode(jsonEncode(source.effectiveSettings))}, '
        '${source.generation});';
    final raw = await _runNative(
      '$jsSpiderPrelude\n$weboxPrelude\n${source.script}\n$driver',
      timeout,
    );
    Object? envelope;
    try {
      envelope = jsonDecode(raw);
    } catch (_) {
      throw WeboxException(
        'INVALID_RESPONSE',
        '源「${source.name}」返回了无法解析的结果',
      );
    }
    if (envelope is! Map) {
      throw WeboxException(
        'INVALID_RESPONSE',
        '源「${source.name}」返回了无法解析的结果',
      );
    }
    if (envelope['ok'] != true) {
      final error = envelope['error'];
      if (error is Map) {
        throw WeboxException(
          '${error['code'] ?? 'INVALID_RESPONSE'}',
          '${error['message'] ?? '未知错误'}',
          details: error['details'] is Map
              ? Map<String, dynamic>.from(error['details'] as Map)
              : null,
        );
      }
      throw WeboxException('INVALID_RESPONSE', '${error ?? '未知错误'}');
    }
    final value = envelope['value'];
    if (cacheSeconds > 0) {
      _resultCache[cacheKey] = (value: value, at: DateTime.now());
    }
    return value;
  }

  /// Validate + describe a script without running its network methods.
  Future<WeboxSource> inspect(
    String script, {
    String sourceUrl = '',
    Map<String, Object?> settings = const {},
  }) async {
    if (isEncrypted(script)) {
      throw WeboxException('UNSUPPORTED', encryptedMessage);
    }
    if (script.length > maxScriptBytes) {
      throw const WeboxException('UNSUPPORTED', '源脚本过大（>2MB），已拒绝');
    }
    if (!script.contains('WeBox.define')) {
      throw const WeboxException(
        'INVALID_RESPONSE',
        '脚本里没有 WeBox.define，不是 WeBox 明文源',
      );
    }
    final probe = WeboxSource(id: '_probe', name: '_probe', script: script);
    final value = await _call(
      probe,
      '__inspect',
      const {},
      timeout: const Duration(seconds: 15),
    );
    if (value is! Map) {
      throw const WeboxException('INVALID_RESPONSE', '无法读取源信息');
    }
    final meta = Map<String, dynamic>.from(value);
    final id = '${meta['id'] ?? ''}';
    final name = '${meta['name'] ?? ''}';
    if (id.isEmpty || name.isEmpty) {
      throw const WeboxException('INVALID_RESPONSE', '源缺少 id/name');
    }
    final cache = meta['cache'] is Map
        ? Map<String, dynamic>.from(meta['cache'] as Map)
        : const <String, dynamic>{};
    final settingsMeta = meta['settings'] is Map
        ? Map<String, dynamic>.from(meta['settings'] as Map)
        : const <String, dynamic>{};
    return WeboxSource(
      id: id,
      name: name,
      script: script,
      version: '${meta['version'] ?? ''}',
      icon: '${meta['icon'] ?? ''}',
      api: '${meta['api'] ?? ''}',
      requires: ((meta['requires'] as List?) ?? const [])
          .map((e) => '$e')
          .toList(),
      cacheList: (cache['list'] as num?)?.toInt() ?? 120,
      cacheDetail: (cache['detail'] as num?)?.toInt() ?? 60,
      cacheFilters: (cache['filters'] as num?)?.toInt() ?? 3600,
      settingsFields: ((settingsMeta['fields'] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => WeboxField.fromJson(Map<String, dynamic>.from(e)))
          .where((f) => f.key.isNotEmpty)
          .toList(),
      settings: settings,
      sourceUrl: sourceUrl,
    );
  }

  /// Import from a URL or pasted script text.
  Future<WeboxSource> importInput(String input) async {
    final text = input.trim();
    if (text.isEmpty) {
      throw const WeboxException('CONFIG_REQUIRED', '请粘贴 .webox.js 链接或脚本内容');
    }
    if (isEncrypted(text)) {
      throw WeboxException('UNSUPPORTED', encryptedMessage);
    }
    if (text.startsWith('http://') || text.startsWith('https://')) {
      if (text.split('?').first.toLowerCase().endsWith('.enc')) {
        throw WeboxException('UNSUPPORTED', encryptedMessage);
      }
      final res = await _client
          .get(
            Uri.parse(text),
            headers: const {
              'User-Agent':
                  'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) '
                  'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 '
                  'Mobile/15E148 Safari/604.1',
            },
          )
          .timeout(const Duration(seconds: 25));
      if (res.statusCode != 200) {
        throw WeboxException('NETWORK', '下载源脚本失败 HTTP ${res.statusCode}');
      }
      final script = utf8.decode(res.bodyBytes, allowMalformed: true);
      return inspect(script, sourceUrl: text);
    }
    return inspect(text);
  }

  Future<List<WeboxField>> filters(
    WeboxSource source, {
    bool refresh = false,
  }) async {
    final value = await _call(
      source,
      'filters',
      const {},
      cacheSeconds: source.cacheFilters,
      refresh: refresh,
    );
    if (value is! List) return const [];
    return value
        .whereType<Map>()
        .map((e) => WeboxField.fromJson(Map<String, dynamic>.from(e)))
        .where((f) => f.key.isNotEmpty)
        .toList();
  }

  WeboxPage _pageFrom(Object? value) {
    if (value is! Map) return const WeboxPage(items: []);
    final items = ((value['items'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => WeboxItem.fromJson(Map<String, dynamic>.from(e)))
        .where((i) => i.id.isNotEmpty && i.title.isNotEmpty)
        .take(1000)
        .toList();
    final cursor = value['nextCursor'];
    return WeboxPage(
      items: items,
      nextCursor: cursor == null ? null : '$cursor',
    );
  }

  Future<WeboxPage> list(
    WeboxSource source, {
    Map<String, String> filters = const {},
    String? cursor,
    bool refresh = false,
    bool home = false,
  }) async {
    final value = await _call(
      source,
      'list',
      {
        'filters': filters,
        'cursor': cursor,
        'refresh': refresh,
        if (home) 'surface': 'home',
      },
      cacheSeconds: source.cacheList,
      refresh: refresh,
    );
    return _pageFrom(value);
  }

  Future<WeboxPage> search(
    WeboxSource source,
    String query, {
    Map<String, String> filters = const {},
    String? cursor,
    bool refresh = false,
  }) async {
    final value = await _call(
      source,
      'search',
      {
        'query': query,
        'filters': filters,
        'cursor': cursor,
        'refresh': refresh,
      },
      cacheSeconds: source.cacheList,
      refresh: refresh,
    );
    return _pageFrom(value);
  }

  Future<WeboxDetail> detail(
    WeboxSource source,
    String id, {
    bool refresh = false,
  }) async {
    final value = await _call(
      source,
      'detail',
      {'id': id, 'refresh': refresh},
      cacheSeconds: source.cacheDetail,
      refresh: refresh,
    );
    if (value is! Map) {
      throw const WeboxException('INVALID_RESPONSE', '详情返回格式不对');
    }
    final j = Map<String, dynamic>.from(value);
    return WeboxDetail(
      id: '${j['id'] ?? id}',
      title: '${j['title'] ?? ''}',
      poster: '${j['poster'] ?? ''}',
      summary: '${j['summary'] ?? ''}',
      groups: ((j['groups'] as List?) ?? const [])
          .whereType<Map>()
          .map((g) {
            final gm = Map<String, dynamic>.from(g);
            return WeboxGroup(
              id: '${gm['id'] ?? ''}',
              name: '${gm['name'] ?? ''}',
              episodes: ((gm['episodes'] as List?) ?? const [])
                  .whereType<Map>()
                  .map(
                    (e) => WeboxEpisode(
                      id: '${e['id'] ?? ''}',
                      name: '${e['name'] ?? ''}',
                    ),
                  )
                  .toList(),
            );
          })
          .toList(),
    );
  }

  Future<List<WeboxPlaySource>> play(
    WeboxSource source, {
    required String contentId,
    required String groupId,
    required String episodeId,
  }) async {
    final value = await _call(
      source,
      'play',
      {
        'contentId': contentId,
        'groupId': groupId,
        'episodeId': episodeId,
        'purpose': 'playback',
        'refresh': false,
      },
      timeout: const Duration(seconds: 90),
    );
    if (value is! Map) return const [];
    return ((value['sources'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) {
          final j = Map<String, dynamic>.from(e);
          return WeboxPlaySource(
            id: '${j['id'] ?? ''}',
            name: '${j['name'] ?? ''}',
            url: '${j['url'] ?? ''}',
            mime: '${j['mime'] ?? ''}',
            headers: j['headers'] is Map
                ? (j['headers'] as Map).map(
                    (k, v) => MapEntry('$k', '$v'),
                  )
                : const {},
          );
        })
        .where((s) => s.url.startsWith('http'))
        .toList();
  }

  void clearCache([String? sourceId]) {
    if (sourceId == null) {
      _resultCache.clear();
    } else {
      _resultCache.removeWhere((k, _) => k.startsWith('$sourceId|'));
    }
  }
}
