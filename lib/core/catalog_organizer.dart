import 'models/media_models.dart';

/// Home catalog organization: deterministic dedupe/merge across addons,
/// type rows, a real rating-ranked row, per-source rows and genre tags.
///
/// Previously every addon x type catalog raced into one map in arrival
/// order (first copy of an id won, however info-poor), the "热门" row
/// was just the first 10 merged items, and category/genre filters only
/// applied to the bottom grid. This organizer is pure and unit-tested;
/// the screen only renders what it returns.
class CatalogOrganizer {
  /// Dedupe key: IMDb id when present (same film from two addons and a
  /// community addon often differs in prefix/suffix), else type:id,
  /// else normalized title+year.
  static String dedupeKey(MediaTitle m) {
    final imdb = RegExp(r'tt\d{6,}').firstMatch(m.id);
    if (imdb != null) return 'imdb:${imdb.group(0)}';
    if (m.id.isNotEmpty) return '${m.type}:${m.id}';
    return 'title:${m.title.trim().toLowerCase()}:${m.year}';
  }

  static int _richness(MediaTitle m) {
    var score = 0;
    if (m.posterUrl != null && m.posterUrl!.isNotEmpty) score += 4;
    if (m.backdropUrl != null && m.backdropUrl!.isNotEmpty) score += 3;
    if (m.description.isNotEmpty) score += 2 + (m.description.length ~/ 200);
    score += m.genres.length;
    if (m.rating > 0) score += 2;
    if (m.year > 0) score += 1;
    if (m.durationLabel.isNotEmpty) score += 1;
    if (m.cast.isNotEmpty) score += 2;
    return score;
  }

  /// Merge two copies of the same title, keeping the richer one and
  /// filling its gaps from the other; genres are unioned.
  static MediaTitle mergeTitles(MediaTitle a, MediaTitle b) {
    final rich = _richness(a) >= _richness(b) ? a : b;
    final poor = identical(rich, a) ? b : a;
    final genres = <String>[...rich.genres];
    for (final g in poor.genres) {
      if (!genres.contains(g)) genres.add(g);
    }
    return rich.copyWith(
      description: rich.description.isNotEmpty
          ? rich.description
          : poor.description,
      genres: genres,
      cast: rich.cast.isNotEmpty ? rich.cast : poor.cast,
      director: rich.director.isNotEmpty ? rich.director : poor.director,
      posterUrl: (rich.posterUrl?.isNotEmpty ?? false)
          ? rich.posterUrl
          : poor.posterUrl,
      backdropUrl: (rich.backdropUrl?.isNotEmpty ?? false)
          ? rich.backdropUrl
          : poor.backdropUrl,
      rating: rich.rating > 0 ? rich.rating : poor.rating,
      durationLabel: rich.durationLabel.isNotEmpty
          ? rich.durationLabel
          : poor.durationLabel,
    );
  }

  /// Dedupe preserving first-seen order (callers feed catalogs in a
  /// deterministic addon/type order, so the home page is stable).
  static List<MediaTitle> dedupe(Iterable<MediaTitle> items) {
    final merged = <String, MediaTitle>{};
    for (final m in items) {
      final key = dedupeKey(m);
      final existing = merged[key];
      merged[key] = existing == null ? m : mergeTitles(existing, m);
    }
    return merged.values.toList();
  }

  /// 热门排行: real ranking by IMDb rating (year breaks ties), only
  /// rated titles, capped at [limit].
  static List<MediaTitle> topRated(List<MediaTitle> items, {int limit = 10}) {
    final rated = items.where((m) => m.rating > 0).toList()
      ..sort((a, b) {
        final r = b.rating.compareTo(a.rating);
        return r != 0 ? r : b.year.compareTo(a.year);
      });
    return rated.take(limit).toList();
  }

  static List<MediaTitle> byType(List<MediaTitle> items, String type) =>
      items.where((m) => m.type == type).toList();

  /// Per-source groups with enough items to deserve their own row,
  /// largest first.
  static List<({String source, List<MediaTitle> items})> bySource(
    List<MediaTitle> items, {
    int minItems = 6,
  }) {
    final groups = <String, List<MediaTitle>>{};
    for (final m in items) {
      groups.putIfAbsent(m.sourceAddon, () => []).add(m);
    }
    final result =
        groups.entries
            .where((e) => e.value.length >= minItems)
            .map((e) => (source: e.key, items: e.value))
            .toList()
          ..sort((a, b) => b.items.length.compareTo(a.items.length));
    return result;
  }

  static List<String> sources(List<MediaTitle> items) {
    final counts = <String, int>{};
    for (final m in items) {
      counts[m.sourceAddon] = (counts[m.sourceAddon] ?? 0) + 1;
    }
    return counts.keys.toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
  }

  /// Genre tags by frequency (top [limit]); labels localized for
  /// display while filtering keeps the original value.
  static List<String> genreTags(List<MediaTitle> items, {int limit = 14}) {
    final counts = <String, int>{};
    for (final m in items) {
      for (final g in m.genres) {
        final tag = g.trim();
        if (tag.isNotEmpty) counts[tag] = (counts[tag] ?? 0) + 1;
      }
    }
    final tags = counts.keys.toList()
      ..sort((a, b) {
        final c = counts[b]!.compareTo(counts[a]!);
        return c != 0 ? c : a.compareTo(b);
      });
    return tags.take(limit).toList();
  }

