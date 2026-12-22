import 'package:material_ui/material_ui.dart';
import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/theme/app_themes.dart';
import '../../widgets/shared_widgets.dart';
import '../../core/services/music_download_service.dart';
import '../../core/services/music_source_service.dart';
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
  String _searchText = '';
  List<MusicTrack>? _searchResults;
  bool _searching = false;
  String? _searchError;

  Future<void> _runSearch(String q) async {
    final query = q.trim();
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
      backgroundColor: const Color(0xFF141418),
      builder: (_) => MusicPluginsSheet(state: widget.state),
    );
  }

  void _openImport() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF141418),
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

  @override
  Widget build(BuildContext context) {
    final style = widget.state.musicUiStyle;
    final tokens = AppPalette.forMusicStyle(style);
    final enabledPlugins =
        widget.state.musicPlugins.where((p) => p.enabled).length;
    final filteredTracks = _searchResults ?? widget.state.tracks;

    return Scaffold(
      backgroundColor: tokens.background,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: tokens.background.withValues(alpha: 0.94),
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
                // Instant UI Style Switcher (Spotify / Apple Music / Tidal)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                  child: Row(
                    children: MusicUiStyle.values.map((s) {
                      final active = s == style;
                      final st = AppPalette.forMusicStyle(s);
                      return Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(
                            right: s != MusicUiStyle.tidal ? 8 : 0,
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(tokens.buttonRadius),
                            onTap: () => widget.state.setMusicUiStyle(s),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 220),
                              padding: const EdgeInsets.symmetric(vertical: 9),
                              decoration: BoxDecoration(
                                color: active ? st.accent : tokens.surface,
                                borderRadius: BorderRadius.circular(
                                  s == MusicUiStyle.spotify ? 999 : 10,
                                ),
                                border: Border.all(
                                  color: active
                                      ? st.accent
                                      : Colors.white.withValues(alpha: 0.1),
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                s.label,
                                style: TextStyle(
                                  color: active ? st.onAccent : Colors.white70,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),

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
                      child: const Text(
                        '内置酷我 + 网易云已就绪，在上方搜索框输入歌名或歌手即可在线搜索播放；也可以导入歌单，或在插件管理里添加 Eclipse 插件。',
                        style: TextStyle(height: 1.5, color: Colors.white70),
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
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Text(
                      '还没有歌单。点「导入歌单」粘贴歌单文本或网易云歌单链接导入，导入后自动匹配酷我/网易云播放。',
                      style: TextStyle(color: Colors.white54, height: 1.45),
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
                    child: Text(_searchError!, style: const TextStyle(color: Colors.orangeAccent, height: 1.45)),
                  )
                else if (_searchResults != null && filteredTracks.isEmpty && !_searching)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Text('没有搜到相关歌曲，换个关键词试试。', style: TextStyle(color: Colors.white54)),
                  )
                else if (_searchResults == null && filteredTracks.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Text('队列为空，搜索一首歌开始播放。', style: TextStyle(color: Colors.white54)),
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
                      onPressed: () => widget.state.toggleLikeTrack(t.id),
                      icon: Icon(
                        liked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        color: liked ? tokens.accent : Colors.white54,
                        size: 20,
                      ),
                    ),
                  );
                }),
                const SizedBox(height: 110),
              ],
            ),
          ),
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
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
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
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 3.1,
        ),
        itemBuilder: (_, i) {
          final t = picks[i];
          return InkWell(
            onTap: () {
              widget.state.playTrack(t);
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
                widget.state.playTrack(pl.tracks.first);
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
                      const Icon(Icons.play_circle_fill_rounded, size: 32),
                      const SizedBox(width: 8),
                      Text(
                        '播放歌单 (${pl.tracks.length} 首)',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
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
          color: const Color(0xFF0A0A0D),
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
                      color: Colors.white.withValues(alpha: 0.55),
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
