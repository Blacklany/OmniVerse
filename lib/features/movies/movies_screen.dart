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
import 'catpaw_screen.dart';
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
  final Set<String> _visitedEcosystems = {'stremio'};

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

  void _openDetail(MediaTitle item, {String? heroTag}) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppPalette.sheetBg,
      builder: (_) => MovieDetailSheet(
        state: widget.state,
        media: item,
        heroTag: heroTag,
      ),
    );
  }

  void _showEcosystemPicker(String ecosystem) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppPalette.sheetBg,
      builder: (sheetCtx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: Text(
                '切换源生态',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            for (final (value, label, desc) in const [
              ('stremio', 'Stremio', '插件片库与聚合搜索'),
              ('tvbox', 'TVBox', '配置站点的分类与列表'),
              ('webox', 'WeBox', '已导入明文源的分类与列表'),
              ('catpaw', 'CatPawOpen', '猫爪源与网盘搜索'),
            ])
              ListTile(
                leading: Icon(
                  ecosystem == value
                      ? Icons.check_circle_rounded
                      : Icons.circle_outlined,
                  color: ecosystem == value
                      ? AppPalette.netflixRed
                      : AppPalette.textSecondary,
                ),
                title: Text(label),
                subtitle: Text(desc),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  if (ecosystem != value) {
                    widget.state.setMovieEcosystem(value);
                  }
                },
              ),
            const SizedBox(height: 8),
          ],
          ),
        ),
      ),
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
    // Continue watching in history-recency order, then aggregated
    // by title (v1.2.2): same show from several sources stacks
    // into one card instead of repeating across the row.
    final catalogById = {
      for (final m in widget.state.mediaCatalog) m.id: m,
    };
    final continueWatching = <MediaTitle>[
      for (final h in widget.state.history)
        if (h.section == AppSection.movies && catalogById[h.id] != null)
          catalogById[h.id]!,
    ];
    final continueGroups = CatalogOrganizer.groupByTitle(continueWatching);
    final ecosystem = widget.state.movieEcosystem;
    _visitedEcosystems.add(ecosystem);
    final ecoIndex = switch (ecosystem) {
      'tvbox' => 1,
      'webox' => 2,
      'catpaw' => 3,
      _ => 0,
    };
    return Scaffold(
      backgroundColor: AppPalette.cinemaBg,
      appBar: AppBar(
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
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16),
              ),
            ),
            const SizedBox(width: 8),
            // Ecosystem switch lives in the title (v1.1.3+20): tap to
            // pick Stremio / TVBox / WeBox, no resident segmented bar.
            Flexible(
              child: InkWell(
                onTap: () => _showEcosystemPicker(ecosystem),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('星幕影视', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          switch (ecosystem) {
                            'tvbox' => 'TVBox',
                            'webox' => 'WeBox',
                            'catpaw' => 'CatPawOpen',
                            _ => 'Stremio',
                          },
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: AppPalette.textSecondary,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.arrow_drop_down_rounded,
                        size: 20,
                        color: AppPalette.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '插件中心（Stremio / TVBox / WeBox / CatPawOpen）',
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
      body: IndexedStack(
              index: ecoIndex,
              children: [
                CustomScrollView(
                  slivers: [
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
                          height: 440,
                          decoration: BoxDecoration(
                            color: AppPalette.card,
                            borderRadius: BorderRadius.circular(16),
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
                                  : '片库为空。App 不带内置源，点右上角插件图标，在插件中心粘贴 manifest 链接添加你自己的 Stremio 插件，或添加 TVBox / WeBox / 猫爪源。'),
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
                  _buildHeroCard(hero)
                else
                  _buildHeroCarousel(),
                const SizedBox(height: 20),

                // Continue Watching
                if (continueGroups.isNotEmpty) ...[
                  Row(
                    children: [
                      Expanded(
                        child: _sectionHeader(
                          '继续观看',
                          '同名已聚合堆叠 · 长按卡片删除该片记录',
                        ),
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
                      itemCount: continueGroups.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (_, i) => FadeSlideIn(
                        index: i,
                        child: _buildContinueCard(continueGroups[i]),
                      ),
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
                    _sectionHeader(
                      '热门排行',
                      '按 IMDb 评分排序 · Top 10',
                      onViewAll: () => setState(() {
                        _selectedCategory = '全部';
                        _selectedGenre = null;
                        _selectedSource = null;
                      }),
                    ),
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
                    onViewAll: () => setState(() {
                      _selectedCategory = '电影';
                      _selectedGenre = null;
                      _selectedSource = null;
                    }),
                  ),
                  ..._catalogRow(
                    '剧集',
                    CatalogOrganizer.byType(
                      widget.state.mediaCatalog,
                      'series',
                    ),
                    onViewAll: () => setState(() {
                      _selectedCategory = '剧集';
                      _selectedGenre = null;
                      _selectedSource = null;
                    }),
                  ),
                  if (_sourceTags.length > 1)
                    for (final group in CatalogOrganizer.bySource(
                      widget.state.mediaCatalog,
                    ))
                      ..._catalogRow(
                        group.source,
                        group.items,
                        subtitle: '来自 ${group.source} 的片库',
                        onViewAll: () => setState(() {
                          _selectedCategory = '全部';
                          _selectedGenre = null;
                          _selectedSource = group.source;
                        }),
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
                mainAxisSpacing: 16,
                crossAxisSpacing: 10,
                childAspectRatio: 0.58,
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
                if (!_visitedEcosystems.contains('tvbox'))
                  const SizedBox.shrink()
                else if (widget.state.tvboxConfigs.isEmpty)
                  _emptyEcosystem(
                    icon: Icons.live_tv_rounded,
                    text: '还没有 TVBox 配置。去插件中心的「TVBox 配置」页签粘贴配置 URL 或 JSON 导入，导入后这里会显示站点分类与列表。',
                  )
                else
                  TvboxScreen(state: widget.state, embedded: true),
                if (!_visitedEcosystems.contains('webox'))
                  const SizedBox.shrink()
                else if (widget.state.weboxSources.isEmpty)
                  _emptyEcosystem(
                    icon: Icons.extension_rounded,
                    text: '还没有 WeBox 源。去插件中心的「WeBox 源」页签导入明文 .webox.js（加密 .enc 不支持），导入后这里会显示源的分类与列表。',
                  )
                else
                  WeboxScreen(state: widget.state, embedded: true),
                if (!_visitedEcosystems.contains('catpaw'))
                  const SizedBox.shrink()
                else if (widget.state.catpawSources.isEmpty)
                  _emptyEcosystem(
                    icon: Icons.pets_rounded,
                    text: '还没有猫爪源。去插件中心的「猫爪源」页签粘贴 index.js.md5 地址导入，'
                        '脚本下载校验后由内嵌 Node 运行；网盘 Cookie 在配置中心填。',
                  )
                else
                  CatpawScreen(state: widget.state, embedded: true),
              ],
      ),
    );
  }

  Widget _emptyEcosystem({required IconData icon, required String text}) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 52, color: AppPalette.textSecondary),
            const SizedBox(height: 14),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(color: AppPalette.textSecondary, height: 1.6),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _openPlugins, child: const Text('去插件中心导入')),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroCarousel() {
    final heroes = CatalogOrganizer.heroCarousel(widget.state.mediaCatalog);
    if (heroes.isEmpty) return const SizedBox.shrink();
    if (heroes.length == 1) {
      return _buildHeroCard(heroes.first);
    }
    final index = _heroIndex.clamp(0, heroes.length - 1);
    return Column(
      children: [
        SizedBox(
          height: 440,
          child: PageView.builder(
            controller: _heroCtrl,
            physics: const BouncingScrollPhysics(),
            itemCount: heroes.length,
            onPageChanged: (i) {
              setState(() => _heroIndex = i);
              // Manual swipe resets the auto-advance clock.
              _startHeroTimer();
            },
            itemBuilder: (_, i) => _buildHeroCard(heroes[i]),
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
      onTap: () => _openDetail(hero, heroTag: 'hero-${hero.id}'),
      child: Hero(
        tag: 'hero-${hero.id}',
        child: Container(
        height: 440,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(hero.paletteStart), Color(hero.paletteEnd)],
          ),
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
            // Shared bottom gradient: lands on near-black in both
            // themes so the white overlay text stays readable.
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
              left: 16,
              right: 16,
              bottom: 20,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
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
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 28,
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
                          onPressed: () => _openDetail(hero, heroTag: 'hero-${hero.id}'),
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
      ),
    );
  }

  /// Continue-watching card for one title group (v1.2.2): several
  /// records of the same title render as a stacked pile with a
  /// count chip; tap opens the most recent, long-press deletes
  /// every record of the title.
  Widget _buildContinueCard(List<MediaTitle> group) {
    final m = group.first;
    final stacked = group.length > 1;
    final heroTag = 'continue-${m.id}';
    return PressScale(
      child: GestureDetector(
        onTap: () => _openDetail(m, heroTag: heroTag),
        onLongPress: () {
          final ids = group.map((e) => e.id).toSet();
          final items = widget.state.history
              .where(
                (h) => h.section == AppSection.movies && ids.contains(h.id),
              )
              .toList();
          for (final item in items) {
            widget.state.removeHistoryItem(item);
          }
          if (items.isNotEmpty) {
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
                    // Stacked-pile layers peeking out behind.
                    if (stacked) ...[
                      Positioned.fill(
                        child: Transform.translate(
                          offset: const Offset(7, -5),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: AppPalette.elevated,
                              borderRadius: BorderRadius.circular(
                                PosterCard.radius,
                              ),
                              border: Border.all(
                                color: AppPalette.frostedBorder,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: Transform.translate(
                          offset: const Offset(3.5, -2.5),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: AppPalette.card,
                              borderRadius: BorderRadius.circular(
                                PosterCard.radius,
                              ),
                              border: Border.all(
                                color: AppPalette.frostedBorder,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                    Hero(
                      tag: heroTag,
                      child: ProceduralArtwork(
                        title: m.title,
                        paletteStart: m.paletteStart,
                        paletteEnd: m.paletteEnd,
                        accentHex: m.accentHex,
                        imageUrl: m.posterUrl,
                        borderRadius: PosterCard.radius,
                        showTitle: false,
                      ),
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
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          size: 28,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    if (stacked)
                      Positioned(
                        left: 6,
                        top: 6,
                        child: FrostedCard(
                          radius: 999,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          child: Text(
                            '${group.length} 条记录',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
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
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                stacked
                    ? '${group.length} 个来源 · 最近播放'
                    : '最近播放 · ${m.year == 0 ? '' : m.year}',
                style: TextStyle(
                  fontSize: 11,
                  color: AppPalette.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPosterCard(MediaTitle m, {String? heroTag}) {
    final tag = heroTag ?? 'grid-${m.id}';
    return PosterCard(
      title: m.title,
      subtitle: [
        if (m.year > 0) '${m.year}',
        if (m.rating > 0) '★ ${m.rating}',
      ].join(' · '),
      imageUrl: m.posterUrl,
      paletteStart: m.paletteStart,
      paletteEnd: m.paletteEnd,
      accentHex: m.accentHex,
      badgeLabel: m.isSeries ? '剧集' : '电影',
      heroTag: tag,
      onTap: () => _openDetail(m, heroTag: tag),
    );
  }

  List<Widget> _catalogRow(
    String title,
    List<MediaTitle> rowItems, {
    String? subtitle,
    VoidCallback? onViewAll,
  }) {
    if (rowItems.isEmpty) return const [];
    return [
      _sectionHeader(
        title,
        subtitle ?? '${rowItems.length} 部',
        onViewAll: onViewAll,
      ),
      SizedBox(
        height: 196,
        child: ListView.separated(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          scrollDirection: Axis.horizontal,
          itemCount: rowItems.length > 30 ? 30 : rowItems.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (_, i) => FadeSlideIn(
            index: i,
            child: SizedBox(
              width: 112,
              child: _buildPosterCard(
                rowItems[i],
                heroTag: 'row-$title-${rowItems[i].id}',
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 24),
    ];
  }

  Widget _buildTopTenCard(MediaTitle m, int rank) {
    return PressScale(
      child: GestureDetector(
        onTap: () => _openDetail(m, heroTag: 'top10-${m.id}'),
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
              child: Hero(
                tag: 'top10-${m.id}',
                child: ProceduralArtwork(
                  title: m.title,
                  subtitle: m.genres.isEmpty ? '${m.year}' : m.genres.first,
                  paletteStart: m.paletteStart,
                  paletteEnd: m.paletteEnd,
                  accentHex: m.accentHex,
                  imageUrl: m.posterUrl,
                  borderRadius: PosterCard.radius,
                ),
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }

  Widget _sectionHeader(
    String title,
    String subtitle, {
    VoidCallback? onViewAll,
  }) => Padding(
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
        if (onViewAll != null)
          InkWell(
            onTap: onViewAll,
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '查看全部',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppPalette.textSecondary,
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: AppPalette.textSecondary,
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}
