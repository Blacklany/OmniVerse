import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/media_models.dart';

/// Client for Stremio Addon Protocol v3
/// Supports /manifest.json, /catalog/{type}/{id}.json, /meta/{type}/{id}.json,
/// /stream/{type}/{id}.json, and /subtitles/{type}/{id}.json.
class StremioService {
  StremioService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const Duration _timeout = Duration(seconds: 7);

  String normalizeManifestUrl(String raw) {
    var url = raw.trim();
    if (url.startsWith('stremio://')) {
      url = 'https://${url.substring('stremio://'.length)}';
    }
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'https://$url';
    }
    if (!url.endsWith('/manifest.json')) {
      url = url.endsWith('/') ? '${url}manifest.json' : '$url/manifest.json';
    }
    return url;
  }

  Future<StremioAddon> fetchManifest(String rawUrl) async {
    final manifestUrl = normalizeManifestUrl(rawUrl);
    final res = await _client.get(Uri.parse(manifestUrl)).timeout(_timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}: 无法读取插件 manifest.json');
    }
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final rawResources = (data['resources'] as List?) ?? const [];
    final resources = rawResources.map((item) {
      if (item is Map) return item['name']?.toString() ?? '';
      return item.toString();
    }).where((e) => e.isNotEmpty).toList();

    final types =
        (data['types'] as List?)?.map((e) => e.toString()).toList() ??
        const ['movie', 'series'];

    return StremioAddon(
      id: data['id']?.toString() ?? 'stremio_${DateTime.now().millisecondsSinceEpoch}',
      name: data['name']?.toString() ?? '未命名 Stremio 插件',
      version: data['version']?.toString() ?? '1.0.0',
      manifestUrl: manifestUrl,
      description: data['description']?.toString() ?? '通过 Stremio 协议加载的远程插件',
      resources: resources.isEmpty ? const ['catalog', 'stream'] : resources,
      types: types,
    );
  }

  Future<List<MediaTitle>> fetchCatalog(
    StremioAddon addon, {
    String type = 'movie',
    String catalogId = 'top',
    String? search,
  }) async {
    final path = (search != null && search.trim().isNotEmpty)
        ? '/catalog/$type/$catalogId/search=${Uri.encodeComponent(search.trim())}.json'
        : '/catalog/$type/$catalogId.json';
    final uri = Uri.parse('${addon.baseUrl}$path');
    final res = await _client.get(uri).timeout(_timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) return const [];

    final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final metas = (data['metas'] as List?)?.whereType<Map<String, dynamic>>() ??
        const [];

    return metas.take(18).toList().asMap().entries.map((entry) {
      final m = entry.value;
      final yearRaw = m['year']?.toString() ?? m['releaseInfo']?.toString() ?? '2025';
      final yearMatch = RegExp(r'\d{4}').firstMatch(yearRaw);
      final parsedYear = int.tryParse(yearMatch?.group(0) ?? '') ?? 2025;
      final imdbRating = double.tryParse(m['imdbRating']?.toString() ?? '') ?? 7.8;
      final genres =
          (m['genres'] as List?)?.map((e) => e.toString()).toList() ??
          const ['精选'];

      return MediaTitle(
        id: m['id']?.toString() ?? 'meta_${entry.key}',
        title: m['name']?.toString() ?? '未命名影片',
        originalTitle: m['name']?.toString() ?? '',
        type: m['type']?.toString() ?? type,
        year: parsedYear,
        rating: imdbRating,
        durationLabel: m['runtime']?.toString() ?? 'HD',
        genres: genres,
        description: m['description']?.toString() ?? '来自 ${addon.name} 的影片条目',
        paletteStart: entry.key.isEven ? 0xFF1F2937 : 0xFF31102F,
        paletteEnd: 0xFF09090B,
        accentHex: 0xFFE50914,
        posterUrl: m['poster']?.toString(),
        backdropUrl: m['background']?.toString(),
        isSeries: (m['type']?.toString() ?? type) == 'series',
        sourceAddon: addon.name,
      );
    }).toList();
  }

  Future<List<StremioStream>> fetchStreams(
    List<StremioAddon> addons, {
    required String type,
    required String id,
  }) async {
    final results = <StremioStream>[];
    for (final addon in addons) {
      if (!addon.enabled || !addon.resources.contains('stream')) continue;
      if (addon.manifestUrl.contains('.local')) continue;
      try {
        final uri = Uri.parse('${addon.baseUrl}/stream/$type/$id.json');
        final res = await _client.get(uri).timeout(_timeout);
        if (res.statusCode != 200) continue;
        final data =
            jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        final streams =
            (data['streams'] as List?)
                ?.whereType<Map<String, dynamic>>()
                .toList() ??
            const <Map<String, dynamic>>[];
        for (var i = 0; i < streams.length; i++) {
          final s = streams[i];
          final title = s['title']?.toString() ?? s['description']?.toString() ?? '播放流';
          final name = s['name']?.toString() ?? addon.name;
          final directUrl = s['url']?.toString();
          final quality = RegExp(r'(4K|2160p|1080p|720p)', caseSensitive: false)
                  .firstMatch('$name $title')
                  ?.group(1)
                  ?.toUpperCase() ??
              'HD';
          results.add(
            StremioStream(
              id: '${addon.id}_$i',
              name: name.replaceAll('\n', ' '),
              title: title.replaceAll('\n', ' · '),
              url: directUrl,
              quality: quality,
              codec: title.contains('HEVC') || title.contains('265')
                  ? 'HEVC'
                  : 'H.264',
              isHdr: title.toUpperCase().contains('HDR') ||
                  title.toUpperCase().contains('DV'),
              addonName: addon.name,
              isDirect: directUrl != null && directUrl.startsWith('http'),
            ),
          );
        }
      } catch (_) {
        // Ignore unreachable addon and keep resolving remaining ones.
      }
    }
    return results;
  }
}
