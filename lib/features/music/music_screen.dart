import 'package:material_ui/material_ui.dart';
import '../../widgets/cached_artwork_image.dart';
import '../../core/models/media_models.dart';
import '../../core/responsive.dart';
import '../../core/services/app_state.dart';
import '../../core/theme/app_themes.dart';
import '../../widgets/search_history_bar.dart';
import '../../widgets/shared_widgets.dart';
import '../../core/services/music_download_service.dart';
import '../../core/services/music_source_service.dart';
import 'downloads_sheet.dart';
import 'music_download_actions.dart';
import 'music_player_sheet.dart';
import 'music_plugins_sheet.dart';
import 'playlist_import_sheet.dart';

class MusicScreen extends StatefulWidget {
  const MusicScreen({
    super.key,
    required this.state,
    required this.onOpenSearch,
  });

  final AppState state;
  final VoidCallback onOpenSearch;

  @override
  State<MusicScreen> createState() => _MusicScreenState();
}

class _MusicScreenState extends State<MusicScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchText = '';
  List<MusicTrack>? _searchResults;
  bool _searching = false;
  String? _searchError;
  int _chartIndex = 0;
  final Map<int, MusicChart> _charts = {};
  bool _chartLoading = false;
  String? _chartError;
  bool _chartExpanded = false;
  String? _matchingChartKey;
  bool _managingFavorites = false;
  bool _managingHistory = false;
  final Set<String> _selectedFavorites = {};
  final Set<String> _selectedHistory = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadChart(0));
  }

  Future<void> _loadChart(int index, {bool force = false}) async {
    if (_charts.containsKey(index) && !force) return;
    setState(() {
      _chartLoading = true;
      _chartError = null;
    });
    try {
      final chart = await widget.state.fetchChart(index);
      if (!mounted) return;
      setState(() {
        _charts[index] = chart;
        _chartLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      final hadChart = _charts.containsKey(index);
      setState(() {
        _chartLoading = false;
        _chartError = '$e';
      });
      if (hadChart && force) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('排行榜刷新失败，仍显示上次数据：$e')),
        );
      }
    }
  }

  Future<void> _playChartEntry(ChartEntry entry) async {
    final key = '${entry.rank}_${entry.title}';
    setState(() => _matchingChartKey = key);
    final error = await widget.state.playChartEntry(
      entry,
      chartEntries: _charts[_chartIndex]?.entries,
    );
    if (!mounted) return;
    setState(() => _matchingChartKey = null);
    if (error != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
    } else {
      _openNowPlaying();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _runSearch(String q) async {
    final query = q.trim();
    if (query.isNotEmpty) {
      widget.state.recordSearchHistory(AppSection.music, query);
    }
    if (query.isEmpty) {
      setState(() { _searchResults = null; _searchError = null; });
      return;
    }
    setState(() { _searching = true; _searchError = null; });
    try {
      final results = await widget.state.searchMusic(query);
      if (!mounted) return;
      setState(() { _searchResults = results; _searching = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _searchResults = const []; _searchError = '$e'; _searching = false; });
    }
  }

  Future<void> _play(MusicTrack t, {List<MusicTrack>? queue}) async {
    final ok = await widget.state.playTrack(t, queue: queue);
    if (!mounted) return;
    if (!ok && widget.state.musicError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.state.musicError!)),
      );
    }
    _openNowPlaying();
  }

  void _openPlugins() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppPalette.sheetBg,
      builder: (_) => MusicPluginsSheet(state: widget.state),
    );
  }

  void _openImport() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppPalette.sheetBg,
      builder: (_) => PlaylistImportSheet(state: widget.state),
    );
  }

  void _openNowPlaying() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MusicPlayerSheet(state: widget.state),
    );
  }

  static String _formatChartTime(DateTime t) {
    final now = DateTime.now();
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    final sameDay = t.year == now.year && t.month == now.month && t.day == now.day;
    return sameDay ? '$hh:$mm' : '${t.month}月${t.day}日 $hh:$mm';
  }

  Widget _chartArtworkFallback(ChartEntry e) {
    final name = e.artist.isNotEmpty ? e.artist : e.title;
    final initial = name.isEmpty ? '♪' : String.fromCharCode(name.runes.first);
    final seed = name.codeUnits.fold<int>(0, (a, c) => a + c);
    final hues = [0xFF7F1D1D, 0xFF1E3A8A, 0xFF065F46, 0xFF713F12, 0xFF581C87, 0xFF831843];
    final base = Color(hues[seed % hues.length]);
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [base, const Color(0xFF0F172A)],
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 17,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.state.musicUiStyle;
    final tokens = AppPalette.forMusicStyle(style);
    final enabledPlugins =
        widget.state.musicPlugins.where((p) => p.enabled).length;
    final filteredTracks = _searchResults ?? widget.state.tracks;

    return Scaffold(
      backgroundColor: tokens.background,
      body: responsiveBody(RefreshIndicator(
        onRefresh: () => _loadChart(_chartIndex, force: true),
        child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: tokens.background,
            title: Row(
              children: [
                Text(
                  style == MusicUiStyle.tidal
                      ? 'TIDAL · HI-FI'
                      : (style == MusicUiStyle.spotify ? 'Spotify 风格' : '现在就听'),
                  style: TextStyle(
                    fontSize: style == MusicUiStyle.tidal ? 16 : 22,
                    fontWeight: FontWeight.w900,
                    letterSpacing: style == MusicUiStyle.tidal ? 2.0 : -0.3,
                  ),
                ),
                const SizedBox(width: 8),
                QualityBadge(
                  label: '$enabledPlugins 插件',
                  color: tokens.accent,
                  filled: style == MusicUiStyle.tidal,
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: '已下载',
                onPressed: () => showDownloadsSheet(context, widget.state),
                icon: Badge(
                  isLabelVisible: widget.state.downloadedTracks.isNotEmpty,
                  label: Text('${widget.state.downloadedTracks.length}'),
                  child: const Icon(Icons.download_done_rounded),
                ),
              ),
              IconButton(
                tooltip: '跨平台导入歌单',
                onPressed: _openImport,
                icon: const Icon(Icons.playlist_add_rounded),
              ),
              IconButton(
                tooltip: '音源与插件管理',
                onPressed: _openPlugins,
                icon: const Icon(Icons.extension_rounded),
              ),
              IconButton(
                tooltip: '全局搜索',
                onPressed: widget.onOpenSearch,
                icon: const Icon(Icons.search_rounded),
              ),
            ],
          ),
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Charts (Apple Music / Netease official)
                _buildCharts(tokens),

                // Audio quality selector (auto = highest available)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                  child: Row(
                    children: [
                      const Text(
                        '音质',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: MusicQuality.values.map((q) {
                              final selected =
                                  widget.state.musicQuality == q;
                              return Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: Text(q.label),
                                  selected: selected,
                                  onSelected: (_) =>
                                      widget.state.setMusicQuality(q),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Quick Search & Actions Bar
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => _searchText = v,
                    onSubmitted: _runSearch,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: '搜索歌曲 / 歌手（酷我 + 网易云，回车搜索）',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _searching
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                            )
                          : IconButton(
                              icon: const Icon(Icons.arrow_forward_rounded),
                              onPressed: () => _runSearch(_searchText),
                            ),
                      isDense: true,
                      filled: true,
                      fillColor: tokens.surface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          style == MusicUiStyle.spotify ? 999 : 12,
                        ),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                SearchHistoryBar(
                  history: widget.state.musicSearchHistory,
                  accent: tokens.accent,
                  onPick: (q) {
                    _searchCtrl.text = q;
                    _searchText = q;
                    _runSearch(q);
                  },
                  onRemove: (q) => widget.state.removeSearchHistory(
                    AppSection.music,
                    q,
                  ),
                  onClear: () =>
                      widget.state.clearSearchHistory(AppSection.music),
                ),
                const SizedBox(height: 14),

                // Feature Buttons Row: Import Playlist + Addon Engine
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Expanded(
                        child: _actionTile(
                          tokens,
                          icon: Icons.swap_horiz_rounded,
                          title: '导入全平台歌单',
                          subtitle: 'QQ / 网易云 / Spotify / Apple / 汽水等',
                          onTap: _openImport,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _actionTile(
                          tokens,
                          icon: Icons.hub_rounded,
                          title: '音乐插件生态',
                          subtitle: '内置酷我/网易云 · 可添加 Eclipse',
                          onTap: _openPlugins,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),

                if (widget.state.tracks.isEmpty && widget.state.playlists.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: tokens.surface,
                        borderRadius: BorderRadius.circular(tokens.cardRadius),
                      ),
                      child: Text(
                        '内置酷我 + 网易云已就绪，在上方搜索框输入歌名或歌手即可在线搜索播放；也可以导入歌单，或在插件管理里添加 Eclipse 插件。',
                        style: TextStyle(height: 1.5, color: tokens.textSecondary),
                      ),
                    ),
                  )
                else if (style == MusicUiStyle.spotify)
                  _buildSpotifyQuickGrid(tokens)
                else if (style == MusicUiStyle.appleMusic)
                  _buildAppleEditorialCarousel(tokens)
                else
                  _buildTidalMasterHero(tokens),

                const SizedBox(height: 22),

                // Playlists Section
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    children: [
                      Text(
                        '我的与导入歌单 (${widget.state.playlists.length})',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: _openImport,
                        icon: Icon(Icons.add_rounded, size: 16, color: tokens.accent),
                        label: Text(
                          '导入歌单',
                          style: TextStyle(color: tokens.accent, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.state.playlists.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Text(
                      '还没有歌单。点「导入歌单」粘贴歌单文本或网易云歌单链接导入，导入后自动匹配酷我/网易云播放。',
                      style: TextStyle(color: tokens.textSecondary, height: 1.45),
                    ),
                  )
                else
                SizedBox(
                  height: 176,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    scrollDirection: Axis.horizontal,
                    itemCount: widget.state.playlists.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 12),
                    itemBuilder: (_, i) {
                      final pl = widget.state.playlists[i];
                      return GestureDetector(
                        onLongPress: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('删除歌单'),
                              content: Text('删除歌单《${pl.title}》？'),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('取消'),
                                ),
                                FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: Colors.redAccent,
                                  ),
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('删除'),
                                ),
                              ],
                            ),
                          );
                          if (ok == true) {
                            widget.state.removePlaylist(pl.id);
                          }
                        },
                        onTap: () {
                          if (pl.tracks.isNotEmpty) {
                            _play(pl.tracks.first, queue: pl.tracks);
                          }
                        },
                        child: SizedBox(
                          width: 140,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    ProceduralArtwork(
                                      title: pl.title,
                                      subtitle: '${pl.tracks.length} 首曲目',
                                      paletteStart: pl.paletteStart,
                                      paletteEnd: pl.paletteEnd,
                                      icon: Icons.queue_music_rounded,
                                      borderRadius: tokens.cardRadius,
                                      accentHex: tokens.accent.toARGB32(),
                                    ),
                                    if (pl.originPlatform != null)
                                      Positioned(
                                        top: 6,
                                        left: 6,
                                        child: QualityBadge(
                                          label: pl.originPlatform!.label,
                                          color: Color(pl.originPlatform!.colorHex),
                                          filled: true,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                pl.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                pl.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 22),

                _buildHistoryAndFavorites(tokens),

                // Track List (adapts badge density per UI style)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    _searchResults != null
                        ? '搜索结果（${filteredTracks.length}）'
                        : '播放队列',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (_searchError != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Text(_searchError!, style: TextStyle(color: AppPalette.warningText, height: 1.45)),
                  )
                else if (_searchResults != null && filteredTracks.isEmpty && !_searching)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Text('没有搜到相关歌曲，换个关键词试试。', style: TextStyle(color: tokens.textSecondary)),
                  )
                else if (_searchResults == null && filteredTracks.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Text('队列为空，搜索一首歌开始播放。', style: TextStyle(color: tokens.textSecondary)),
                  ),
                ...filteredTracks.map((t) {
                  final active = widget.state.activeTrack?.id == t.id;
                  final liked = widget.state.likedTrackIds.contains(t.id);
                  final dlStatus = widget.state.downloadStatusOf(t.id);
                  final dlProgress = widget.state.downloadProgress[t.id];
                  return ListTile(
                    onLongPress: () =>
                        showTrackDownloadMenu(context, widget.state, t),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 2,
                    ),
                    onTap: () => _play(t, queue: filteredTracks),
                    leading: SizedBox(
                      width: 48,
                      height: 48,
                      child: ProceduralArtwork(
                        title: t.title,
                        paletteStart: t.paletteStart,
                        paletteEnd: t.paletteEnd,
                        icon: active && widget.state.isMusicPlaying
                            ? Icons.graphic_eq_rounded
                            : Icons.music_note_rounded,
                        borderRadius: tokens.cardRadius * 0.65,
                        showTitle: false,
                        imageUrl: t.artworkUrl,
                      ),
                    ),
                    title: Text(
                      t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: active ? tokens.accent : tokens.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    subtitle: Row(
                      children: [
                        QualityBadge(
                          label: t.sourcePluginName,
                          color: tokens.accent,
                        ),
                        if (dlStatus == TrackDownloadStatus.done) ...[
                          const SizedBox(width: 6),
                          const QualityBadge(
                            label: '已下载',
                            color: Colors.greenAccent,
                          ),
                        ] else if (dlStatus ==
                            TrackDownloadStatus.downloading) ...[
                          const SizedBox(width: 6),
                          QualityBadge(
                            label: dlProgress == null
                                ? '下载中'
                                : '下载 ${(dlProgress * 100).round()}%',
                            color: Colors.amberAccent,
                          ),
                        ],
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${t.artist} · ${t.sourcePluginName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    trailing: IconButton(
                      onPressed: () => widget.state.toggleLikeTrackObject(t),
                      icon: Icon(
                        liked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        color: liked ? tokens.accent : tokens.textSecondary,
                        size: 20,
                      ),
                    ),
                  );
                }),
                SizedBox(height: shellBottomContentInset(context, widget.state)),
              ],
            ),
          ),
        ],
        ),
      )),
    );
  }


  Widget _buildHistoryAndFavorites(MusicThemeTokens tokens) {
    final favorites = widget.state.likedTracks;
    final history = widget.state.musicHistoryTracks;
    if (favorites.isEmpty && history.isEmpty) {
      return const SizedBox.shrink();
    }
    Widget trackRow(
      MusicTrack t,
      List<MusicTrack> queue, {
      required VoidCallback onDelete,
      bool selecting = false,
      bool selected = false,
      VoidCallback? onToggleSelect,
    }) {
      final liked = widget.state.likedTrackIds.contains(t.id);
      return ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        dense: true,
        onTap: selecting ? onToggleSelect : () => _play(t, queue: queue),
        leading: SizedBox(
          width: 42,
          height: 42,
          child: ProceduralArtwork(
            title: t.title,
            paletteStart: t.paletteStart,
            paletteEnd: t.paletteEnd,
            icon: Icons.music_note_rounded,
            borderRadius: 8,
            showTitle: false,
            imageUrl: t.artworkUrl,
          ),
        ),
        title: Text(
          t.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          '${t.artist} · ${t.sourcePluginName}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11.5, color: tokens.textSecondary),
        ),
        trailing: selecting
            ? Checkbox(
                value: selected,
                onChanged: (_) => onToggleSelect?.call(),
              )
            : Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: liked ? '取消收藏' : '收藏',
              onPressed: () => widget.state.toggleLikeTrackObject(t),
              icon: Icon(
                liked
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                color: liked ? tokens.accent : tokens.textSecondary,
                size: 19,
              ),
            ),
            IconButton(
              tooltip: '删除',
              onPressed: onDelete,
              icon: Icon(
                Icons.close_rounded,
                size: 17,
                color: tokens.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    Future<void> confirmClear(String title, VoidCallback action) async {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('确定'),
            ),
          ],
        ),
      );
      if (ok == true) action();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (favorites.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Row(
              children: [
                Text(
                  '收藏歌单 (${favorites.length})',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                if (_managingFavorites) ...[
                  TextButton(
                    onPressed: () => setState(() {
                      if (_selectedFavorites.length == favorites.length) {
                        _selectedFavorites.clear();
                      } else {
                        _selectedFavorites
                          ..clear()
                          ..addAll(favorites.map((t) => t.id));
                      }
                    }),
                    child: Text(
                      _selectedFavorites.length == favorites.length
                          ? '取消全选'
                          : '全选',
                    ),
                  ),
                  TextButton(
                    onPressed: _selectedFavorites.isEmpty
                        ? null
                        : () => confirmClear(
                              '删除所选 ${_selectedFavorites.length} 首收藏？',
                              () {
                                widget.state.removeLikedTracks(
                                  Set.of(_selectedFavorites),
                                );
                                setState(() {
                                  _selectedFavorites.clear();
                                  _managingFavorites = false;
                                });
                              },
                            ),
                    child: Text('删除所选(${_selectedFavorites.length})'),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      _managingFavorites = false;
                      _selectedFavorites.clear();
                    }),
                    child: const Text('完成'),
                  ),
                ] else ...[
                  TextButton.icon(
                    onPressed: () => _play(favorites.first, queue: favorites),
                    icon: const Icon(Icons.play_arrow_rounded, size: 16),
                    label: const Text('播放全部'),
                  ),
                  TextButton(
                    onPressed: () =>
                        setState(() => _managingFavorites = true),
                    child: const Text('管理'),
                  ),
                  TextButton(
                    onPressed: () => confirmClear(
                      '清空收藏歌单？',
                      widget.state.clearLikedTracks,
                    ),
                    child: const Text('清空'),
                  ),
                ],
              ],
            ),
          ),
          ...favorites
              .take(20)
              .map(
                (t) => trackRow(
                  t,
                  favorites,
                  onDelete: () => widget.state.removeLikedTrack(t.id),
                  selecting: _managingFavorites,
                  selected: _selectedFavorites.contains(t.id),
                  onToggleSelect: () => setState(() {
                    if (!_selectedFavorites.remove(t.id)) {
                      _selectedFavorites.add(t.id);
                    }
                  }),
                ),
              ),
          const SizedBox(height: 14),
        ],
        if (history.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Row(
              children: [
                Text(
                  '播放历史 (${history.length})',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                if (_managingHistory) ...[
                  TextButton(
                    onPressed: () => setState(() {
                      if (_selectedHistory.length == history.length) {
                        _selectedHistory.clear();
                      } else {
                        _selectedHistory
                          ..clear()
                          ..addAll(history.map((t) => t.id));
                      }
                    }),
                    child: Text(
                      _selectedHistory.length == history.length
                          ? '取消全选'
                          : '全选',
                    ),
                  ),
                  TextButton(
                    onPressed: _selectedHistory.isEmpty
                        ? null
                        : () => confirmClear(
                              '删除所选 ${_selectedHistory.length} 条播放历史？',
                              () {
                                widget.state.removeMusicHistoryTracks(
                                  Set.of(_selectedHistory),
                                );
                                setState(() {
                                  _selectedHistory.clear();
                                  _managingHistory = false;
                                });
                              },
                            ),
                    child: Text('删除所选(${_selectedHistory.length})'),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      _managingHistory = false;
                      _selectedHistory.clear();
                    }),
                    child: const Text('完成'),
                  ),
                ] else ...[
                  TextButton(
                    onPressed: () => setState(() => _managingHistory = true),
                    child: const Text('管理'),
                  ),
                  TextButton(
                    onPressed: () => confirmClear(
                      '清空播放历史？',
                      widget.state.clearMusicHistory,
                    ),
                    child: const Text('清空'),
                  ),
                ],
              ],
            ),
          ),
          ...history
              .take(20)
              .map(
                (t) => trackRow(
                  t,
                  history,
                  onDelete: () => widget.state.removeMusicHistoryTrack(t.id),
                  selecting: _managingHistory,
                  selected: _selectedHistory.contains(t.id),
                  onToggleSelect: () => setState(() {
                    if (!_selectedHistory.remove(t.id)) {
                      _selectedHistory.add(t.id);
                    }
                  }),
                ),
              ),
          const SizedBox(height: 14),
        ],
      ],
    );
  }

  Widget _buildCharts(MusicThemeTokens tokens) {
    final chart = _charts[_chartIndex];
    final entries = chart?.entries ?? const <ChartEntry>[];
    final shown = _chartExpanded ? entries : entries.take(10).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                '排行榜',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (var i = 0; i < AppState.chartNames.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(AppState.chartNames[i]),
                            selected: _chartIndex == i,
                            onSelected: (_) {
                              setState(() {
                                _chartIndex = i;
                                _chartExpanded = false;
                              });
                              _loadChart(i);
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (chart != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                children: [
                  Text(
                    '更新于 ${_formatChartTime(chart.fetchedAt)} · 下拉可刷新',
                    style: TextStyle(
                      fontSize: 11,
                      color: tokens.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: _chartLoading
                        ? null
                        : () => _loadChart(_chartIndex, force: true),
                    icon: const Icon(Icons.refresh_rounded, size: 14),
                    label: const Text('刷新', style: TextStyle(fontSize: 11.5)),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          if (_chartLoading && chart == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_chartError != null && chart == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _chartError!,
                      style: TextStyle(
                        color: AppPalette.warningText,
                        height: 1.45,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _loadChart(_chartIndex, force: true),
                    child: const Text('重试'),
                  ),
                ],
              ),
            )
          else ...[
            ...shown.map((e) {
              final key = '${e.rank}_${e.title}';
              final matching = _matchingChartKey == key;
              return ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                onTap: matching ? null : () => _playChartEntry(e),
                leading: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 26,
                      child: Text(
                        '${e.rank}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                          color: e.rank <= 3
                              ? tokens.accent
                              : tokens.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: CachedArtworkImage(
                        url: e.artworkUrl,
                        width: 44,
                        height: 44,
                        fit: BoxFit.cover,
                        cacheWidth: 132,
                        fallback: _chartArtworkFallback(e),
                      ),
                    ),
                  ],
                ),
                title: Text(
                  e.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  e.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tokens.textSecondary,
                  ),
                ),
                trailing: matching
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_arrow_rounded, size: 20),
                onLongPress: e.neteaseId != null
                    ? () => showTrackDownloadMenu(
                        context,
                        widget.state,
                        e.toNeteaseTrack(),
                      )
                    : null,
              );
            }),
            if (entries.length > 10)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () =>
                      setState(() => _chartExpanded = !_chartExpanded),
                  child: Text(
                    _chartExpanded ? '收起' : '查看全部 ${entries.length} 首',
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _actionTile(
    MusicThemeTokens tokens, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(tokens.cardRadius),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(tokens.cardRadius),
          border: Border.all(color: AppPalette.hairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: tokens.accent, size: 22),
            const SizedBox(height: 8),
            Text(
              title,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10.5, color: tokens.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  // Layout 1: Spotify 2-column compact quick-pick cards
  Widget _buildSpotifyQuickGrid(MusicThemeTokens tokens) {
    final picks = widget.state.tracks.take(6).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: picks.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cardColumns(MediaQuery.sizeOf(context).width),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 3.1,
        ),
        itemBuilder: (_, i) {
          final t = picks[i];
          return InkWell(
            onTap: () {
              widget.state.playTrack(t, queue: picks);
              _openNowPlaying();
            },
            borderRadius: BorderRadius.circular(6),
            child: Container(
              decoration: BoxDecoration(
                color: tokens.elevatedSurface,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 54,
                    height: double.infinity,
                    child: ProceduralArtwork(
                      title: t.title,
                      paletteStart: t.paletteStart,
                      paletteEnd: t.paletteEnd,
                      showTitle: false,
                      icon: Icons.music_note_rounded,
                      borderRadius: 6,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      t.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // Layout 2: Apple Music large editorial showcase cards
  Widget _buildAppleEditorialCarousel(MusicThemeTokens tokens) {
    final featured = widget.state.playlists.take(3).toList();
    return SizedBox(
      height: 190,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        itemCount: featured.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (_, i) {
          final pl = featured[i];
          return GestureDetector(
            onTap: () {
              if (pl.tracks.isNotEmpty) {
                widget.state.playTrack(pl.tracks.first, queue: pl.tracks);
                _openNowPlaying();
              }
            },
            child: Container(
              width: 280,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(pl.paletteStart), Color(pl.paletteEnd)],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '我的歌单',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white.withValues(alpha: 0.78),
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    pl.title,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    pl.subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.78),
                    ),
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      const Icon(Icons.play_circle_fill_rounded, size: 32, color: Colors.white),
                      const SizedBox(width: 8),
                      Text(
                        '播放歌单 (${pl.tracks.length} 首)',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // Layout 3: Tidal audiophile pure-black technical banner
  Widget _buildTidalMasterHero(MusicThemeTokens tokens) {
    final t = widget.state.activeTrack ??
        (widget.state.tracks.isNotEmpty ? widget.state.tracks.first : null);
    if (t == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: tokens.accent.withValues(alpha: 0.55)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 84,
              height: 84,
              child: ProceduralArtwork(
                title: t.title,
                paletteStart: t.paletteStart,
                paletteEnd: t.paletteEnd,
                showTitle: false,
                icon: Icons.album_rounded,
                borderRadius: 4,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      QualityBadge(
                        label: t.sourcePluginName,
                        color: tokens.accent,
                        filled: true,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        t.bitrateLabel,
                        style: TextStyle(
                          color: tokens.accent,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    t.title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    t.artist,
                    style: TextStyle(fontSize: 11.5, color: tokens.textSecondary),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '来源：${t.sourcePluginName}',
                    style: TextStyle(
                      fontSize: 10.5,
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
