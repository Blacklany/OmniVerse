import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/media_models.dart';
import 'music_source_service.dart';

/// Cross-platform playlist importer supporting:
/// QQ音乐, 网易云音乐, Tidal, Spotify, 酷我, 酷狗, Apple Music,
/// YouTube Music, 波点音乐, 汽水音乐, plus M3U/M3U8, CSV, JSON, and plain text.
class PlaylistImportService {
  PlaylistImportService({http.Client? client})
    : _client = client ?? http.Client();

  final http.Client _client;

  static const Map<String, String> _neteaseHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/120.0 Safari/537.36',
    'Referer': 'https://music.163.com/',
  };

  PlaylistImportPlatform detectPlatform(String input) {
    final lower = input.toLowerCase();
    if (lower.contains('qq.com') || lower.contains('qq音乐')) {
      return PlaylistImportPlatform.qqMusic;
    }
    if (lower.contains('music.163.com') ||
        lower.contains('163cn.tv') ||
        lower.contains('网易云')) {
      return PlaylistImportPlatform.netease;
    }
    if (lower.contains('tidal.com')) return PlaylistImportPlatform.tidal;
    if (lower.contains('open.spotify.com') || lower.contains('spotify.link')) {
      return PlaylistImportPlatform.spotify;
    }
    if (lower.contains('bodian.kuwo.cn') || lower.contains('波点')) {
      return PlaylistImportPlatform.bodian;
    }
    if (lower.contains('kuwo.cn') || lower.contains('酷我')) {
      return PlaylistImportPlatform.kuwo;
    }
    if (lower.contains('kugou.com') || lower.contains('酷狗')) {
      return PlaylistImportPlatform.kugou;
    }
    if (lower.contains('music.apple.com') || lower.contains('apple music')) {
      return PlaylistImportPlatform.appleMusic;
    }
    if (lower.contains('music.youtube.com') || lower.contains('youtu.be')) {
      return PlaylistImportPlatform.youtubeMusic;
    }
    if (lower.contains('qishui') ||
        lower.contains('music.douyin.com') ||
        lower.contains('汽水音乐')) {
      return PlaylistImportPlatform.qishui;
    }
    return PlaylistImportPlatform.fileText;
  }

  /// Parses raw text (URL, share text, M3U/M3U8, CSV, JSON, or "Title - Artist")
  /// and attempts live metadata fetching for supported public playlist links.
  Future<(PlaylistImportPlatform, String, List<ImportedTrackCandidate>)>
  parseInput(String rawInput) async {
    final input = rawInput.trim();
    final platform = detectPlatform(input);

    // 1. JSON export format (TuneMyMusic / Soundiiz / custom JSON)
    if (input.startsWith('[') || input.startsWith('{')) {
      try {
        final decoded = jsonDecode(input);
        final list = decoded is List
            ? decoded
            : (decoded is Map ? (decoded['tracks'] as List? ?? const []) : const []);
        final items = <ImportedTrackCandidate>[];
        for (final entry in list.whereType<Map>()) {
          final title = entry['title']?.toString() ?? entry['name']?.toString() ?? '';
          final artist = entry['artist']?.toString() ?? entry['artists']?.toString() ?? '';
          if (title.isEmpty) continue;
          items.add(
            ImportedTrackCandidate(
              rawTitle: title,
              rawArtist: artist.isEmpty ? '未知艺人' : artist,
              album: entry['album']?.toString() ?? '',
              isrc: entry['isrc']?.toString(),
            ),
          );
        }
        if (items.isNotEmpty) {
          final name = decoded is Map
              ? (decoded['title']?.toString() ?? decoded['name']?.toString() ?? '导入的 JSON 歌单')
              : '导入的 JSON 歌单';
          return (PlaylistImportPlatform.fileText, name, items);
        }
      } catch (_) {}
    }

    // 2. M3U / M3U8 playlist
    if (input.contains('#EXTINF')) {
      final items = <ImportedTrackCandidate>[];
      final lines = input.split(RegExp(r'\r?\n'));
      for (final line in lines) {
        if (!line.startsWith('#EXTINF')) continue;
        final comma = line.indexOf(',');
        if (comma == -1) continue;
        final label = line.substring(comma + 1).trim();
        final parts = label.split(RegExp(r'\s*[-–—]\s*'));
        if (parts.length >= 2) {
          items.add(
            ImportedTrackCandidate(
              rawArtist: parts.first.trim(),
              rawTitle: parts.sublist(1).join(' - ').trim(),
            ),
          );
        } else if (label.isNotEmpty) {
          items.add(ImportedTrackCandidate(rawTitle: label, rawArtist: '未知艺人'));
        }
      }
      if (items.isNotEmpty) {
        return (PlaylistImportPlatform.fileText, '导入的 M3U8 歌单', items);
      }
    }

    // 3. Plain lines ("Title - Artist" or CSV)
    if (!input.startsWith('http://') && !input.startsWith('https://')) {
      final items = <ImportedTrackCandidate>[];
      for (final line in input.split(RegExp(r'\r?\n'))) {
        final t = line.trim();
        if (t.isEmpty || t.startsWith('#')) continue;
        if (t.toLowerCase().startsWith('title,') || t.toLowerCase().startsWith('track,')) {
          continue;
        }
        final sep = t.contains(' - ')
            ? ' - '
            : (t.contains(',') ? ',' : (t.contains(' / ') ? ' / ' : null));
        if (sep != null) {
          final parts = t.split(sep).map((e) => e.replaceAll('"', '').trim()).toList();
          if (parts.length >= 2 && parts[0].isNotEmpty) {
            items.add(
              ImportedTrackCandidate(
                rawTitle: parts[0],
                rawArtist: parts[1].isEmpty ? '未知艺人' : parts[1],
                album: parts.length > 2 ? parts[2] : '',
              ),
            );
          }
        } else {
          items.add(ImportedTrackCandidate(rawTitle: t, rawArtist: '未知艺人'));
        }
      }
      if (items.isNotEmpty) {
        return (platform, '导入的文本歌单', items);
      }
    }

    // 4. NetEase Cloud Music public playlist attempt
    if (platform == PlaylistImportPlatform.netease) {
      final idMatch = RegExp(r'id=(\d+)').firstMatch(input) ??
          RegExp(r'playlist/(\d+)').firstMatch(input);
      if (idMatch != null) {
        final pid = idMatch.group(1)!;
        try {
          final res = await _client
              .get(
                Uri.parse('https://music.163.com/api/playlist/detail?id=$pid'),
                headers: _neteaseHeaders,
              )
              .timeout(const Duration(seconds: 10));
          if (res.statusCode == 200) {
            final data = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
            final result = data['result'] as Map<String, dynamic>?;
            final tracks = (result?['tracks'] as List?)?.whereType<Map>() ?? const [];
            final parsed = tracks.take(500).map((t) {
              final artists = (t['artists'] as List?)
                      ?.whereType<Map>()
                      .map((a) => a['name']?.toString() ?? '')
                      .where((s) => s.isNotEmpty)
                      .join(' / ') ??
                  '未知艺人';
              return ImportedTrackCandidate(
                rawTitle: t['name']?.toString() ?? '',
                rawArtist: artists,
                album: (t['album'] as Map?)?['name']?.toString() ?? '',
              );
            }).where((c) => c.rawTitle.isNotEmpty).toList();
            if (parsed.isNotEmpty) {
              return (
                platform,
                result?['name']?.toString() ?? '网易云导入歌单',
                parsed,
              );
            }
          }
        } catch (e) {
          throw FormatException('网易云歌单读取失败：$e。可改粘贴歌单文本导入。');
        }
      }
      throw const FormatException('没有识别出网易云歌单 ID，请确认链接完整，或改粘贴歌单文本导入。');
    }

    // 5. QQ Music public playlist (verified live against
    // c.y.qq.com getcdinfo: cdlist[0].dissname + songlist[] with
    // name / singer[].name / album.name). Share text may wrap the
    // link, so extract the id from anywhere in the input.
    if (platform == PlaylistImportPlatform.qqMusic) {
      final pid = extractQqPlaylistId(input);
      if (pid == null) {
        throw const FormatException(
          '没有识别出 QQ 歌单 ID，请确认链接完整（形如 y.qq.com/n/ryqq/playlist/数字），'
          '或改粘贴歌单文本导入。',
        );
      }
      try {
        final res = await _client
            .get(
              Uri.parse(
                'https://c.y.qq.com/qzone/fcg-bin/fcg_ucc_getcdinfo_byids_cp.fcg'
                '?type=1&json=1&utf8=1&onlysong=0&new_format=1&disstid=$pid'
                '&format=json&g_tk=5381&loginUin=0&hostUin=0&inCharset=utf8'
                '&outCharset=utf-8&notice=0&platform=yqq.json&needNewCode=0',
              ),
              headers: const {
                'Referer': 'https://y.qq.com/',
                'User-Agent':
                    'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) '
                    'AppleWebKit/605.1.15',
              },
            )
            .timeout(const Duration(seconds: 12));
        if (res.statusCode == 200) {
          final parsed = parseQqPlaylistJson(
            utf8.decode(res.bodyBytes, allowMalformed: true),
          );
          if (parsed != null && parsed.$2.isNotEmpty) {
            return (platform, parsed.$1, parsed.$2);
          }
        }
        throw const FormatException(
          'QQ 歌单读取失败：歌单可能已设为私密或链接失效。'
          '可改粘贴歌单文本（每行「歌名 - 歌手」）导入。',
        );
      } on FormatException {
        rethrow;
      } catch (e) {
        throw FormatException('QQ 歌单读取失败：$e。可改粘贴歌单文本导入。');
      }
    }

    // 6. Other platform links: no fabricated preview. Tell the user
    // exactly what to paste instead.
    if (input.startsWith('http://') || input.startsWith('https://')) {
      throw FormatException(
        '${platform.label} 歌单链接暂时无法直接解析（平台需要登录或未开放接口）。'
        '请在原平台导出/复制歌单文本（每行「歌名 - 歌手」）、M3U、CSV 或 JSON 后粘贴导入，'
        '导入后会用你自己添加的音乐插件匹配播放（没加插件则先按无源保存）。网易云/QQ 公开歌单链接可直接导入。',
      );
    }
    throw const FormatException(
      '没有识别出曲目。请粘贴每行「歌名 - 歌手」的文本，或 M3U / CSV / JSON 歌单内容。',
    );
  }

  /// Matches imported candidates against the user's own music
  /// plugins via [search] (AppState.searchMusic). No builtin source
  /// is consulted; with no plugin added, or when nothing strict-
  /// matches, candidates stay unmatched (no fake track) and are
  /// imported as source-less entries.
  Future<List<ImportedTrackCandidate>> matchOnline(
    List<ImportedTrackCandidate> candidates, {
    required Future<List<MusicTrack>> Function(String keyword) search,
  }) async {
    final out = <ImportedTrackCandidate>[];
    var searchUnavailable = false;
    for (final c in candidates.take(100)) {
      MusicTrack? match;
      if (!searchUnavailable) {
        final keyword = '${c.rawTitle} ${c.rawArtist}'.trim();
        try {
          match = strictMatch(await search(keyword), c.rawTitle, c.rawArtist);
        } catch (e) {
          // No enabled plugin: further searches will fail the same
          // way, stop hammering and import the rest source-less.
          if ('$e'.contains('还没有启用的音乐插件')) {
            searchUnavailable = true;
          }
        }
      }
      out.add(
        c.copyWith(
          matchedTrack: match,
          confidence: match == null ? 0 : 0.95,
        ),
      );
    }
    // Candidates beyond the match cap stay unmatched, not dropped.
    out.addAll(candidates.skip(100));
    return out;
  }

  /// Cross-matches imported candidates against available library / plugin tracks.
  List<ImportedTrackCandidate> matchTracks(
    List<ImportedTrackCandidate> candidates,
    List<MusicTrack> catalog,
  ) {
    return candidates.map((c) {
      MusicTrack? best;
      double bestScore = 0.0;
      for (final track in catalog) {
        double score = 0.0;
        if (c.isrc != null &&
            c.isrc!.isNotEmpty &&
            track.isrc != null &&
            c.isrc!.toLowerCase() == track.isrc!.toLowerCase()) {
          score = 1.0;
        } else {
          final ct = c.rawTitle.toLowerCase();
          final tt = track.title.toLowerCase();
          final ca = c.rawArtist.toLowerCase();
          final ta = track.artist.toLowerCase();
          if (tt == ct || tt.contains(ct) || ct.contains(tt)) score += 0.65;
          if (ta.contains(ca) || ca.contains(ta)) score += 0.3;
        }
        if (score > bestScore) {
          bestScore = score;
          best = track;
        }
      }
      return c.copyWith(
        matchedTrack: bestScore >= 0.55 ? best : null,
        confidence: bestScore.clamp(0.0, 1.0),
      );
    }).toList();
  }

  /// Extracts a QQ playlist id from a share link/text. Covers
  /// /playlist/123, /playsquare/123.html, taoge.html?id=123,
  /// disstid=123 and plain id=123 forms.
  static String? extractQqPlaylistId(String input) {
    for (final pattern in [
      RegExp(r'playlist/(\d+)'),
      RegExp(r'playsquare/(\d+)'),
      RegExp(r'disstid=(\d+)'),
      RegExp(r'taoge[^\s]*[?&]id=(\d+)'),
      RegExp(r'[?&]id=(\d+)'),
    ]) {
      final m = pattern.firstMatch(input);
      if (m != null) return m.group(1);
    }
    return null;
  }

  /// Parses the getcdinfo JSON body into (playlist name, tracks).
  /// Returns null on any shape mismatch — never fabricates tracks.
  static (String, List<ImportedTrackCandidate>)? parseQqPlaylistJson(
    String body,
  ) {
    try {
      final data = jsonDecode(body);
      if (data is! Map) return null;
      final cdlist = data['cdlist'];
      if (cdlist is! List || cdlist.isEmpty || cdlist.first is! Map) {
        return null;
      }
      final cd = cdlist.first as Map;
      final songs = cd['songlist'];
      if (songs is! List) return null;
      final items = <ImportedTrackCandidate>[];
      for (final raw in songs.take(500)) {
        if (raw is! Map) continue;
        final title =
            (raw['name'] ?? raw['title'] ?? raw['songname'] ?? '')
                .toString()
                .trim();
        if (title.isEmpty) continue;
        final singers = (raw['singer'] as List?)
            ?.whereType<Map>()
            .map((a) => a['name']?.toString() ?? '')
            .where((n) => n.isNotEmpty)
            .join(' / ');
        final album = raw['album'] is Map
            ? (raw['album'] as Map)['name']?.toString() ?? ''
            : raw['albumname']?.toString() ?? '';
        items.add(
          ImportedTrackCandidate(
            rawTitle: title,
            rawArtist: (singers == null || singers.isEmpty)
                ? '未知艺人'
                : singers,
            album: album,
          ),
        );
      }
      final name = cd['dissname']?.toString().trim();
      return (
        (name == null || name.isEmpty) ? 'QQ 导入歌单' : name,
        items,
      );
    } catch (_) {
      return null;
    }
  }
}
