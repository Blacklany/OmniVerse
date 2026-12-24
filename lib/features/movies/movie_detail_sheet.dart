import 'package:flutter/services.dart';
import '../../widgets/cached_artwork_image.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/stream_ranking.dart';
import '../../core/theme/app_themes.dart';
import '../../widgets/shared_widgets.dart';
import 'torrent_player_screen.dart';
import 'video_player_screen.dart';

class MovieDetailSheet extends StatefulWidget {
  const MovieDetailSheet({
    super.key,
    required this.state,
    required this.media,
  });

  final AppState state;
  final MediaTitle media;

  @override
  State<MovieDetailSheet> createState() => _MovieDetailSheetState();
}

class _MovieDetailSheetState extends State<MovieDetailSheet> {
  late MediaTitle _media;
  List<StremioStream> _streams = [];
  List<MediaTitle> _similar = [];
  List<SubtitleItem> _subtitles = [];
  bool _loadingStreams = false;
  bool _loadingSubs = false;
  String? _streamHint;
  String? _subStatus;
  StremioEpisode? _selectedEpisode;
  int? _selectedSeason;
  SubtitleItem? _selectedSub;
  final TextEditingController _subQueryCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _media = widget.media;
    _subQueryCtrl.text = widget.media.originalTitle.isNotEmpty
        ? widget.media.originalTitle
        : widget.media.title;
    _loadMeta();
    _refreshStreams();
    _searchSubtitles();
  }

  Future<void> _loadMeta() async {
    final meta = await widget.state.stremioService.fetchMeta(
      widget.state.stremioAddons,
      _media,
    );
    if (!mounted) return;
    if (meta != null) setState(() => _media = meta);
    final similar = await widget.state.stremioService.fetchSimilar(
      widget.state.stremioAddons,
      _media,
    );
    if (!mounted || similar.isEmpty) return;
    setState(() => _similar = similar);
  }

  bool get _hasStreamAddon => widget.state.stremioAddons.any(
    (a) => a.enabled && a.resources.contains('stream'),
  );

  @override
  void dispose() {
    _subQueryCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshStreams({StremioEpisode? episode}) async {
    setState(() {
      _loadingStreams = true;
      _streamHint = null;
      if (episode != null) _selectedEpisode = episode;
    });
    final targetId = episode?.id ?? _media.id;
    final remote = await widget.state.stremioService.fetchStreams(
      widget.state.stremioAddons,
      type: _media.type,
      id: targetId,
    );
    if (!mounted) return;
    setState(() {
      _loadingStreams = false;
      _streams = sortStreams(remote);
      if (remote.isEmpty) {
        _streamHint = _hasStreamAddon
            ? '已安装的插件没有返回这部影片的播放流，换个插件或稍后再试。'
            : '还没有带播放流的插件。默认带 Torrentio（种子流）；配 debrid 后添加其 manifest 链接可直链播放，也可添加其他带 stream 资源的 Stremio 插件。';
      }
    });
  }

  Future<void> _searchSubtitles() async {
    setState(() {
      _loadingSubs = true;
      _subStatus = '正在搜索字幕…';
    });
    final mediaId = _selectedEpisode?.id ?? _media.id;
    try {
      final detailed = await widget.state.subtitleService
          .searchSubtitlesDetailed(
            query: _subQueryCtrl.text.trim().isEmpty
                ? _media.title
                : _subQueryCtrl.text.trim(),
            mediaId: mediaId,
            mediaType: _media.type,
            providers: widget.state.subtitleProviders,
            preferChinese: widget.state.subtitleStyle.preferChinese,
          );
      if (!mounted) return;
      final results = detailed.items;
      final zh = results.where((r) => r.language.contains('中文')).length;
      setState(() {
        _loadingSubs = false;
        _subtitles = results;
        // Chinese first (service sorts before capping); default-on.
        _selectedSub = results.isNotEmpty ? results.first : null;
        _subStatus = results.isEmpty
            ? '没有找到字幕${detailed.errors.isEmpty ? '' : '：${detailed.errors.join('；')}'}。'
                  'OpenSubtitles 按 IMDb ID 匹配；也可以在插件中心填自己的射手网/SubDL Key 后再搜，'
                  '或播放时在字幕面板粘贴字幕链接导入。'
            : zh == 0
            ? '共 ${results.length} 条字幕，但没有中文字幕，已默认选中${results.first.language}，可在播放时换轨'
            : '共 ${results.length} 条字幕（中文 $zh 条），已默认选中中文，播放时可换轨/关闭';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingSubs = false;
        _subStatus = '字幕搜索失败：$e';
      });
    }
  }

  Future<void> _play(StremioStream stream, {StremioEpisode? episode}) async {
    if (!stream.isDirect) {
      if (stream.isTorrent && stream.magnetUrl != null) {
        final action = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('种子流（infoHash）'),
            content: Text(
              '可直接在 App 内 P2P 边下边播（libtorrent + mpv，支持 MKV/x265）。'
              '速度取决于做种数与网络；配 debrid 后添加其 manifest 链接则可直链播放、更稳定。'
              '${stream.seeders != null ? '\n\n做种数：${stream.seeders}' : ''}'
              '${stream.sizeLabel.isNotEmpty ? ' · 大小：${stream.sizeLabel}' : ''}',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, 'copy'), child: const Text('复制 magnet')),
              FilledButton(onPressed: () => Navigator.pop(ctx, 'play'), child: const Text('P2P 播放')),
            ],
          ),
        );
        if (action == 'play' && mounted) {
          final ep = episode ?? _selectedEpisode;
          widget.state.recordHistory(
            HistoryItem(
              id: _media.id,
              section: AppSection.movies,
              title: _media.title,
              subtitle: ep != null
                  ? 'S${ep.season}E${ep.episode} ${ep.title} · ${stream.quality} · P2P'
                  : '${stream.name} · ${stream.quality} · P2P',
              progress: 0,
              paletteStart: _media.paletteStart,
              paletteEnd: _media.paletteEnd,
              updatedAt: DateTime.now(),
            ),
          );
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => TorrentPlayerScreen(
                state: widget.state,
                title: ep != null
                    ? '${_media.title} · S${ep.season}E${ep.episode} ${ep.title}'
                    : _media.title,
                stream: stream,
                subtitle: _selectedSub,
                availableSubtitles: _subtitles,
              ),
            ),
          );
        } else if (action == 'copy') {
          await Clipboard.setData(ClipboardData(text: stream.magnetUrl!));
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('magnet 链接已复制')),
            );
          }
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('这条线路不是直连流，App 内无法直接播放，请选带直连地址的线路'),
          ),
        );
      }
      return;
    }
    final ep = episode ?? _selectedEpisode;
    widget.state.recordHistory(
      HistoryItem(
        id: _media.id,
        section: AppSection.movies,
        title: _media.title,
        subtitle: ep != null
            ? 'S${ep.season}E${ep.episode} ${ep.title} · ${stream.quality}'
            : '${stream.name} · ${stream.quality}',
        progress: 0,
        paletteStart: _media.paletteStart,
        paletteEnd: _media.paletteEnd,
        updatedAt: DateTime.now(),
      ),
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VideoPlayerScreen(
          state: widget.state,
          title: ep != null
              ? '${_media.title} · S${ep.season}E${ep.episode} ${ep.title}'
              : _media.title,
          stream: stream,
          availableStreams: _streams.where((s) => s.isDirect).toList(),
          subtitle: _selectedSub,
          availableSubtitles: _subtitles,
          accentHex: _media.accentHex,
          seriesKey: _media.isSeries ? _media.id : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = _media;
    return DraggableScrollableSheet(
      initialChildSize: 0.9,
      minChildSize: 0.5,
      maxChildSize: 0.96,
      expand: false,
      builder: (_, scrollCtrl) => ListView(
        controller: scrollCtrl,
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppPalette.dragHandle,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Container(
            height: 264,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(m.paletteStart), Color(m.paletteEnd)],
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                if (m.backdropUrl != null || m.posterUrl != null)
                  Positioned.fill(
                    child: CachedArtworkImage(
                      url: m.backdropUrl ?? m.posterUrl,
                      fit: BoxFit.cover,
                      cacheWidth: 900,
                      fallback: const SizedBox.shrink(),
                    ),
                  ),
                // Backdrop melts into the sheet background.
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.35),
                          const Color(0xF20A0A0C),
                        ],
                        stops: const [0.35, 0.72, 1.0],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 16,
                  top: 14,
                  child: IconButton.filledTonal(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          QualityBadge(
                            label: m.sourceAddon,
                            color: AppPalette.netflixRed,
                            filled: true,
                          ),
                          const SizedBox(width: 8),
                          QualityBadge(label: '★ ${m.rating}', color: Colors.amber),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        m.title,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                      Text(
                        '${m.year} · ${m.durationLabel} · ${m.genres.join(" / ")}',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.78),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppPalette.textPrimary,
                    foregroundColor: AppPalette.cinemaBg,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: _streams.isEmpty
                      ? null
                      : () => _play(recommendedStream(_streams)!),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(
                    _streams.isEmpty
                        ? '立即播放'
                        : '播放推荐线路（${recommendedStream(_streams)!.quality}'
                              '${recommendedStream(_streams)!.seeders != null ? ' · 做种 ${recommendedStream(_streams)!.seeders}' : ''}）',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              IconButton.filledTonal(
                tooltip: '加入/移出片单',
                onPressed: () {
                  widget.state.toggleWatchlist(m.id);
                  setState(() {});
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        widget.state.movieWatchlist.contains(m.id)
                            ? '已加入我的片单'
                            : '已从片单移除',
                      ),
                    ),
                  );
                },
                icon: Icon(
                  widget.state.movieWatchlist.contains(m.id)
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            m.description,
            style: TextStyle(
              color: AppPalette.textPrimary,
              height: 1.5,
              fontSize: 13.5,
            ),
          ),
          if (m.director.isNotEmpty || m.cast.isNotEmpty) ...[
            const SizedBox(height: 18),
            const Text(
              '演职员',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 86,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount:
                    (m.director.isNotEmpty ? 1 : 0) + m.cast.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (_, i) {
                  final isDirector = m.director.isNotEmpty && i == 0;
                  final name = isDirector
                      ? m.director
                      : m.cast[i - (m.director.isNotEmpty ? 1 : 0)];
                  return SizedBox(
                    width: 62,
                    child: Column(
                      children: [
                        CircleAvatar(
                          radius: 26,
                          backgroundColor: AppPalette.elevated,
                          child: Text(
                            name.isEmpty ? '?' : name.characters.first,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: AppPalette.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          isDirector ? '导演' : '主演',
                          style: TextStyle(
                            fontSize: 10,
                            color: AppPalette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
          if (_similar.isNotEmpty) ...[
            const SizedBox(height: 18),
            Row(
              children: [
                Container(
                  width: 4,
                  height: 18,
                  margin: const EdgeInsets.only(right: 8),
                  decoration: BoxDecoration(
                    color: AppPalette.netflixRed,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const Text(
                  '相似推荐',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 196,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _similar.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (_, i) {
                  final item = _similar[i];
                  return GestureDetector(
                    onTap: () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: AppPalette.sheetBg,
                      builder: (_) =>
                          MovieDetailSheet(state: widget.state, media: item),
                    ),
                    child: SizedBox(
                      width: 112,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 112,
                            height: 154,
                            child: ProceduralArtwork(
                              title: item.title,
                              paletteStart: item.paletteStart,
                              paletteEnd: item.paletteEnd,
                              borderRadius: 10,
                              showTitle: false,
                              imageUrl: item.posterUrl,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${item.year}${item.rating > 0 ? ' · ★ ${item.rating}' : ''}',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: AppPalette.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 22),

          // Episodes (for series): season filter + episode grid.
          if (m.episodes.isNotEmpty) ...[
            const SizedBox(height: 22),
            Row(
              children: [
                const Text(
                  '剧集选集',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(width: 8),
                Text(
                  '共 ${m.episodes.length} 集 · 点一集加载该集线路',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppPalette.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Builder(
              builder: (context) {
                final seasons = <int>{
                  for (final ep in m.episodes) ep.season,
                }.toList()
                  ..sort();
                final season = (_selectedSeason != null &&
                        seasons.contains(_selectedSeason))
                    ? _selectedSeason!
                    : seasons.first;
                final eps = m.episodes
                    .where((ep) => ep.season == season)
                    .toList()
                  ..sort((a, b) => a.episode.compareTo(b.episode));
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (seasons.length > 1)
                      SizedBox(
                        height: 36,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: seasons.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(width: 8),
                          itemBuilder: (_, i) => ChoiceChip(
                            label: Text('第 ${seasons[i]} 季'),
                            selected: seasons[i] == season,
                            selectedColor: AppPalette.netflixRed,
                            labelStyle: TextStyle(
                              color: seasons[i] == season
                                  ? Colors.white
                                  : null,
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                            ),
                            onSelected: (_) =>
                                setState(() => _selectedSeason = seasons[i]),
                          ),
                        ),
                      ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final ep in eps)
                          ChoiceChip(
                            label: Text('E${ep.episode}'),
                            selected: _selectedEpisode?.id == ep.id,
                            selectedColor: AppPalette.netflixRed,
                            labelStyle: TextStyle(
                              color: _selectedEpisode?.id == ep.id
                                  ? Colors.white
                                  : null,
                              fontWeight: FontWeight.w700,
                            ),
                            onSelected: (_) => _refreshStreams(episode: ep),
                          ),
                      ],
                    ),
                    if (_selectedEpisode != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        'S${_selectedEpisode!.season}E${_selectedEpisode!.episode} '
                        '${_selectedEpisode!.title}'
                        '${_selectedEpisode!.durationMinutes > 0 ? ' · ${_selectedEpisode!.durationMinutes} 分钟' : ''}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (_selectedEpisode!.overview.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            _selectedEpisode!.overview,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.45,
                              color: AppPalette.textSecondary,
                            ),
                          ),
                        ),
                    ],
                  ],
                );
              },
            ),
          ],

          // Stremio Stream Sources
          Row(
            children: [
              const Text(
                'Stremio 播放线路',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const Spacer(),
              if (_loadingStreams)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                TextButton.icon(
                  onPressed: _refreshStreams,
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('重新解析插件'),
                ),
            ],
          ),
          if (_streamHint != null && !_loadingStreams)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _streamHint!,
                style: TextStyle(color: AppPalette.textSecondary, height: 1.45),
              ),
            ),
          ...groupStreams(_streams).entries.map((group) {
            final recommended = recommendedStream(_streams);
            final groupHasRecommended =
                recommended != null && group.value.contains(recommended);
            return ExpansionTile(
              key: PageStorageKey('streams-${group.key}'),
              initiallyExpanded: groupHasRecommended,
              tilePadding: EdgeInsets.zero,
              title: Text(
                '${group.key}（${group.value.length} 条）',
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              subtitle: groupHasRecommended
                  ? Text(
                      '含推荐线路（做种最多的 1080p / 直链优先）',
                      style: TextStyle(fontSize: 11, color: AppPalette.successText),
                    )
                  : null,
              children: group.value.map((s) {
                final warning = streamWarning(s);
                final isRecommended = identical(s, recommended);
                return Card(
                  color: isLowSeeder(s)
                      ? (AppPalette.lightMode
                          ? const Color(0xFFFFF4D6)
                          : const Color(0xFF2A2410))
                      : AppPalette.elevated,
                  margin: const EdgeInsets.only(bottom: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: isRecommended
                          ? Colors.greenAccent
                          : isLowSeeder(s)
                          ? Colors.amber
                          : AppPalette.hairline,
                    ),
                  ),
                  child: ListTile(
                    onTap: () => _play(s),
                    leading: QualityBadge(
                      label: s.quality,
                      color: s.isHdr ? Colors.amber : AppPalette.netflixRed,
                      filled: true,
                    ),
                    title: Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (isRecommended)
                          const QualityBadge(
                            label: '推荐',
                            color: Colors.greenAccent,
                            filled: true,
                          ),
                      ],
                    ),
                    subtitle: Text(
                      '${s.title}\n来源：${s.addonName} · ${s.codec}'
                      '${s.sizeLabel.isNotEmpty ? ' · ${s.sizeLabel}' : ''}'
                      '${s.seeders != null ? ' · 做种 ${s.seeders}' : ''}'
                      '${s.isDirect ? ' · 直链可播' : (s.isTorrent ? ' · 种子流（P2P 可播）' : ' · 非直连流')}'
                      '${warning != null ? '\n⚠ $warning' : ''}',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: warning != null
                            ? AppPalette.amberText
                            : AppPalette.textSecondary,
                      ),
                    ),
                    isThreeLine: true,
                    trailing: Icon(
                      s.isDirect
                          ? Icons.play_circle_fill_rounded
                          : Icons.cloud_download_rounded,
                      size: 28,
                    ),
                  ),
                );
              }).toList(),
            );
          }),
          // Online Chinese Subtitle Search
          const SizedBox(height: 22),
          const Text(
            '在线字幕搜索（中文优先）',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _subQueryCtrl,
                  decoration: InputDecoration(
                    hintText: '输入片名 / IMDb ID / 压制组关键词…',
                    isDense: true,
                    filled: true,
                    fillColor: AppPalette.inputFill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppPalette.netflixRed,
                  foregroundColor: Colors.white,
                ),
                onPressed: _loadingSubs ? null : _searchSubtitles,
                child: _loadingSubs
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('搜索字幕'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_subStatus != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _subStatus!,
                style: TextStyle(color: AppPalette.textSecondary, height: 1.45),
              ),
            ),
          ..._subtitles.take(30).map((sub) {
            final selected = _selectedSub?.id == sub.id;
            return Card(
              color: selected
                  ? AppPalette.netflixRed.withValues(alpha: 0.14)
                  : AppPalette.elevated,
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(
                  color: selected
                      ? AppPalette.netflixRed
                      : AppPalette.hairline,
                ),
              ),
              child: ListTile(
                dense: true,
                onTap: () => setState(() => _selectedSub = sub),
                leading: Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.subtitles_outlined,
                  color: selected ? AppPalette.netflixRed : AppPalette.textSecondary,
                ),
                title: Text(
                  sub.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  '${sub.providerName} · ${sub.language} · ${sub.format.toUpperCase()}',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppPalette.textSecondary,
                  ),
                ),
                trailing: sub.isBilingual
                    ? const QualityBadge(label: '双语', color: Colors.cyanAccent)
                    : null,
              ),
            );
          }),
        ],
      ),
    );
  }
}
