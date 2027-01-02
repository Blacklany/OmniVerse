import 'dart:async';

import 'package:material_ui/material_ui.dart';
import '../../core/catalog_organizer.dart';
import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/theme/app_themes.dart';
import '../../widgets/cinema_wall.dart';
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
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  bool _searchExpanded = false;
  final FocusNode _searchFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.state.loadMovieCatalog();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchFocus.dispose();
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

  void _openDrawer() => _scaffoldKey.currentState?.openDrawer();

  void _closeDrawer() => _scaffoldKey.currentState?.closeDrawer();

  /// Hidden source drawer (v1.3.0): ecosystem switch + the current
  /// ecosystem's sources, current entry orange-highlighted.
  /// Site-level switching stays on the site name inside TVBox /
  /// CatPaw (a different level), source management in the plugin
  /// centre.
  Widget _buildDrawer(String ecosystem) {
    final state = widget.state;
    CinemaDrawerEntry eco(String value, String label, String desc) =>
        CinemaDrawerEntry(
          label: label,
          subtitle: desc,
          selected: ecosystem == value,
          onTap: () {
            _closeDrawer();
            if (ecosystem != value) state.setMovieEcosystem(value);
          },
        );
    final sourceEntries = switch (ecosystem) {
      'tvbox' => [
          for (final c in state.tvboxConfigs)
            CinemaDrawerEntry(
              label: c.name,
              subtitle: '可用站点 ${c.supportedSites}/${c.sites.length}',
              selected: state.activeTvboxConfig?.id == c.id,
              onTap: () {
                _closeDrawer();
                state.setActiveTvboxConfig(c.id);
              },
            ),
        ],
      'webox' => [
          for (final w in state.weboxSources)
            CinemaDrawerEntry(
              label: w.needsCompute ? '${w.name}（WASM）' : w.name,
              selected: state.activeWeboxSourceId == w.id,
              onTap: () {
                _closeDrawer();
                state.setActiveWeboxSource(w.id);
              },
            ),
        ],
      'catpaw' => [
          for (final c in state.catpawSources)
            CinemaDrawerEntry(
              label: c.name,
              subtitle: state.catpawService.needsRestartFor(c)
                  ? '重启 App 后生效'
                  : null,
              selected: state.activeCatpawSourceId == c.id,
              onTap: () {
                _closeDrawer();
                if (state.activeCatpawSourceId != c.id) {
                  setCatpawActiveWithNotice(context, state, c);
                }
              },
            ),
        ],
      _ => [
          CinemaDrawerEntry(
            label: '全部插件',
            selected: _selectedSource == null,
            onTap: () {
              _closeDrawer();
              setState(() => _selectedSource = null);
            },
          ),
          for (final a in state.stremioAddons)
            CinemaDrawerEntry(
              label: a.name,
              subtitle: a.enabled ? null : '已停用',
              selected: _selectedSource == a.name,
              onTap: () {
                _closeDrawer();
                setState(() => _selectedSource = a.name);
              },
            ),
        ],
    };
    return CinemaSourceDrawer(
      sections: [
        (
          '生态',
          [
            eco('stremio', 'Stremio', '插件片库与聚合搜索'),
            eco('tvbox', 'TVBox', '配置站点的分类与列表'),
            eco('webox', 'WeBox', '已导入明文源的分类与列表'),
            eco('catpaw', 'CatPawOpen', '猫爪源与网盘搜索'),
          ],
        ),
        (
          switch (ecosystem) {
            'tvbox' => 'TVBox 配置',
            'webox' => 'WeBox 源',
            'catpaw' => '猫爪源',
            _ => 'Stremio 插件',
          },
          sourceEntries,
        ),
      ],
      footer: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 16),
        child: Material(
          color: Colors.white.withValues(alpha: 0.07),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () {
              _closeDrawer();
              _openPlugins();
            },
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Row(
                children: [
                  Icon(Icons.extension_rounded, color: Colors.white, size: 22),
                  SizedBox(width: 12),
                  Text(
                    '插件中心 / 配置',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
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
      key: _scaffoldKey,
      drawer: _buildDrawer(ecosystem),
      drawerEdgeDragWidth: 28,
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
                onTap: _openDrawer,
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
            tooltip: '全局搜索',
            onPressed: widget.onOpenSearch,
            icon: const Icon(Icons.search_rounded),
          ),
        ],
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: IndexedStack(
              index: ecoIndex,
              children: [
                CustomScrollView(
                  slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Cinema category rail (v1.3.0): search first, then
                // 推荐 / 电影 / 剧集 and the catalog's real genres,
                // blurred-poster cards with an orange indicator.
                CinemaCategoryRail(
                  items: [
                    CinemaCategory(
                      label: '搜索',
                      selected: _searchResults != null,
                      imageUrl: _railImage(null),
                      onTap: () {
                        setState(() => _searchExpanded = true);
                        WidgetsBinding.instance.addPostFrameCallback(
                          (_) => _searchFocus.requestFocus(),
                        );
                      },
                    ),
                    CinemaCategory(
                      label: '推荐',
                      selected: !_isFiltering,
                      imageUrl: _railImage(null),
                      onTap: () => setState(() {
                        _selectedCategory = '全部';
                        _selectedGenre = null;
                        _selectedSource = null;
                      }),
                    ),
                    CinemaCategory(
                      label: '电影',
                      selected: _selectedCategory == '电影' &&
                          _selectedGenre == null,
                      imageUrl: _railImage('movie'),
                      onTap: () => setState(() {
                        _selectedCategory = '电影';
                        _selectedGenre = null;
                      }),
                    ),
                    CinemaCategory(
                      label: '剧集',
                      selected: _selectedCategory == '剧集' &&
                          _selectedGenre == null,
                      imageUrl: _railImage('series'),
                      onTap: () => setState(() {
                        _selectedCategory = '剧集';
                        _selectedGenre = null;
                      }),
                    ),
                    for (final tag in _genreTags)
                      CinemaCategory(
                        label: CatalogOrganizer.genreLabel(tag),
                        selected: _selectedGenre == tag,
                        imageUrl: _genreImage(tag),
                        onTap: () => setState(
                          () => _selectedGenre =
                              _selectedGenre == tag ? null : tag,
                        ),
                      ),
                  ],
                ),
                if (_searchExpanded || _searchResults != null) ...[
                  const SizedBox(height: 12),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      controller: _searchCtrl,
                      focusNode: _searchFocus,
                      onChanged: _onSearchChanged,
                      onSubmitted: (v) => _runSearch(v, record: true),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: '搜索电影 / 剧集',
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        suffixIcon: _searching
                            ? const Padding(
                                padding: EdgeInsets.all(12),
                                child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                              )
                            : IconButton(
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  _onSearchChanged('');
                                  setState(() => _searchExpanded = false);
                                },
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
                ],
                if (_searchExpanded)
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
                          height: 300,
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
                else if (items.isEmpty)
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
                const SizedBox(height: 20),

                // Continue Watching
                if (continueGroups.isNotEmpty) ...[
                  Row(
                    children: [
                      Expanded(
                        child: CinemaSectionHeader(
                          title: '继续观看',
                          countLabel: '${continueGroups.length} 部',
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

                if (items.isNotEmpty)
                  CinemaSectionHeader(
                    title: _searchResults != null
                        ? '搜索结果'
                        : _selectedGenre != null
                            ? CatalogOrganizer.genreLabel(_selectedGenre!)
                            : _selectedSource != null
                                ? _selectedSource!
                                : _selectedCategory == '全部'
                                    ? '推荐'
                                    : _selectedCategory,
                    countLabel: '${items.length} 部',
                  ),
              ],
            ),
          ),
          ...cinemaWallSlivers(
            context: context,
            itemCount: items.length,
            bottomInset: shellBottomContentInset(context, widget.state),
            builder: (i, large) => FadeSlideIn(
              index: i,
              child: _buildPosterCard(items[i], large: large),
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
          ),
          // Floating round buttons (v1.3.0): source drawer + plugin
          // centre, above the existing bottom navigation.
          Positioned(
            left: 16,
            bottom: isWideShell(context)
                ? MediaQuery.paddingOf(context).bottom + 16
                : 64 + MediaQuery.paddingOf(context).bottom + 14,
            child: Row(
              children: [
                CinemaRoundButton(
                  icon: Icons.folder_copy_outlined,
                  tooltip: '来源',
                  onTap: _openDrawer,
                ),
                const SizedBox(width: 12),
                CinemaRoundButton(
                  icon: Icons.settings_rounded,
                  tooltip: '插件中心 / 配置',
                  onTap: _openPlugins,
                ),
              ],
            ),
          ),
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

  String? _railImage(String? type) {
    for (final m in widget.state.mediaCatalog) {
      if (type != null && m.type != type) continue;
      if (m.posterUrl != null && m.posterUrl!.startsWith('http')) {
        return m.posterUrl;
      }
    }
    return null;
  }

  String? _genreImage(String genre) {
    for (final m in widget.state.mediaCatalog) {
      if (!m.genres.contains(genre)) continue;
      if (m.posterUrl != null && m.posterUrl!.startsWith('http')) {
        return m.posterUrl;
      }
    }
    return null;
  }

  Widget _buildPosterCard(MediaTitle m, {bool large = false}) {
    final tag = 'wall-${m.id}';
    return OverlayPosterCard(
      title: m.title,
      subtitle: m.rating > 0
          ? '评分： ${m.rating}'
          : m.year > 0
              ? '${m.year}'
              : '',
      imageUrl: m.posterUrl,
      heroTag: tag,
      large: large,
      onTap: () => _openDetail(m, heroTag: tag),
    );
  }

}
