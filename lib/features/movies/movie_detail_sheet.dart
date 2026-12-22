import 'package:material_ui/material_ui.dart';
import '../../core/data/seed_data.dart';
import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/theme/app_themes.dart';
import '../../widgets/shared_widgets.dart';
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
  List<StremioStream> _streams = [];
  List<SubtitleItem> _subtitles = [];
  bool _loadingStreams = false;
  bool _loadingSubs = false;
  SubtitleItem? _selectedSub;
  final TextEditingController _subQueryCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _streams = List.of(widget.media.streams);
    _subtitles = SeedData.defaultSubtitlesFor(widget.media.title);
    _selectedSub = _subtitles.first;
    _subQueryCtrl.text = widget.media.originalTitle.isNotEmpty
        ? widget.media.originalTitle
        : widget.media.title;
    _refreshStreams();
  }

  @override
  void dispose() {
    _subQueryCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshStreams() async {
    setState(() => _loadingStreams = true);
    final remote = await widget.state.stremioService.fetchStreams(
      widget.state.stremioAddons,
      type: widget.media.isSeries ? 'series' : 'movie',
      id: widget.media.id,
    );
    if (!mounted) return;
    setState(() {
      _loadingStreams = false;
      if (remote.isNotEmpty) {
        _streams = [...widget.media.streams, ...remote];
      }
    });
  }

  Future<void> _searchSubtitles() async {
    setState(() => _loadingSubs = true);
    final results = await widget.state.subtitleService.searchSubtitles(
      query: _subQueryCtrl.text.trim().isEmpty
          ? widget.media.title
          : _subQueryCtrl.text.trim(),
      mediaId: widget.media.id,
      mediaType: widget.media.isSeries ? 'series' : 'movie',
      providers: widget.state.subtitleProviders,
      preferChinese: widget.state.subtitleStyle.preferChinese,
    );
    if (!mounted) return;
    setState(() {
      _loadingSubs = false;
      _subtitles = results;
      if (results.isNotEmpty) _selectedSub = results.first;
    });
  }

  void _play(StremioStream stream, {StremioEpisode? episode}) {
    widget.state.recordHistory(
      HistoryItem(
        id: widget.media.id,
        section: AppSection.movies,
        title: widget.media.title,
        subtitle: episode != null
            ? '${episode.title} · ${stream.quality}'
            : '${stream.name} · ${stream.quality}',
        progress: widget.media.progress > 0 ? widget.media.progress : 0.08,
        paletteStart: widget.media.paletteStart,
        paletteEnd: widget.media.paletteEnd,
        updatedAt: DateTime.now(),
      ),
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VideoPlayerScreen(
          state: widget.state,
          title: episode != null
              ? '${widget.media.title} · ${episode.title}'
              : widget.media.title,
          stream: stream,
          availableStreams: _streams,
          subtitle: _selectedSub,
          availableSubtitles: _subtitles,
          accentHex: widget.media.accentHex,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.media;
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
                color: Colors.white24,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Container(
            height: 200,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(m.paletteStart), Color(m.paletteEnd)],
              ),
            ),
            child: Stack(
              children: [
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
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: _streams.isNotEmpty
                      ? () => _play(
                          _streams.first,
                          episode: m.episodes.isNotEmpty ? m.episodes.first : null,
                        )
                      : null,
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text(
                    '立即播放（挂载选中中文字幕）',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              IconButton.filledTonal(
                tooltip: '加入离线队列',
                onPressed: () {
                  widget.state.addDownloadTask(
                    DownloadTask(
                      id: 'dl_${m.id}',
                      title: m.title,
                      category: '影视',
                      formatLabel: _streams.isNotEmpty ? _streams.first.quality : 'HD',
                      sizeLabel: _streams.isNotEmpty ? _streams.first.sizeLabel : '120 MB',
                      progress: 0.15,
                      status: 'downloading',
                    ),
                  );
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('已加入离线缓存队列')),
                  );
                },
                icon: const Icon(Icons.download_rounded),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            m.description,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.86),
              height: 1.5,
              fontSize: 13.5,
            ),
          ),
          if (m.director.isNotEmpty || m.cast.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '导演：${m.director}  ·  主演：${m.cast.join(" / ")}',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.55),
                fontSize: 12,
              ),
            ),
          ],
          const SizedBox(height: 22),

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
          ..._streams.map(
            (s) => Card(
              color: const Color(0xFF1D1D24),
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
              ),
              child: ListTile(
                onTap: () => _play(s),
                leading: QualityBadge(
                  label: s.quality,
                  color: s.isHdr ? Colors.amber : AppPalette.netflixRed,
                  filled: true,
                ),
                title: Text(
                  s.name,
                  style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${s.title}\n来源：${s.addonName} · ${s.codec} · ${s.audio}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Colors.white.withValues(alpha: 0.65),
                  ),
                ),
                isThreeLine: true,
                trailing: const Icon(Icons.play_circle_fill_rounded, size: 30),
              ),
            ),
          ),

          // Episodes (for series)
          if (m.episodes.isNotEmpty) ...[
            const SizedBox(height: 18),
            const Text(
              '剧集选集',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            ...m.episodes.map(
              (ep) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFF23232C),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'E${ep.episode}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                title: Text(ep.title, style: const TextStyle(fontSize: 13.5)),
                subtitle: Text(
                  ep.overview,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Colors.white.withValues(alpha: 0.6),
                  ),
                ),
                trailing: Text(
                  '${ep.durationMinutes}m',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.5),
                    fontSize: 11.5,
                  ),
                ),
                onTap: () => _play(_streams.first, episode: ep),
              ),
            ),
          ],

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
                    fillColor: const Color(0xFF1F1F28),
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
          ..._subtitles.map((sub) {
            final selected = _selectedSub?.id == sub.id;
            return Card(
              color: selected
                  ? AppPalette.netflixRed.withValues(alpha: 0.14)
                  : const Color(0xFF1B1B22),
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(
                  color: selected
                      ? AppPalette.netflixRed
                      : Colors.white.withValues(alpha: 0.08),
                ),
              ),
              child: ListTile(
                dense: true,
                onTap: () => setState(() => _selectedSub = sub),
                leading: Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.subtitles_outlined,
                  color: selected ? AppPalette.netflixRed : Colors.white60,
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
                    color: Colors.white.withValues(alpha: 0.6),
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
