import 'dart:async';
import '../../widgets/cached_artwork_image.dart';

import 'package:material_ui/material_ui.dart';
import '../../core/catalog_organizer.dart';
import '../../core/models/media_models.dart';
import '../../core/responsive.dart';
import '../../core/services/app_state.dart';
import '../../core/theme/app_themes.dart';
import '../../widgets/search_history_bar.dart';
import '../../widgets/shared_widgets.dart';
import 'movie_detail_sheet.dart';
import 'movie_plugins_sheet.dart';
import 'tvbox_screen.dart';
import 'webox_screen.dart';

class MoviesScreen extends StatefulWidget {
  const MoviesScreen({
    super.key,
    required this.state,
    required this.onOpenSearch,
  });

  final AppState state;
  final VoidCallback onOpenSearch;

  @override
  State<MoviesScreen> createState() => _MoviesScreenState();
}

class _MoviesScreenState extends State<MoviesScreen> {
  String _selectedCategory = '全部';
  final List<String> _categories = const ['全部', '电影', '剧集'];
  String? _selectedGenre;
  String? _selectedSource;
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchText = '';
  List<MediaTitle>? _searchResults;
  bool _searching = false;
  String? _searchError;
  String? _searchNote;
  Timer? _debounce;
  int _searchGeneration = 0;

  // Hero carousel (v1.1.1): auto-advance + manual swipe + dots.
  final PageController _heroCtrl = PageController();
  Timer? _heroTimer;
  int _heroIndex = 0;

