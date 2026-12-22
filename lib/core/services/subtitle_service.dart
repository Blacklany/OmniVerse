import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/media_models.dart';

/// Real subtitle lookup: OpenSubtitles v3 (Stremio protocol, no key),
/// Assrt / SubDL when the user supplies their own key.
/// No results means an empty list — never fabricated cues.
class SubtitleService {
  SubtitleService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const Duration _timeout = Duration(seconds: 12);

  Future<List<SubtitleItem>> searchSubtitles({
    required String query,
    required String mediaId,
    required String mediaType,
    required List<SubtitleProvider> providers,
    bool preferChinese = true,
  }) async {
    final results = <SubtitleItem>[];
    for (final provider in providers) {
      if (!provider.enabled) continue;
      try {
        if (provider.type == 'stremio' && mediaId.startsWith('tt')) {
          final uri = Uri.parse(
            '${provider.endpoint}/subtitles/$mediaType/${Uri.encodeComponent(mediaId)}.json',
          );
          final res = await _client.get(uri).timeout(_timeout);
          if (res.statusCode != 200) continue;
          final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
          final list =
              (data['subtitles'] as List?)?.whereType<Map<String, dynamic>>() ??
              const [];
          for (final sub in list.take(40)) {
            final lang = sub['lang']?.toString().toLowerCase() ?? 'und';
            final url = sub['url']?.toString();
            if (url == null || url.isEmpty) continue;
            results.add(
              SubtitleItem(
                id: sub['id']?.toString() ?? 'os_${results.length}',
                title: '$query [${_formatLang(lang)}]',
                language: _formatLang(lang),
                providerName: provider.name,
                format: url.endsWith('.vtt') ? 'vtt' : 'srt',
                url: url,
              ),
            );
          }
        } else if (provider.type == 'assrt' && provider.apiKey.isNotEmpty) {
          final uri = Uri.parse(
            '${provider.endpoint}?token=${Uri.encodeComponent(provider.apiKey)}&q=${Uri.encodeComponent(query)}&cnt=10',
          );
          final res = await _client.get(uri).timeout(_timeout);
          if (res.statusCode != 200) continue;
          final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
          final subs =
              ((data['sub'] as Map?)?['subs'] as List?)
                  ?.whereType<Map<String, dynamic>>() ??
              const [];
          for (final s in subs) {
            results.add(
              SubtitleItem(
                id: 'assrt_${s['id']}',
                title:
                    s['native_name']?.toString() ??
                    s['videoname']?.toString() ??
                    query,
                language: ((s['lang'] as Map?)?['desc']?.toString()) ?? '简体中文',
                providerName: provider.name,
                format: (s['subtype']?.toString() ?? 'srt').toLowerCase(),
                isBilingual: (s['native_name']?.toString() ?? '').contains('双语'),
              ),
            );
          }
        } else if (provider.type == 'subdl' && provider.apiKey.isNotEmpty) {
          final uri = Uri.parse(
            '${provider.endpoint}?api_key=${Uri.encodeComponent(provider.apiKey)}&film_name=${Uri.encodeComponent(query)}&languages=ZH,ZH_BG',
          );
          final res = await _client.get(uri).timeout(_timeout);
          if (res.statusCode != 200) continue;
          final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
          final subs =
              (data['subtitles'] as List?)?.whereType<Map<String, dynamic>>() ??
              const [];
          for (final s in subs.take(10)) {
            final rawUrl = s['url']?.toString();
            results.add(
              SubtitleItem(
                id: 'subdl_${s['sd_id'] ?? results.length}',
                title: s['release_name']?.toString() ?? query,
                language: _formatLang(s['lang']?.toString() ?? 'zh'),
                providerName: provider.name,
                format: 'srt',
                url: rawUrl == null
                    ? null
                    : (rawUrl.startsWith('http')
                          ? rawUrl
                          : 'https://dl.subdl.com$rawUrl'),
              ),
            );
          }
        }
      } catch (_) {
        continue;
      }
    }
    if (preferChinese) {
      results.sort((a, b) {
        final aZh = a.language.contains('中') ? 0 : 1;
        final bZh = b.language.contains('中') ? 0 : 1;
        return aZh.compareTo(bZh);
      });
    }
    return results;
  }

  /// Downloads and parses the actual subtitle file for [item].
  Future<List<SubtitleCue>> fetchCues(SubtitleItem item) async {
    final url = item.url;
    if (url == null || url.isEmpty) return const [];
    final res = await _client.get(Uri.parse(url)).timeout(_timeout);
    if (res.statusCode != 200) {
      throw Exception('字幕下载失败：HTTP ${res.statusCode}');
    }
    return parseSrtOrVtt(utf8.decode(res.bodyBytes, allowMalformed: true));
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