  static const _genreZh = {
    'Action': '动作',
    'Adventure': '冒险',
    'Animation': '动画',
    'Biography': '传记',
    'Comedy': '喜剧',
    'Crime': '犯罪',
    'Documentary': '纪录',
    'Drama': '剧情',
    'Family': '家庭',
    'Fantasy': '奇幻',
    'History': '历史',
    'Horror': '恐怖',
    'Music': '音乐',
    'Musical': '歌舞',
    'Mystery': '悬疑',
    'Romance': '爱情',
    'Sci-Fi': '科幻',
    'Science Fiction': '科幻',
    'Sport': '运动',
    'Thriller': '惊悚',
    'War': '战争',
    'Western': '西部',
    'Reality-TV': '真人秀',
    'Talk-Show': '脱口秀',
    'News': '新闻',
    'Short': '短片',
    'Film-Noir': '黑色电影',
    'Adult': '成人',
    'Game-Show': '综艺游戏',
  };

  static String genreLabel(String genre) => _genreZh[genre] ?? genre;

  /// Hero carousel: highest-rated titles with artwork, best first.
  /// Falls back to catalog order when nothing is rated yet.
  static List<MediaTitle> heroCarousel(
    List<MediaTitle> items, {
    int limit = 5,
  }) {
    if (items.isEmpty) return const [];
    final withArt = items
        .where(
          (m) =>
              (m.backdropUrl?.isNotEmpty ?? false) ||
              (m.posterUrl?.isNotEmpty ?? false),
        )
        .toList();
    final pool = withArt.isEmpty ? items : withArt;
    final ranked = topRated(pool, limit: limit);
    if (ranked.length >= 2) return ranked;
    // Not enough rated titles: fill with catalog order, deduped.
    final out = [...ranked];
    for (final m in pool) {
      if (out.length >= limit) break;
      if (!out.any((e) => e.id == m.id)) out.add(m);
    }
    return out;
  }

  /// 为你推荐: rank unwatched catalog titles by how much their genres
  /// overlap the genres of the user's watched titles (each watched
  /// title votes for its genres; rating breaks ties). Returns empty
  /// when there is no usable history, so the row simply hides.
  static List<MediaTitle> recommendations(
    List<MediaTitle> catalog,
    Set<String> watchedIds, {
    int limit = 12,
  }) {
    if (watchedIds.isEmpty) return const [];
    final genreScore = <String, int>{};
    for (final m in catalog) {
      if (!watchedIds.contains(m.id)) continue;
      for (final g in m.genres) {
        final tag = g.trim();
        if (tag.isNotEmpty) genreScore[tag] = (genreScore[tag] ?? 0) + 1;
      }
    }
    if (genreScore.isEmpty) return const [];
    final scored = <(MediaTitle, int)>[];
    for (final m in catalog) {
      if (watchedIds.contains(m.id)) continue;
      var score = 0;
      for (final g in m.genres) {
        score += genreScore[g.trim()] ?? 0;
      }
      if (score > 0) scored.add((m, score));
    }
    scored.sort((a, b) {
      final byScore = b.$2.compareTo(a.$2);
      if (byScore != 0) return byScore;
      final byRating = b.$1.rating.compareTo(a.$1.rating);
      return byRating != 0 ? byRating : b.$1.year.compareTo(a.$1.year);
    });
    return scored.take(limit).map((e) => e.$1).toList();
  }

  /// Hero pick: highest-rated title that has a backdrop/poster,
  /// instead of whatever catalog happened to land first.
  static MediaTitle? heroPick(List<MediaTitle> items) {
    if (items.isEmpty) return null;
    final withArt = items
        .where(
          (m) =>
              (m.backdropUrl?.isNotEmpty ?? false) ||
              (m.posterUrl?.isNotEmpty ?? false),
        )
        .toList();
    final pool = withArt.isEmpty ? items : withArt;
    final ranked = topRated(pool, limit: 1);
    return ranked.isNotEmpty ? ranked.first : pool.first;
  }

  /// Normalized title key for continue-watching aggregation
  /// (v1.2.2): case/space/punctuation-insensitive, season/episode
  /// suffixes stripped so the same show from several sources (or
  /// several episodes) stacks into one card.
  static String titleGroupKey(String title) {
    var t = title.trim().toLowerCase();
    t = t.replaceAll(
      RegExp(r'第\s*[0-9一二三四五六七八九十]+\s*[季集期部]'),
      '',
    );
    t = t.replaceAll(
      RegExp(r'\b(s\d{1,2}e\d{1,3}|season\s*\d+|ep?\.?\s*\d+)\b'),
      '',
    );
    t = t.replaceAll(RegExp(r'[\s\-_:：·・.,，。!！?？\[\]()（）【】]+'), '');
    return t;
  }

  /// Group continue-watching entries by normalized title, preserving
  /// first-seen (most recent) order of both groups and members.
  static List<List<MediaTitle>> groupByTitle(List<MediaTitle> items) {
    final groups = <String, List<MediaTitle>>{};
    final order = <String>[];
    for (final m in items) {
      final key = titleGroupKey(m.title);
      final g = groups.putIfAbsent(key, () {
        order.add(key);
        return <MediaTitle>[];
      });
      if (!g.any((e) => e.id == m.id)) g.add(m);
    }
    return [for (final k in order) groups[k]!];
  }
}