  void _startHeroTimer() {
    _heroTimer?.cancel();
    _heroTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || _isFiltering || !_heroCtrl.hasClients) return;
      final count = CatalogOrganizer.heroCarousel(
        widget.state.mediaCatalog,
      ).length;
      if (count < 2) return;
      final next = (_heroIndex + 1) % count;
      _heroCtrl.animateToPage(
        next,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.state.loadMovieCatalog();
    });
    _startHeroTimer();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _heroTimer?.cancel();
    _heroCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String v) {
    _searchText = v;
    _debounce?.cancel();
    if (v.trim().isEmpty) {
      _searchGeneration++;
      setState(() {
        _searchResults = null;
        _searchError = null;
        _searchNote = null;
        _searching = false;
      });
      return;
    }
    // Type-and-go: search 500ms after the last keystroke.
    _debounce = Timer(
      const Duration(milliseconds: 500),
      () => _runSearch(_searchText),
    );
  }

  Future<void> _runSearch(String q, {bool record = false}) async {
    if (record) {
      widget.state.recordSearchHistory(AppSection.movies, q);
    }
    final query = q.trim();
    if (query.isEmpty) {
      setState(() { _searchResults = null; _searchError = null; _searchNote = null; });
      return;
    }
    final generation = ++_searchGeneration;
    setState(() { _searching = true; _searchError = null; _searchNote = null; });
    final outcome = await widget.state.searchMovies(
      query,
      onPartial: (partial) {
        // Progressive: show each addon's results as they land.
        if (!mounted || generation != _searchGeneration) return;
        setState(() => _searchResults = partial);
      },
    );
    if (!mounted || generation != _searchGeneration) return;
    setState(() {
      _searchResults = outcome.results;
      _searching = false;
      _searchError = outcome.error;
      _searchNote = outcome.timedOut && outcome.results.isNotEmpty
          ? '部分插件响应超时，已显示先到的结果'
          : null;
    });
  }

  List<String> get _genreTags => CatalogOrganizer.genreTags(
    _searchResults ?? widget.state.mediaCatalog,
  );

  List<String> get _sourceTags =>
      CatalogOrganizer.sources(widget.state.mediaCatalog);

  bool get _isFiltering =>
      _searchResults != null ||
      _selectedCategory != '全部' ||
      _selectedGenre != null ||
      _selectedSource != null;

  List<MediaTitle> get _filteredCatalog {
    var all = _searchResults ?? widget.state.mediaCatalog;
    if (_selectedGenre != null) {
      all = all.where((m) => m.genres.contains(_selectedGenre)).toList();
    }
    if (_selectedSource != null) {
      all = all.where((m) => m.sourceAddon == _selectedSource).toList();
    }
    if (_selectedCategory == '全部') return all;
    return all.where((m) {
      switch (_selectedCategory) {
        case '电影':
          return m.type == 'movie';
        case '剧集':
          return m.type == 'series';
        default:
          return true;
      }
    }).toList();
  }

  void _openDetail(MediaTitle item) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppPalette.sheetBg,
      builder: (_) => MovieDetailSheet(state: widget.state, media: item),
    );
  }

  void _openPlugins() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppPalette.sheetBg,
      builder: (_) => MoviePluginsSheet(state: widget.state),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _filteredCatalog;
    final hero = _isFiltering
        ? (items.isNotEmpty ? items.first : null)
        : CatalogOrganizer.heroPick(widget.state.mediaCatalog);
    final historyIds = widget.state.history
        .where((h) => h.section == AppSection.movies)
        .map((h) => h.id)
        .toSet();
    final continueWatching = widget.state.mediaCatalog
        .where((m) => historyIds.contains(m.id))
        .toList();
    final enabledAddonsCount =
        widget.state.stremioAddons.where((a) => a.enabled).length +
            widget.state.tvboxConfigs.length;

    return Scaffold(
      backgroundColor: AppPalette.cinemaBg,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: AppPalette.cinemaBg,
            title: Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppPalette.netflixRed,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'O',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Text(
                  '星幕影视',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(width: 8),
                QualityBadge(
                  label: '$enabledAddonsCount 个插件',
                  color: AppPalette.netflixRed,
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: '插件中心（Stremio / TVBox）',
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
                // Category chips (Netflix style)
                SizedBox(
                  height: 38,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    scrollDirection: Axis.horizontal,
                    itemCount: _categories.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, idx) {
                      final cat = _categories[idx];
                      final selected = cat == _selectedCategory;
                      return GestureDetector(
                        onTap: () => setState(() => _selectedCategory = cat),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: selected
                                ? AppPalette.textPrimary
                                : AppPalette.card,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: selected
                                  ? AppPalette.textPrimary
                                  : AppPalette.hairline,
                            ),
                          ),
                          child: Text(
                            cat,
                            style: TextStyle(
                              color: selected ? AppPalette.cinemaBg : AppPalette.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),

                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: _onSearchChanged,
                    onSubmitted: (v) => _runSearch(v, record: true),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: '搜索电影 / 剧集（输入即搜）',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: _searching
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                            )
                          : IconButton(
                              icon: const Icon(Icons.arrow_forward_rounded),
                              onPressed: () => _runSearch(_searchText, record: true),
                            ),
                      isDense: true,
                      filled: true,
                      fillColor: AppPalette.inputFill,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                if (_genreTags.isNotEmpty)
                  SizedBox(
                    height: 40,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                      scrollDirection: Axis.horizontal,
                      itemCount: _genreTags.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, idx) {
                        final tag = _genreTags[idx];
                        final selected = tag == _selectedGenre;
                        return ChoiceChip(
                          label: Text(CatalogOrganizer.genreLabel(tag)),
                          selected: selected,
                          selectedColor: AppPalette.netflixRed,
                          labelStyle: TextStyle(
                            color: selected ? Colors.white : null,
                            fontWeight: selected
                                ? FontWeight.w800
                                : FontWeight.w500,
                            fontSize: 12.5,
                          ),
                          onSelected: (_) => setState(
                            () => _selectedGenre = selected ? null : tag,
                          ),
                        );
                      },
                    ),
                  ),
                if (_sourceTags.length > 1)
                  SizedBox(
                    height: 40,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      scrollDirection: Axis.horizontal,
                      itemCount: _sourceTags.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (_, idx) {
                        final source = _sourceTags[idx];
                        final selected = source == _selectedSource;
                        return ChoiceChip(
                          avatar: const Icon(Icons.extension_rounded, size: 14),
                          label: Text(source),
                          selected: selected,
                          selectedColor: AppPalette.iptvAccent,
                          labelStyle: TextStyle(
                            color: selected ? Colors.black : null,
                            fontWeight: selected
                                ? FontWeight.w800
                                : FontWeight.w500,
                            fontSize: 12.5,
                          ),
                          onSelected: (_) => setState(
                            () => _selectedSource = selected ? null : source,
                          ),
                        );
                      },
                    ),
                  ),
                SearchHistoryBar(
                  history: widget.state.movieSearchHistory,
                  accent: AppPalette.netflixRed,
                  onPick: (q) {
                    _searchCtrl.text = q;
                    _searchText = q;
                    _runSearch(q, record: true);
                  },
                  onRemove: (q) => widget.state.removeSearchHistory(
                    AppSection.movies,
                    q,
                  ),
                  onClear: () =>
                      widget.state.clearSearchHistory(AppSection.movies),
                ),
                if (_searching || _searchNote != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                    child: Text(
                      _searching
                          ? '正在搜索插件片库，先到的结果会先显示…'
                          : _searchNote!,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppPalette.textSecondary,
                      ),
                    ),
                  ),
                const SizedBox(height: 14),
                if (widget.state.isLoadingCatalog && items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          height: 410,
                          decoration: BoxDecoration(
                            color: AppPalette.card,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          alignment: Alignment.center,
                          child: const CircularProgressIndicator(
                            color: AppPalette.netflixRed,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          '正在加载片库…',
                          style: TextStyle(color: AppPalette.textSecondary),
                        ),
                      ],
                    ),
                  )
                else if (hero == null)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 32),
                    child: Column(
                      children: [
                        Icon(Icons.movie_outlined, size: 44, color: AppPalette.textSecondary),
                        const SizedBox(height: 12),
                        Text(
                          _searchError ?? widget.state.catalogError ??
                              (_searching
                                  ? '正在搜索…'
                                  : _searchResults != null
                                  ? '没有搜到相关影片，换个关键词或英文原名试试'
                                  : '片库为空。点右上角插件图标，在插件中心添加 Stremio 插件或 TVBox 配置，或重新加载 Cinemeta 片库。'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppPalette.textSecondary),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: () => widget.state.loadMovieCatalog(force: true),
                          child: const Text('重新加载片库'),
                        ),
                      ],
                    ),
                  )
                else if (_isFiltering)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: _buildHeroCard(hero),
                  )
                else
                  _buildHeroCarousel(),
                const SizedBox(height: 22),

                if (widget.state.tvboxConfigs.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: InkWell(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => TvboxScreen(state: widget.state),
                        ),
                      ),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppPalette.card,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppPalette.iptvAccent.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppPalette.iptvAccent.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.live_tv_rounded,
                                color: AppPalette.iptvAccent,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'TVBox 站点浏览',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '已导入 ${widget.state.tvboxConfigs.length} 份配置，当前：${widget.state.activeTvboxConfig?.name ?? ''}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: AppPalette.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right_rounded),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: InkWell(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => WeboxScreen(state: widget.state),
                      ),
                    ),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppPalette.card,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppPalette.iptvAccent.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppPalette.iptvAccent.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.extension_rounded,
                              color: AppPalette.iptvAccent,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'WeBox 源浏览',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  widget.state.weboxSources.isEmpty
                                      ? '导入明文 .webox.js 源（加密 .enc 不支持）'
                                      : '已导入 ${widget.state.weboxSources.length} 个源',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: AppPalette.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),

                // Continue Watching
                if (continueWatching.isNotEmpty) ...[
                  Row(
                    children: [
                      Expanded(
                        child: _sectionHeader('继续观看', '最近播放 · 长按卡片删除单条'),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('清空最近播放？'),
                              content: const Text('将删除全部影视播放记录。'),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('取消'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('清空'),
                                ),
                              ],
                            ),
                          );
                          if (ok == true) {
                            widget.state.clearHistory(
                              section: AppSection.movies,
                            );
                          }
                        },
                        icon: const Icon(Icons.delete_sweep_rounded, size: 16),
                        label: const Text('清空'),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ),
                  SizedBox(
                    height: 158,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      scrollDirection: Axis.horizontal,
                      itemCount: continueWatching.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (_, i) => _buildContinueCard(continueWatching[i]),
                    ),
                  ),
                  const SizedBox(height: 24),
                ],

                // Organized rows (only when not filtering/searching):
                // rating-ranked Top 10, movies and series in separate
                // rows, then one row per addon source. Any category /
                // genre / source selection switches to a single
                // filtered grid below so the filter truly applies.
                if (!_isFiltering &&
                    widget.state.mediaCatalog.isNotEmpty) ...[
                  // 为你推荐: genre-weighted from watch history;
                  // hidden entirely when there is no history.
                  if (CatalogOrganizer.recommendations(
                    widget.state.mediaCatalog,
                    historyIds,
                  ).isNotEmpty)
                    ..._catalogRow(
                      '为你推荐',
                      CatalogOrganizer.recommendations(
                        widget.state.mediaCatalog,
                        historyIds,
                      ),
                      subtitle: '按你看过的类型推荐',
                    ),
                  if (CatalogOrganizer.topRated(
                    widget.state.mediaCatalog,
                  ).isNotEmpty) ...[
                    _sectionHeader('热门排行', '按 IMDb 评分排序 · Top 10'),
                    SizedBox(
                      height: 185,
                      child: ListView.separated(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        scrollDirection: Axis.horizontal,
                        itemCount: CatalogOrganizer.topRated(
                          widget.state.mediaCatalog,
                        ).length,
                        separatorBuilder: (_, _) => const SizedBox(width: 10),
                        itemBuilder: (_, i) => _buildTopTenCard(
                          CatalogOrganizer.topRated(
                            widget.state.mediaCatalog,
                          )[i],
                          i + 1,
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                  ..._catalogRow(
                    '电影',
                    CatalogOrganizer.byType(widget.state.mediaCatalog, 'movie'),
                  ),
                  ..._catalogRow(
                    '剧集',
                    CatalogOrganizer.byType(
                      widget.state.mediaCatalog,
                      'series',
                    ),
                  ),
                  if (_sourceTags.length > 1)
                    for (final group in CatalogOrganizer.bySource(
                      widget.state.mediaCatalog,
                    ))
                      ..._catalogRow(
                        group.source,
                        group.items,
                        subtitle: '来自 ${group.source} 的片库',
                      ),
                ],
                _sectionHeader(
                  _searchResults != null
                      ? '搜索结果'
                      : _isFiltering
                          ? [
                              if (_selectedCategory != '全部') _selectedCategory,
                              if (_selectedGenre != null)
                                CatalogOrganizer.genreLabel(_selectedGenre!),
                              if (_selectedSource != null) _selectedSource!,
                            ].join(' · ')
                          : '全部片库',
                  '${items.length} 部影片',
                ),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverGrid.builder(
              itemCount: items.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount:
                    posterColumns(MediaQuery.sizeOf(context).width),
                mainAxisSpacing: 12,
                crossAxisSpacing: 10,
                childAspectRatio: 0.68,
              ),
              itemBuilder: (_, i) =>
                  FadeSlideIn(index: i, child: _buildPosterCard(items[i])),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: shellBottomContentInset(context, widget.state),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroCarousel() {
    final heroes = CatalogOrganizer.heroCarousel(widget.state.mediaCatalog);
    if (heroes.isEmpty) return const SizedBox.shrink();
    if (heroes.length == 1) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _buildHeroCard(heroes.first),
      );
    }
    final index = _heroIndex.clamp(0, heroes.length - 1);
    return Column(
      children: [
        SizedBox(
          height: 410,
          child: PageView.builder(
            controller: _heroCtrl,
            itemCount: heroes.length,
            onPageChanged: (i) {
              setState(() => _heroIndex = i);
              // Manual swipe resets the auto-advance clock.
              _startHeroTimer();
            },
            itemBuilder: (_, i) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _buildHeroCard(heroes[i]),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < heroes.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: i == index ? 18 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: i == index
                      ? AppPalette.netflixRed
                      : AppPalette.textSecondary.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildHeroCard(MediaTitle hero) {
    final inList = widget.state.movieWatchlist.contains(hero.id);
    return GestureDetector(
      onTap: () => _openDetail(hero),
      child: Container(
        height: 410,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(hero.paletteStart), Color(hero.paletteEnd)],
          ),
          border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          boxShadow: [
            BoxShadow(
              color: Color(hero.accentHex).withValues(alpha: 0.25),
              blurRadius: 32,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: Stack(
          children: [
            if (hero.backdropUrl != null || hero.posterUrl != null)
              Positioned.fill(
                child: CachedArtworkImage(
                  url: hero.backdropUrl ?? hero.posterUrl,
                  fit: BoxFit.cover,
                  cacheWidth: 900,
                  fallback: const SizedBox.shrink(),
                ),
              ),
            Positioned(
              right: -40,
              top: -30,
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(hero.accentHex).withValues(alpha: 0.26),
                ),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Color(0x66000000),
                      Color(0xEE0A0A0C),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              left: 20,
              right: 20,
              bottom: 22,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      QualityBadge(
                        label: hero.sourceAddon,
                        color: AppPalette.netflixRed,
                        filled: true,
                      ),
                      const SizedBox(width: 8),
                      QualityBadge(label: '★ ${hero.rating}', color: Colors.amber),
                      const SizedBox(width: 8),
                      QualityBadge(
                        label: hero.maturityRating,
                        color: Colors.white70,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    hero.title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 27,
                      fontWeight: FontWeight.w900,
                      height: 1.15,
                      letterSpacing: -0.4,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${hero.genres.join(" • ")} • ${hero.durationLabel}',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.8),
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    hero.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.72),
                      fontSize: 12.5,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () => _openDetail(hero),
                          icon: const Icon(Icons.play_arrow_rounded, size: 22),
                          label: const Text(
                            '立即播放',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.35),
                            ),
                            backgroundColor: Colors.white.withValues(alpha: 0.1),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onPressed: () {
                            widget.state.toggleWatchlist(hero.id);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  inList ? '已从片单移除' : '已加入我的片单',
                                ),
                              ),
                            );
                          },
                          icon: Icon(
                            inList ? Icons.check_rounded : Icons.add_rounded,
                            size: 20,
                          ),
                          label: Text(
                            inList ? '已在片单' : '我的片单',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContinueCard(MediaTitle m) {
    return GestureDetector(
      onTap: () => _openDetail(m),
      onLongPress: () {
        HistoryItem? item;
        for (final h in widget.state.history) {
          if (h.section == AppSection.movies && h.id == m.id) {
            item = h;
            break;
          }
        }
        if (item != null) {
          widget.state.removeHistoryItem(item);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('已删除「${m.title}」的播放记录')),
          );
        }
      },
      child: SizedBox(
        width: 185,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ProceduralArtwork(
                    title: m.title,
                    paletteStart: m.paletteStart,
                    paletteEnd: m.paletteEnd,
                    accentHex: m.accentHex,
                    imageUrl: m.posterUrl,
                    showTitle: false,
                  ),
                  Center(
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white70, width: 1.5),
                      ),
                      child: const Icon(Icons.play_arrow_rounded, size: 28, color: Colors.white),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: LinearProgressIndicator(
                      value: m.progress,
                      minHeight: 3.5,
                      backgroundColor: Colors.white24,
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        AppPalette.netflixRed,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              m.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
            Text(
              '最近播放 · ${m.year == 0 ? '' : m.year}',
              style: TextStyle(
                fontSize: 11,
                color: AppPalette.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPosterCard(MediaTitle m) {
    return GestureDetector(
      onTap: () => _openDetail(m),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ProceduralArtwork(
            title: m.title,
            subtitle: '${m.year} · ★ ${m.rating}',
            paletteStart: m.paletteStart,
            paletteEnd: m.paletteEnd,
            accentHex: m.accentHex,
            imageUrl: m.posterUrl,
          ),
          Positioned(
            top: 6,
            right: 6,
            child: QualityBadge(
              label: m.isSeries ? '剧集' : '电影',
              color: AppPalette.netflixRed,
              filled: true,
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _catalogRow(
    String title,
    List<MediaTitle> rowItems, {
    String? subtitle,
  }) {
    if (rowItems.isEmpty) return const [];
    return [
      _sectionHeader(title, subtitle ?? '${rowItems.length} 部'),
      SizedBox(
        height: 176,
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          scrollDirection: Axis.horizontal,
          itemCount: rowItems.length > 30 ? 30 : rowItems.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (_, i) =>
              SizedBox(width: 120, child: _buildPosterCard(rowItems[i])),
        ),
      ),
      const SizedBox(height: 24),
    ];
  }

  Widget _buildTopTenCard(MediaTitle m, int rank) {
    return GestureDetector(
      onTap: () => _openDetail(m),
      child: SizedBox(
        width: 148,
        child: Stack(
          children: [
            Positioned(
              left: 0,
              bottom: 0,
              child: Text(
                '$rank',
                style: TextStyle(
                  fontSize: 96,
                  fontWeight: FontWeight.w900,
                  height: 0.85,
                  color: AppPalette.textPrimary.withValues(alpha: 0.14),
                ),
              ),
            ),
            Positioned(
              right: 0,
              top: 0,
              bottom: 6,
              width: 112,
              child: ProceduralArtwork(
                title: m.title,
                subtitle: m.genres.isEmpty ? '${m.year}' : m.genres.first,
                paletteStart: m.paletteStart,
                paletteEnd: m.paletteEnd,
                accentHex: m.accentHex,
                imageUrl: m.posterUrl,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(String title, String subtitle) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Container(
          width: 4,
          height: 20,
          margin: const EdgeInsets.only(right: 8, bottom: 1),
          decoration: BoxDecoration(
            color: AppPalette.netflixRed,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Text(
          title,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              color: AppPalette.textSecondary,
            ),
          ),
        ),
      ],
    ),
  );
}
