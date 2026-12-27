import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/media_models.dart';

/// Stremio Addon Protocol v3 client: manifest / catalog / meta / stream.
/// Failures throw readable errors instead of silently returning empty,
/// except per-addon stream lookup where one dead addon must not hide others.
class StremioService {
  StremioService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const Duration _timeout = Duration(seconds: 12);

  String normalizeManifestUrl(String raw) {
    var url = raw.trim();
    if (url.startsWith('stremio://')) {
      url = 'https://${url.substring('stremio://'.length)}';
    }
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'https://$url';
    }
    final uri = Uri.parse(url);
    if (uri.path.endsWith('/manifest.json')) return url;
    final path = uri.path.endsWith('/')
        ? '${uri.path}manifest.json'
        : '${uri.path}/manifest.json';
    return uri.replace(path: path).toString();
  }

  Future<StremioAddon> fetchManifest(String rawUrl) async {
    final manifestUrl = normalizeManifestUrl(rawUrl);
    final res = await _client.get(Uri.parse(manifestUrl)).timeout(_timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}：无法读取插件 manifest.json');
    }
    final decoded = jsonDecode(utf8.decode(res.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('不是有效的 Stremio manifest（应为 JSON 对象）');
    }
    final data = decoded;
    final id = data['id']?.toString() ?? '';
    final name = data['name']?.toString() ?? '';
    if (id.isEmpty || name.isEmpty) {
      throw const FormatException('manifest 缺少 id/name，不是有效的 Stremio 插件');
    }
    final resources = ((data['resources'] as List?) ?? const [])
        .map((item) => item is Map ? item['name']?.toString() ?? '' : item.toString())
        .where((e) => e.isNotEmpty)
        .toList();
    if (resources.isEmpty) {
      throw const FormatException('manifest 没有声明 resources，无法使用');
    }
    final types =
        (data['types'] as List?)?.map((e) => e.toString()).toList() ??
        const ['movie', 'series'];
    final catalogs = ((data['catalogs'] as List?) ?? const [])
        .whereType<Map>()
        .map(
          (m) => {
            'type': m['type']?.toString() ?? 'movie',
            'id': m['id']?.toString() ?? 'top',
            'name': m['name']?.toString() ?? '',
          },
        )
        .toList();
    return StremioAddon(
      id: id,
      name: name,
      version: data['version']?.toString() ?? '1.0.0',
      manifestUrl: manifestUrl,
      description: data['description']?.toString() ?? '',
      resources: resources,
      types: types,
      catalogs: catalogs,
    );
  }

  String _catalogIdFor(StremioAddon addon, String type, String? explicit) {
    if (explicit != null) return explicit;
    for (final c in addon.catalogs) {
      if (c['type'] == type) return c['id'] ?? 'top';
    }
    return 'top';
  }

  Future<List<MediaTitle>> fetchCatalog(
    StremioAddon addon, {
    String type = 'movie',
    String? catalogId,
    String? search,
    Duration timeout = _timeout,
  }) async {
    final id = _catalogIdFor(addon, type, catalogId);
    final path = (search != null && search.trim().isNotEmpty)
        ? '/catalog/$type/$id/search=${Uri.encodeComponent(search.trim())}.json'
        : '/catalog/$type/$id.json';
    final res = await _client
        .get(Uri.parse('${addon.baseUrl}$path'))
        .timeout(timeout);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('${addon.name} 片库请求失败：HTTP ${res.statusCode}');
    }
    final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final metas =
        (data['metas'] as List?)?.whereType<Map<String, dynamic>>() ?? const [];
    return metas.take(60).map((m) => _metaToTitle(m, type, addon.name)).toList();
  }

  MediaTitle _metaToTitle(Map<String, dynamic> m, String type, String addonName) {
    final yearRaw = m['year']?.toString() ?? m['releaseInfo']?.toString() ?? '';
    final yearMatch = RegExp(r'\d{4}').firstMatch(yearRaw);
    final itemType = m['type']?.toString() ?? type;
    return MediaTitle(
      id: m['id']?.toString() ?? '',
      title: m['name']?.toString() ?? '未命名影片',
      originalTitle: m['name']?.toString() ?? '',
      type: itemType,
      year: int.tryParse(yearMatch?.group(0) ?? '') ?? 0,
      rating: double.tryParse(m['imdbRating']?.toString() ?? '') ?? 0,
      durationLabel: m['runtime']?.toString() ?? '',
      genres: (m['genres'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      description: m['description']?.toString() ?? '',
      paletteStart: 0xFF1F2937,
      paletteEnd: 0xFF09090B,
      accentHex: 0xFFE50914,
      posterUrl: m['poster']?.toString(),
      backdropUrl: m['background']?.toString(),
      isSeries: itemType == 'series',
      sourceAddon: addonName,
    );
  }

  /// Full meta (description/cast/episodes) from a meta-capable addon.
  Future<MediaTitle?> fetchMeta(
    List<StremioAddon> addons,
    MediaTitle base,
  ) async {
    for (final addon in addons.where(
      (a) => a.enabled && a.resources.contains('meta'),
    )) {
      try {
        final uri = Uri.parse(
          '${addon.baseUrl}/meta/${base.type}/${Uri.encodeComponent(base.id)}.json',
        );
        final res = await _client.get(uri).timeout(_timeout);
        if (res.statusCode != 200) continue;
        final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        final meta = data['meta'];
        if (meta is! Map<String, dynamic>) continue;
        final videos = (meta['videos'] as List?)?.whereType<Map>() ?? const [];
        final episodes = <StremioEpisode>[];
        for (final v in videos) {
          final season = (v['season'] as num?)?.toInt() ?? 0;
          final episode = (v['episode'] as num?)?.toInt() ?? 0;
          if (season == 0 && episode == 0) continue;
          episodes.add(
            StremioEpisode(
              id: v['id']?.toString() ?? '${base.id}:$season:$episode',
              season: season,
              episode: episode,
              title: v['title']?.toString() ?? v['name']?.toString() ?? '第 $episode 集',
              overview: v['overview']?.toString() ?? '',
            ),
          );
        }
        episodes.sort((a, b) {
          final s = a.season.compareTo(b.season);
          return s != 0 ? s : a.episode.compareTo(b.episode);
        });
        return base.copyWith(
          description: meta['description']?.toString() ?? base.description,
          genres:
              (meta['genres'] as List?)?.map((e) => e.toString()).toList() ??
              base.genres,
          cast:
              (meta['cast'] as List?)?.map((e) => e.toString()).toList() ??
              base.cast,
          director: (meta['director'] as List?)?.join(' / ') ?? base.director,
          rating: double.tryParse(meta['imdbRating']?.toString() ?? '') ?? base.rating,
          durationLabel: meta['runtime']?.toString() ?? base.durationLabel,
          posterUrl: meta['poster']?.toString(),
          backdropUrl: meta['background']?.toString(),
          episodes: episodes,
        );
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  /// Similar titles: same-genre catalog from a catalog-capable addon
  /// (some catalog addons support the genre extra). Returns empty when the
  /// title has no genre or no addon answers — the UI then simply
  /// does not show the section instead of inventing recommendations.
  Future<List<MediaTitle>> fetchSimilar(
    List<StremioAddon> addons,
    MediaTitle base,
  ) async {
    if (base.genres.isEmpty) return const [];
    final genre = base.genres.first;
    for (final addon in addons.where(
      (a) => a.enabled && a.resources.contains('catalog'),
    )) {
      try {
        final id = _catalogIdFor(addon, base.type, null);
        final path =
            '/catalog/${base.type}/$id/genre=${Uri.encodeComponent(genre)}.json';
        final res = await _client
            .get(Uri.parse('${addon.baseUrl}$path'))
            .timeout(_timeout);
        if (res.statusCode != 200) continue;
        final data =
            jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        final metas =
            (data['metas'] as List?)?.whereType<Map<String, dynamic>>() ??
            const [];
        final items = metas
            .map((m) => _metaToTitle(m, base.type, addon.name))
            .toList();
        final similar = filterSimilar(items, base);
        if (similar.isNotEmpty) return similar;
      } catch (_) {
        continue;
      }
    }
    return const [];
  }

  /// Drop the title itself and duplicates, cap the row. Pure.
  static List<MediaTitle> filterSimilar(
    List<MediaTitle> items,
    MediaTitle base, {
    int limit = 12,
  }) {
    final seen = <String>{base.id};
    final out = <MediaTitle>[];
    for (final item in items) {
      if (item.id.isEmpty || !seen.add(item.id)) continue;
      out.add(item);
      if (out.length >= limit) break;
    }
    return out;
  }

  Future<List<StremioStream>> fetchStreams(
    List<StremioAddon> addons, {
    required String type,
    required String id,
  }) async {
    final results = <StremioStream>[];
    for (final addon in addons) {
      if (!addon.enabled || !addon.resources.contains('stream')) continue;
      try {
        final uri = Uri.parse(
          '${addon.baseUrl}/stream/$type/${Uri.encodeComponent(id)}.json',
        );
        final res = await _client.get(uri).timeout(_timeout);
        if (res.statusCode != 200) continue;
        final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        final streams =
            (data['streams'] as List?)?.whereType<Map<String, dynamic>>().toList() ??
            const <Map<String, dynamic>>[];
        for (var i = 0; i < streams.length; i++) {
          final s = streams[i];
          final title =
              s['title']?.toString() ?? s['description']?.toString() ?? '播放流';
          final name = s['name']?.toString() ?? addon.name;
          final directUrl = s['url']?.toString();
          final quality =
              RegExp(r'(4K|2160p|1080p|720p)', caseSensitive: false)
                  .firstMatch('$name $title')
                  ?.group(1)
                  ?.toUpperCase() ??
              'HD';
          final infoHash = s['infoHash']?.toString();
          final sizeMatch = RegExp(
            r'(\d+(?:\.\d+)?\s*(?:GB|MB))',
            caseSensitive: false,
          ).firstMatch(title);
          final seedMatch = RegExp(r'👤\s*(\d+)').firstMatch(title) ??
              RegExp(r'(\d+)\s*(?:seeders|做种)', caseSensitive: false)
                  .firstMatch(title);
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
              isHdr:
                  title.toUpperCase().contains('HDR') ||
                  title.toUpperCase().contains('DV'),
              addonName: addon.name,
              isDirect: directUrl != null && directUrl.startsWith('http'),
              sizeLabel: sizeMatch?.group(1)?.toUpperCase() ?? '',
              infoHash: (infoHash == null || infoHash.isEmpty) ? null : infoHash,
              fileIdx: (s['fileIdx'] as num?)?.toInt(),
              sources: (s['sources'] as List?)
                      ?.map((e) => e.toString())
                      .toList() ??
                  const [],
              seeders: int.tryParse(seedMatch?.group(1) ?? ''),
            ),
          );
        }
      } catch (_) {
        continue;
      }
    }
    // Direct-playable streams first.
    results.sort((a, b) => (b.isDirect ? 1 : 0).compareTo(a.isDirect ? 1 : 0));
    return results;
  }
}
