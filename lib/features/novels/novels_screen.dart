import 'package:material_ui/material_ui.dart';
import '../../widgets/cached_artwork_image.dart';
import '../../core/models/media_models.dart';
import '../../core/responsive.dart';
import '../../core/services/app_state.dart';
import '../../core/services/novel_chart_service.dart';
import '../../core/theme/app_themes.dart';
import '../../widgets/search_history_bar.dart';
import '../../widgets/shared_widgets.dart';
import 'book_sources_sheet.dart';
import 'novel_reader_screen.dart';

class NovelsScreen extends StatefulWidget {
  const NovelsScreen({
    super.key,
    required this.state,
    required this.onOpenSearch,
  });

  final AppState state;
  final VoidCallback onOpenSearch;

  @override
  State<NovelsScreen> createState() => _NovelsScreenState();
}

class _NovelsScreenState extends State<NovelsScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  List<BookItem> _remoteResults = [];
  bool _searching = false;
  int _chartIndex = 0;
  final Map<int, NovelChart> _charts = {};
  bool _chartLoading = false;
  String? _chartError;
  bool _chartExpanded = false;
  String? _openingChartTitle;
  String _shelfGroupFilter = '全部';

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
      final chart = await widget.state.fetchNovelChart(index);
      if (!mounted) return;
      setState(() {
        _charts[index] = chart;
        _chartLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _chartLoading = false;
        _chartError = '$e';
      });
    }
  }

  /// Chart books are read through the user's own Legado sources:
  /// search by title across sources, open the best match.
  Future<void> _openChartBook(NovelChartEntry entry) async {
    final enabled = widget.state.bookSources.where((s) => s.enabled).toList();
    if (enabled.isEmpty) {
      final goImport = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('先导入书源'),
          content: Text(
            '《${entry.title}》在榜单上，但正文需要通过你自己的 Legado 书源阅读'
            '（起点/纵横正文是付费内容，App 不直接抓取）。先导入书源，再点榜单书即可跨源搜索打开。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('去导入书源'),
            ),
          ],
        ),
      );
      if (goImport == true && mounted) _openBookSources();
      return;
    }
    setState(() => _openingChartTitle = entry.title);
    _searchCtrl.text = entry.title;
    final found = await _searchAcrossSources(query: entry.title);
    if (!mounted) return;
    setState(() => _openingChartTitle = null);
    if (found.isEmpty) return; // _searchError already explains
    BookItem? best;
    for (final b in found) {
      if (b.title.trim() == entry.title &&
          (entry.author.isEmpty || b.author.contains(entry.author))) {
        best = b;
        break;
      }
    }
    best ??= found.where((b) => b.title.trim() == entry.title).firstOrNull;
    if (best != null) {
      await _addAndOpen(best);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('书源里没精确匹配到《${entry.title}》，已列出搜索结果供选择'),
        ),
      );
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openBookSources() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppPalette.sheetBg,
      builder: (_) => BookSourcesSheet(state: widget.state),
    );
  }

  Future<void> _confirmRemoveBook(BookItem book) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('从书架删除'),
        content: Text('删除《${book.title}》？阅读进度会一并清除，书源不受影响。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    widget.state.removeBookFromShelf(book.id);
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已删除《${book.title}》')),
    );
  }

  Future<void> _moveBookToGroup(BookItem book) async {
    final groups = widget.state.shelfGroups;
    final newGroupCtrl = TextEditingController();
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('《${book.title}》移到分组'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final g in groups)
                  ChoiceChip(
                    label: Text(g),
                    selected: book.shelfGroup == g,
                    onSelected: (_) => Navigator.pop(ctx, g),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: newGroupCtrl,
              decoration: const InputDecoration(
                labelText: '新建分组',
                hintText: '如：玄幻 / 在追 / 已完结',
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final g = newGroupCtrl.text.trim();
              Navigator.pop(ctx, g.isEmpty ? null : g);
            },
            child: const Text('移到新分组'),
          ),
        ],
      ),
    );
    newGroupCtrl.dispose();
    if (picked == null || !mounted) return;
    widget.state.setBookShelfGroup(book.id, picked);
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('《${book.title}》已移到「$picked」')),
    );
  }

  void _openReader(BookItem book, {bool startListening = false}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NovelReaderScreen(
          state: widget.state,
          book: book,
          autoStartTts: startListening,
        ),
      ),
    );
  }

  String? _searchError;
  String? _searchProgress;
  List<String> _sourceFailures = [];

  Future<List<BookItem>> _searchAcrossSources({String? query}) async {
    final q = (query ?? _searchCtrl.text).trim();
    if (q.isEmpty) return const [];
    widget.state.recordSearchHistory(AppSection.novels, q);
    final enabled = widget.state.bookSources.where((s) => s.enabled).toList();
    if (enabled.isEmpty) {
      setState(() {
        _searchError = widget.state.bookSources.isEmpty
            ? '还没有书源。点右上角书源图标，导入 Legado 书源后再搜书。'
            : '有 ${widget.state.bookSources.length} 个书源但全部被禁用，点下方按钮全部启用后再搜。';
        _searchProgress = null;
      });
      return const [];
    }
    setState(() {
      _searching = true;
      _searchError = null;
      _remoteResults = [];
      _sourceFailures = [];
      _searchProgress = '正在并发搜索 ${enabled.length} 个书源…';
    });
    final found = <BookItem>[];
    final failures = <String>[];
    var done = 0;
    // Fast sources first: last search's slow/failed sources go last.
    final ordered = List.of(enabled)
      ..sort((a, b) => widget.state.bookSourceRank(a.bookSourceName)
          .compareTo(widget.state.bookSourceRank(b.bookSourceName)));
    // Bounded concurrency (8 at a time); results stream in as each
    // source answers instead of waiting for the slowest one.
    var nextIndex = 0;
    Future<void> worker() async {
      while (nextIndex < ordered.length) {
        final src = ordered[nextIndex++];
        final sw = Stopwatch()..start();
        var failed = false;
        try {
          final results =
              await widget.state.bookSourceService.searchBooks(src, q);
          found.addAll(results);
          if (results.isEmpty) {
            failures.add('${src.bookSourceName}：无结果');
            failed = true;
          }
        } catch (e) {
          failures.add('${src.bookSourceName}：$e');
          failed = true;
        }
        sw.stop();
        widget.state.recordBookSourceSpeed(
          src.bookSourceName,
          sw.elapsedMilliseconds,
          failed: failed,
        );
        done++;
        if (mounted) {
          setState(() {
            _remoteResults = rankBookResults(found, q);
            _sourceFailures = List.of(failures);
            _searchProgress =
                '已完成 $done/${enabled.length} 个书源，找到 ${found.length} 本';
          });
        }
      }
    }

    await Future.wait([
      for (var i = 0; i < 8 && i < ordered.length; i++) worker(),
    ]);
    if (!mounted) return found;
    final ranked = rankBookResults(found, q);
    setState(() {
      _searching = false;
      _remoteResults = ranked;
      _sourceFailures = failures;
      _searchProgress = null;
      _searchError = found.isEmpty
          ? '已检索 ${enabled.length} 个书源，没有搜到「$q」。下方是各源失败原因，可换书名或导入更多书源。'
          : null;
    });
    return ranked;
  }

  /// Exact/contains title matches first, unrelated results folded to
  /// the end; same title+author from many sources deduped (first kept,
  /// alternates reachable via the switch-source dialog on failure).
  static List<BookItem> rankBookResults(List<BookItem> results, String q) {
    int score(BookItem b) {
      final title = b.title.trim();
      if (title == q) return 0;
      if (title.contains(q)) return 1;
      if (q.contains(title) && title.length >= 2) return 2;
      if (b.author.contains(q)) return 3;
      return 4;
    }

    final seen = <String>{};
    final deduped = <BookItem>[];
    final sorted = List.of(results)
      ..sort((a, b) => score(a).compareTo(score(b)));
    for (final b in sorted) {
      final key = '${b.title.trim()}|${b.author.trim()}|${b.sourceName}';
      if (seen.add(key)) deduped.add(b);
    }
    // Unrelated results (score 4) only shown when nothing relevant.
    final relevant = deduped.where((b) => score(b) < 4).toList();
    return relevant.isNotEmpty ? relevant : deduped;
  }

  Future<void> _addAndOpen(BookItem book) async {
    final source = widget.state.sourceForBook(book);
    var toOpen = book;
    if (source != null && book.chapters.isEmpty) {
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const Center(child: CircularProgressIndicator()),
      );
      try {
        toOpen = await widget.state.bookSourceService.fetchBookDetail(source, book);
      } catch (e) {
        if (mounted) Navigator.pop(context);
        if (mounted) {
          final alternates = _remoteResults
              .where((b) =>
                  b.title == book.title && b.sourceName != book.sourceName)
              .toList();
          showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('目录加载失败'),
              content: Text(
                '「${book.title}」在${book.sourceName}的目录没拉下来（源站可能失效或被拦）。'
                '${alternates.isEmpty ? '换个书名或导入更多书源再试。' : '可以换其他书源打开同一本书：'}',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('知道了'),
                ),
                for (final alt in alternates.take(3))
                  FilledButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _addAndOpen(alt);
                    },
                    child: Text('换${alt.sourceName}'),
                  ),
              ],
            ),
          );
        }
        return;
      }
      if (mounted) Navigator.pop(context);
    }
    widget.state.addBookToShelf(toOpen);
    if (mounted) _openReader(toOpen);
  }


  Widget _buildCharts() {
    final chart = _charts[_chartIndex];
    final entries = chart?.entries ?? const <NovelChartEntry>[];
    final shown = _chartExpanded ? entries : entries.take(10).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              '小说排行榜',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (var i = 0; i < AppState.novelChartNames.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(AppState.novelChartNames[i]),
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
        const SizedBox(height: 4),
        Text(
          '榜单来自起点/纵横公开排行；点书名用你的书源跨源搜索阅读',
          style: TextStyle(color: AppPalette.textSecondary, fontSize: 11.5),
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
            final opening = _openingChartTitle == e.title;
            return ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              onTap: opening ? null : () => _openChartBook(e),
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
                            ? AppPalette.amberText
                            : AppPalette.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: e.coverUrl != null
                        ? CachedArtworkImage(
                            url: e.coverUrl,
                            width: 36,
                            height: 48,
                            fit: BoxFit.cover,
                            cacheWidth: 108,
                            fallback: Container(
                              width: 36,
                              height: 48,
                              color: AppPalette.trackFill,
                              child: const Icon(Icons.menu_book_rounded, size: 18),
                            ),
                          )
                        : Container(
                            width: 36,
                            height: 48,
                            color: AppPalette.trackFill,
                            child: const Icon(Icons.menu_book_rounded, size: 18),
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
                [
                  e.author,
                  e.category,
                  e.metric,
                ].where((x) => x.isNotEmpty).join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: AppPalette.textSecondary),
              ),
              trailing: opening
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.chevron_right_rounded, size: 20),
            );
          }),
          if (entries.length > 10)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () =>
                    setState(() => _chartExpanded = !_chartExpanded),
                child: Text(_chartExpanded ? '收起' : '查看全部 ${entries.length} 本'),
              ),
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabledSources =
        widget.state.bookSources.where((s) => s.enabled).length;

    return Scaffold(
      backgroundColor: AppPalette.cinemaBg,
      body: responsiveBody(CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: AppPalette.cinemaBg,
            title: Row(
              children: [
                const Text(
                  '星幕书城',
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
                ),
                const SizedBox(width: 8),
                QualityBadge(
                  label: '$enabledSources 书源 · 听书',
                  color: const Color(0xFFF59E0B),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Legado 自定义书源管理',
                onPressed: _openBookSources,
                icon: const Icon(Icons.source_rounded),
              ),
              IconButton(
                tooltip: '全局搜索',
                onPressed: widget.onOpenSearch,
                icon: const Icon(Icons.search_rounded),
              ),
            ],
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                4,
                16,
                shellBottomContentInset(context, widget.state),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Search Bar across Legado book sources
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchCtrl,
                          onSubmitted: (_) => _searchAcrossSources(),
                          decoration: InputDecoration(
                            hintText: '聚合搜索已启用的 Legado 书源…',
                            prefixIcon: const Icon(Icons.search_rounded, size: 20),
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
                      const SizedBox(width: 8),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFF59E0B),
                          foregroundColor: Colors.black,
                        ),
                        onPressed: _searching ? null : _searchAcrossSources,
                        child: _searching
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Text('搜书'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  SearchHistoryBar(
                    history: widget.state.novelSearchHistory,
                    accent: const Color(0xFFF59E0B),
                    onPick: (q) {
                      _searchCtrl.text = q;
                      _searchAcrossSources(query: q);
                    },
                    onRemove: (q) => widget.state.removeSearchHistory(
                      AppSection.novels,
                      q,
                    ),
                    onClear: () =>
                        widget.state.clearSearchHistory(AppSection.novels),
                  ),

                  // Quick Book Source Banner
                  InkWell(
                    onTap: _openBookSources,
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: AppPalette.lightMode
                              ? const [Color(0xFFFFF3D6), Color(0xFFFFFFFF)]
                              : const [Color(0xFF2B2111), Color(0xFF17161C)],
                        ),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF59E0B).withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.menu_book_rounded,
                              color: Color(0xFFF59E0B),
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  '兼容阅读 3.0 (Legado) JSON 书源',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '支持 URL 订阅、JSON 粘贴、CSS 规则与净化正则；听书用 iOS 系统语音。含 JS 规则的书源可能无法解析。',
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

                  const SizedBox(height: 18),
                  _buildCharts(),

                  if (_searchProgress != null) ...[
                    const SizedBox(height: 14),
                    Text(_searchProgress!,
                        style: TextStyle(color: AppPalette.textSecondary, fontSize: 12.5)),
                  ],
                  if (_searchError != null) ...[
                    const SizedBox(height: 14),
                    Text(_searchError!,
                        style: TextStyle(color: AppPalette.warningText, height: 1.5, fontSize: 12.5)),
                    if (widget.state.bookSources.isNotEmpty &&
                        widget.state.bookSources.every((s) => !s.enabled))
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton(
                          onPressed: () {
                            widget.state.enableAllBookSources();
                            setState(() => _searchError = null);
                          },
                          child: const Text('全部启用书源'),
                        ),
                      ),
                  ],
                  if (_sourceFailures.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text(
                        '各书源结果（${_sourceFailures.length} 个无结果/失败）',
                        style: TextStyle(fontSize: 12.5, color: AppPalette.textSecondary),
                      ),
                      children: _sourceFailures
                          .map(
                            (f) => Align(
                              alignment: Alignment.centerLeft,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  f,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: AppPalette.textSecondary,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ],
                  if (_remoteResults.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    Text(
                      '书源搜索结果 (${_remoteResults.length})',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    ..._remoteResults.map(
                      (b) => Card(
                        color: AppPalette.card,
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text(b.title),
                          subtitle: Text('${b.author} · ${b.sourceName}'),
                          trailing: FilledButton.tonal(
                            onPressed: () => _addAndOpen(b),
                            child: const Text('加书架'),
                          ),
                          onTap: () => _addAndOpen(b),
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: 22),
                  const Text(
                    '我的书架',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  if (widget.state.books.isNotEmpty &&
                      !widget.state.backupHintDismissed) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.state.lastBackupAt == null
                                ? '阅读进度保存在本机；中枢页的 JSON / WebDAV 备份会包含书架与进度，换机前记得备一次。'
                                : '阅读进度已包含在备份中（上次备份 ${widget.state.lastBackupAt!.month}月${widget.state.lastBackupAt!.day}日），可在中枢页再次备份到 WebDAV。',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppPalette.textSecondary,
                              height: 1.4,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: '不再提示',
                          visualDensity: VisualDensity.compact,
                          onPressed: widget.state.dismissBackupHint,
                          icon: Icon(
                            Icons.close_rounded,
                            size: 15,
                            color: AppPalette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (widget.state.books.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(
                        '书架还是空的。先导入书源，再在上方搜书，点「加书架」即可阅读和听书。',
                        style: TextStyle(color: AppPalette.textSecondary, height: 1.55),
                      ),
                    ),
                  if (widget.state.books.isNotEmpty) ...[
                    SizedBox(
                      height: 38,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: widget.state.shelfGroups.length + 1,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (_, i) {
                          final g = i == 0
                              ? '全部'
                              : widget.state.shelfGroups[i - 1];
                          final count = g == '全部'
                              ? widget.state.books.length
                              : widget.state.books
                                    .where((b) => b.shelfGroup == g)
                                    .length;
                          return ChoiceChip(
                            label: Text('$g ($count)'),
                            selected: _shelfGroupFilter == g,
                            selectedColor: const Color(0xFFF59E0B),
                            labelStyle: TextStyle(
                              color: _shelfGroupFilter == g
                                  ? Colors.black
                                  : null,
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                            ),
                            onSelected: (_) =>
                                setState(() => _shelfGroupFilter = g),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  ...widget.state.books
                      .where(
                        (b) =>
                            _shelfGroupFilter == '全部' ||
                            b.shelfGroup == _shelfGroupFilter,
                      )
                      .map(
                    (book) => GestureDetector(
                      onLongPress: () => _confirmRemoveBook(book),
                      child: Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppPalette.card,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppPalette.hairline,
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GestureDetector(
                            onTap: () => _openReader(book),
                            child: SizedBox(
                              width: 82,
                              height: 112,
                              child: ProceduralArtwork(
                                title: book.title,
                                subtitle: book.author,
                                paletteStart: book.paletteStart,
                                paletteEnd: book.paletteEnd,
                                accentHex: 0xFFF59E0B,
                                icon: Icons.auto_stories_rounded,
                                borderRadius: 10,
                                imageUrl: book.coverUrl,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        book.title,
                                        style: const TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                    QualityBadge(
                                      label: book.status,
                                      color: const Color(0xFFF59E0B),
                                    ),
                                    IconButton(
                                      tooltip: '移到分组（当前：${book.shelfGroup}）',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () =>
                                          _moveBookToGroup(book),
                                      icon: Icon(
                                        Icons.folder_outlined,
                                        size: 19,
                                        color: AppPalette.textSecondary,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: '从书架删除',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () =>
                                          _confirmRemoveBook(book),
                                      icon: Icon(
                                        Icons.delete_outline_rounded,
                                        size: 19,
                                        color: AppPalette.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${book.author} · ${book.category} · ${book.wordCountLabel} · ${book.shelfGroup}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: AppPalette.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  book.intro,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppPalette.textSecondary,
                                    height: 1.35,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: AppPalette.textPrimary,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 6,
                                          ),
                                          side: BorderSide(
                                            color: AppPalette.textSecondary
                                                .withValues(alpha: 0.4),
                                          ),
                                        ),
                                        onPressed: () => _openReader(book),
                                        icon: const Icon(
                                          Icons.chrome_reader_mode_rounded,
                                          size: 16,
                                        ),
                                        label: const Text(
                                          '阅读',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: FilledButton.icon(
                                        style: FilledButton.styleFrom(
                                          backgroundColor: const Color(0xFFF59E0B),
                                          foregroundColor: Colors.black,
                                          padding: const EdgeInsets.symmetric(
                                            vertical: 6,
                                          ),
                                        ),
                                        onPressed: () => _openReader(
                                          book,
                                          startListening: true,
                                        ),
                                        icon: const Icon(
                                          Icons.headphones_rounded,
                                          size: 16,
                                        ),
                                        label: const Text(
                                          '听书',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                          ),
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
                  ),
                ],
              ),
            ),
          ),
        ],
      )),
    );
  }
}
