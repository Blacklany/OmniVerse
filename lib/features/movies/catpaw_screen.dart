import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/services/catpaw_service.dart';
import '../../core/theme/app_themes.dart';
import '../../widgets/cinema_wall.dart';
import '../../widgets/shared_widgets.dart';
import 'episode_switcher.dart';
import 'video_player_screen.dart';

void _toast(BuildContext context, String msg) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(msg), duration: const Duration(seconds: 5)),
  );
}

/// Import dialog shared by the CatPaw page and the plugin centre.
/// Downloads + MD5-verifies the bundle, persists the source and
/// selects it. Returns the imported source, or null when cancelled.
Future<CatpawSource?> showCatpawImportDialog(
  BuildContext context,
  AppState state,
) async {
  final runningBefore = state.catpawService.runningSourceId;
  final addressCtrl = TextEditingController();
  final nameCtrl = TextEditingController();
  var importing = false;
  String? error;
  final source = await showDialog<CatpawSource>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: const Text('导入猫爪源'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: addressCtrl,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText: '粘贴 index.js.md5 地址',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  hintText: '名称',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '将下载同目录的 index.js 与 index.config.js（可选）到本机并校验 MD5，'
                '再由内嵌 Node 运行。网盘 Cookie 在启动后的「配置中心」里填。\n'
                '内嵌 Node 只能启动一次：若已有猫爪源在运行，新源设为当前后需完全退出并重启 App 才生效。',
                style: TextStyle(
                  color: AppPalette.textSecondary,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: 10),
                Text(
                  error!,
                  style: TextStyle(color: AppPalette.netflixRed, fontSize: 12.5, height: 1.45),
                ),
              ],
              if (importing) ...[
                const SizedBox(height: 14),
                const Row(
                  children: [
                    SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 10),
                    Text('正在下载并校验源脚本…'),
                  ],
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: importing ? null : () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: importing
                ? null
                : () async {
                    setLocal(() {
                      importing = true;
                      error = null;
                    });
                    try {
                      final imported = await state.catpawService.importInput(
                        addressCtrl.text,
                        name: nameCtrl.text,
                      );
                      state.addCatpawSource(imported);
                      if (ctx.mounted) Navigator.pop(ctx, imported);
                    } catch (e) {
                      if (ctx.mounted) {
                        setLocal(() {
                          importing = false;
                          error = '$e';
                        });
                      }
                    }
                  },
            child: const Text('导入'),
          ),
        ],
      ),
    ),
  );
  if (source == null || !context.mounted) return source;
  if (runningBefore != null && runningBefore != source.id) {
    _toast(
      context,
      '已导入并设为当前源「${source.name}」；猫爪服务正在运行其他源，'
      '完全退出并重启 App 后生效',
    );
  } else if (runningBefore == source.id) {
    _toast(context, '已更新源「${source.name}」文件；正在运行的是旧脚本，重启 App 后生效');
  } else {
    _toast(context, '已导入猫爪源「${source.name}」');
  }
  return source;
}

/// Delete confirmation shared by the CatPaw page and plugin centre.
Future<bool> showCatpawDeleteDialog(
  BuildContext context,
  AppState state,
  CatpawSource source,
) async {
  final running = state.catpawService.startedSourceId == source.id;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('删除猫爪源「${source.name}」？'),
      content: Text(
        running
            ? '该源正在内嵌 Node 里运行。删除后记录立即移除，但服务要完全退出并重启 App 后才彻底停用，本地文件暂保留。'
            : '将删除该源记录及其下载到本机的脚本与配置（含配置中心填的 Cookie）。',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('删除'),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  state.removeCatpawSource(source.id);
  if (context.mounted) {
    _toast(
      context,
      running
          ? '已删除「${source.name}」记录；完全退出并重启 App 后彻底停用'
          : '已删除猫爪源「${source.name}」',
    );
  }
  return true;
}

/// Select [source] as current, telling the user plainly when the
/// switch needs an app restart (Node already running another source).
void setCatpawActiveWithNotice(
  BuildContext context,
  AppState state,
  CatpawSource source,
) {
  state.setActiveCatpawSource(source.id);
  if (state.catpawService.needsRestartFor(source)) {
    _toast(
      context,
      '已设为当前源「${source.name}」；猫爪服务正在运行其他源，'
      '完全退出并重启 App 后生效',
    );
  } else {
    _toast(context, '已设为当前猫爪源「${source.name}」');
  }
}

/// Configuration centre page: the running bundle's own web UI
/// (current bundles mount it at `http://127.0.0.1:<port>/website/`),
/// where net-disk cookies are filled in. Rendered by the native
/// WKWebView platform view.
class CatpawConfigCenterPage extends StatelessWidget {
  const CatpawConfigCenterPage({super.key, required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('猫爪配置中心')),
      body: UiKitView(
        viewType: 'omniverse/webview',
        creationParams: <String, dynamic>{'url': url},
        creationParamsCodec: const StandardMessageCodec(),
      ),
    );
  }
}

/// Start the selected source if needed, then open its configuration
/// centre. Returns true when the page was opened (callers refresh
/// the site afterwards, since cookies may have changed).
Future<bool> openCatpawConfigCenter(
  BuildContext context,
  AppState state,
) async {
  final source = state.activeCatpawSource;
  if (source == null) {
    _toast(context, '还没有猫爪源，请先导入 index.js.md5 地址');
    return false;
  }
  CatpawSession session;
  var progressOpen = false;
  if (!state.catpawService.isRunning(source.id)) {
    progressOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 16),
            Expanded(child: Text('正在启动猫爪服务，首次启动可能需要几十秒…')),
          ],
        ),
      ),
    ).then((_) => progressOpen = false);
  }
  try {
    session = await state.catpawService.ensureStarted(source);
  } catch (e) {
    if (context.mounted) _toast(context, '$e');
    return false;
  } finally {
    if (progressOpen && context.mounted) {
      Navigator.of(context).pop();
    }
  }
  final url = await state.catpawService.resolveConfigCenterUrl(session);
  if (!context.mounted) return false;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => CatpawConfigCenterPage(url: url),
    ),
  );
  return true;
}

/// CatPawOpen browser: start the selected bundle in the embedded
/// Node, switch sites, browse categories/filters, search the current
/// site or aggregate across searchable sites, open detail lines and
/// episodes, and play through the shared video player.
class CatpawScreen extends StatefulWidget {
  const CatpawScreen({super.key, required this.state, this.embedded = false});
  final AppState state;
  final bool embedded;

  @override
  State<CatpawScreen> createState() => _CatpawScreenState();
}

class _CatpawScreenState extends State<CatpawScreen> {
  CatpawSource? _source;
  List<CatpawSite> _sites = [];
  CatpawSite? _site;
  List<CatpawCategory> _categories = [];
  String? _categoryId; // null = home recommendations
  List<CatpawVod> _homeVods = [];
  Map<String, List<CatpawFilterGroup>> _filtersByCategory = {};
  final Map<String, Map<String, String>> _selectedFilters = {};
  List<CatpawVod> _vods = [];
  int _page = 1;
  int _pageCount = 1;
  bool _starting = false;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;
  String? _restartMessage;
  bool _searchMode = false;
  bool _aggregateSearch = false;
  String _searchQuery = '';
  final _searchCtrl = TextEditingController();
  // Search area collapsed by default (v1.2.1): the header search icon
  // expands it (field + current-site/aggregate switch); submitting
  // or scrolling the grid collapses it back to full-screen content.
  bool _searchExpanded = false;
  final _searchFocus = FocusNode();
  // Net-disk transfer guard (v1.2.1): default OFF = net-disk lines
  // never play (and never transfer/delete) without explicit opt-in.
  bool _panTransferAllowed = false;
  static const _panAllowedKey = 'catpaw_pan_transfer_allowed';
  int _gen = 0;

  AppState get state => widget.state;
  CatpawService get _service => state.catpawService;

  @override
  void initState() {
    super.initState();
    state.addListener(_onStateChanged);
    SharedPreferences.getInstance().then((prefs) {
      if (mounted) {
        setState(
          () => _panTransferAllowed = prefs.getBool(_panAllowedKey) ?? false,
        );
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
  }

  @override
  void dispose() {
    state.removeListener(_onStateChanged);
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// Source selection changed elsewhere (plugin centre / import /
  /// backup restore): boot the new selection, or show the restart
  /// notice when Node is already running another bundle.
  void _onStateChanged() {
    if (!mounted) return;
    if (state.activeCatpawSourceId != _source?.id) _boot();
  }

  void _toastMsg(String msg) => _toast(context, msg);

  Future<void> _boot() async {
    final source = state.activeCatpawSource;
    final gen = ++_gen;
    if (source == null) {
      setState(() {
        _source = null;
        _sites = [];
        _site = null;
        _vods = [];
        _starting = false;
        _loading = false;
        _error = null;
        _restartMessage = null;
      });
      return;
    }
    if (_service.needsRestartFor(source)) {
      setState(() {
        _source = source;
        _starting = false;
        _loading = false;
        _error = null;
        _restartMessage =
            '已选择「${source.name}」，但猫爪服务正在运行其他源。'
            '内嵌 Node 只能启动一次，请完全退出并重启 App，'
            '重启后将自动使用所选源。';
      });
      return;
    }
    setState(() {
      _source = source;
      _sites = [];
      _site = null;
      _vods = [];
      _starting = true;
      _error = null;
      _restartMessage = null;
    });
    try {
      final session = await _service.ensureStarted(source);
      if (!mounted || gen != _gen) return;
      setState(() {
        _sites = session.sites;
        _starting = false;
        if (session.sites.isEmpty) {
          _error =
              '源「${source.name}」已启动（127.0.0.1:${session.port}），'
              '但 /config 没有可用站点。可打开配置中心检查，或换一个源。';
        }
      });
      if (session.sites.isNotEmpty) {
        final keep = session.sites
            .where((s) => s.key == _site?.key)
            .firstOrNull;
        await _selectSite(keep ?? session.sites.first);
      }
    } catch (e) {
      if (!mounted || gen != _gen) return;
      setState(() {
        _starting = false;
        if (e is CatpawException && e.needsRestart) {
          _restartMessage = e.message;
        } else {
          _error = '$e';
        }
      });
    }
  }

  Future<void> _refresh() async {
    final source = state.activeCatpawSource;
    if (source == null || _service.needsRestartFor(source)) {
      await _boot();
      return;
    }
    try {
      final sites = await _service.refreshConfig();
      if (!mounted) return;
      setState(() => _sites = sites);
      final keep = sites.where((s) => s.key == _site?.key).firstOrNull;
      final site = keep ?? (sites.isEmpty ? null : sites.first);
      if (site != null) await _selectSite(site, forceInit: true);
    } catch (e) {
      _toastMsg('刷新失败：$e');
      final site = _site;
      if (site != null) await _selectSite(site, forceInit: true);
    }
  }

  Future<void> _selectSite(CatpawSite site, {bool forceInit = false}) async {
    final gen = ++_gen;
    setState(() {
      _site = site;
      _categories = [];
      _categoryId = null;
      _homeVods = [];
      _filtersByCategory = {};
      _vods = [];
      _page = 1;
      _pageCount = 1;
      _searchMode = false;
      _loading = true;
      _error = null;
    });
    try {
      try {
        final toast = await _service.initSite(site, force: forceInit);
        if (toast != null && mounted && gen == _gen) _toastMsg(toast);
      } catch (e) {
        if (mounted && gen == _gen) _toastMsg('站点初始化提示：$e');
      }
      final home = await _service.home(site);
      if (!mounted || gen != _gen) return;
      setState(() {
        _categories = home.categories;
        _filtersByCategory = home.filters;
        _homeVods = home.list;
        _vods = home.list;
        _loading = false;
      });
      if (home.toast != null) _toastMsg(home.toast!);
      if (home.list.isEmpty && home.categories.isNotEmpty) {
        await _loadCategory(home.categories.first.id, gen: gen);
      }
    } catch (e) {
      if (!mounted || gen != _gen) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _loadCategory(
    String categoryId, {
    int page = 1,
    bool append = false,
    int? gen,
  }) async {
    final site = _site;
    if (site == null) return;
    final g = gen ?? ++_gen;
    setState(() {
      _categoryId = categoryId;
      _searchMode = false;
      if (append) {
        _loadingMore = true;
      } else {
        _loading = true;
        _error = null;
      }
    });
    try {
      final result = await _service.category(
        site,
        categoryId: categoryId,
        page: page,
        filters: _selectedFilters[categoryId] ?? const {},
      );
      if (!mounted || g != _gen) return;
      setState(() {
        _vods = append ? [..._vods, ...result.vods] : result.vods;
        _page = result.page;
        _pageCount = result.pageCount;
        _loading = false;
        _loadingMore = false;
        if (result.filters.isNotEmpty) {
          _filtersByCategory = {
            ..._filtersByCategory,
            categoryId: result.filters,
          };
        }
        if (!append && result.vods.isEmpty) {
          _error = '该分类暂无内容，换个分类或筛选试试';
        }
      });
      if (result.toast != null) _toastMsg(result.toast!);
    } catch (e) {
      if (!mounted || g != _gen) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        if (!append) _error = '$e';
      });
      if (append) _toastMsg('加载更多失败：$e');
    }
  }

  int _activeFilterCount(
    List<CatpawFilterGroup> groups,
    Map<String, String> selected,
  ) {
    var n = 0;
    for (final g in groups) {
      final v = selected[g.key] ?? '';
      // First option is conventionally 全部/default.
      final def = g.options.isEmpty ? '' : g.options.first.value;
      if (v.isNotEmpty && v != def) n++;
    }
    return n;
  }

  Widget _filterButton(
    List<CatpawFilterGroup> groups,
    Map<String, String> selected,
  ) {
    final n = _activeFilterCount(groups, selected);
    return OutlinedButton.icon(
      onPressed: () => _showFilterSheet(groups, selected),
      icon: const Icon(Icons.tune_rounded, size: 16),
      label: Text(n == 0 ? '筛选' : '筛选 · $n'),
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        foregroundColor: n == 0 ? null : cinemaAccent,
        side: n == 0 ? null : const BorderSide(color: cinemaAccent),
      ),
    );
  }

  /// Collapsed filters (v1.3.0 fix): 类型/地区/排序/年年代/平台
  /// rows used to sit resident over half the screen under a
  /// category. They now live in this sheet; pick, tap 确定,
  /// sheet closes and the wall refreshes once.
  void _showFilterSheet(
    List<CatpawFilterGroup> groups,
    Map<String, String> selected,
  ) {
    final pending = {...selected};
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppPalette.sheetBg,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setLocal) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.82,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 18, 20, 6),
                  child: Text(
                    '筛选',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
                    children: [
                      for (final group in groups) ...[
                        Text(
                          cinemaCleanLabel(group.name),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final option in group.options)
                              ChoiceChip(
                                label: Text(
                                  cinemaCleanLabel(option.name),
                                ),
                                selected:
                                    (pending[group.key] ?? '') ==
                                        option.value,
                                onSelected: (_) => setLocal(
                                  () =>
                                      pending[group.key] = option.value,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 18),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                  child: Row(
                    children: [
                      OutlinedButton(
                        onPressed: () {
                          Navigator.pop(sheetCtx);
                          final categoryId = _categoryId;
                          if (categoryId == null) return;
                          _selectedFilters[categoryId] = {};
                          _loadCategory(categoryId);
                        },
                        child: const Text('重置'),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: () {
                            Navigator.pop(sheetCtx);
                            final categoryId = _categoryId;
                            if (categoryId == null) return;
                            _selectedFilters[categoryId] = pending;
                            _loadCategory(categoryId);
                          },
                          child: const Text('确定'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _search({int page = 1, bool append = false}) async {
    final q = append ? _searchQuery : _searchCtrl.text.trim();
    if (q.isEmpty) return;
    if (!append) {
      _searchQuery = q;
      state.recordSearchHistory(AppSection.movies, q);
    }
    final gen = append ? _gen : ++_gen;
    setState(() {
      _searchMode = true;
      if (!append) _searchExpanded = false;
      if (append) {
        _loadingMore = true;
      } else {
        _loading = true;
        _error = null;
        // Clear stale results so the header count/page never shows
        // the previous list while the new search is still running.
        _vods = [];
        _page = 1;
        _pageCount = 1;
      }
    });
    try {
      if (_aggregateSearch && !append) {
        final result = await _service.searchAll(
          _sites,
          q,
          onProgress: (vods) {
            if (!mounted || gen != _gen) return;
            // Render each site's results as they arrive instead of
            // spinning until the slowest spider answers.
            setState(() => _vods = vods);
          },
        );
        if (!mounted || gen != _gen) return;
        setState(() {
          _vods = result.vods;
          _page = 1;
          _pageCount = 1;
          _loading = false;
          // Per-site failures (e.g. net-disk sites without a
          // cookie) are skipped silently; only "nothing found"
          // is surfaced.
          _error = result.vods.isEmpty ? '没有搜到「$q」' : null;
        });
        if (result.toast != null) _toastMsg(result.toast!);
        return;
      }
      final site = _site;
      if (site == null) {
        if (mounted && gen == _gen) {
          setState(() {
            _loading = false;
            _loadingMore = false;
          });
        }
        return;
      }
      final result = await _service.search(site, q, page: page);
      if (!mounted || gen != _gen) return;
      setState(() {
        _vods = append ? [..._vods, ...result.vods] : result.vods;
        _page = result.page;
        _pageCount = result.pageCount;
        _loading = false;
        _loadingMore = false;
        if (!append && result.vods.isEmpty) _error = '没有搜到「$q」';
      });
      if (result.toast != null) _toastMsg(result.toast!);
    } catch (e) {
      if (!mounted || gen != _gen) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        if (!append) _error = '$e';
      });
      if (append) _toastMsg('加载更多失败：$e');
    }
  }

  void _loadMore() {
    if (_loadingMore || _page >= _pageCount) return;
    if (_searchMode) {
      _search(page: _page + 1, append: true);
    } else if (_categoryId != null) {
      _loadCategory(_categoryId!, page: _page + 1, append: true);
    }
  }

  void _exitSearch() {
    _gen++;
    setState(() {
      _searchMode = false;
      _searchExpanded = false;
      _error = null;
      if (_categoryId == null) {
        _vods = _homeVods;
        _page = 1;
        _pageCount = 1;
      }
    });
    if (_categoryId != null) _loadCategory(_categoryId!);
  }

  Future<T> _withProgress<T>(Future<T> Function() task) async {
    var dialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    ).then((_) => dialogOpen = false);
    try {
      return await task();
    } finally {
      if (mounted && dialogOpen) Navigator.of(context).pop();
    }
  }

  CatpawSite? _siteFor(CatpawVod vod) {
    for (final s in _sites) {
      if (s.key == vod.siteKey) return s;
    }
    return _site;
  }

  Future<void> _openVod(CatpawVod vod, {String? heroTag}) async {
    final site = _siteFor(vod);
    if (site == null) return;
    // Discovery/index sites （豆瓣首页 etc., `indexs: 1`) have no
    // playable detail: tapping an item aggregate-searches its
    // title across the other sites so the user picks a site to
    // play from. Sites that fail (e.g. net-disk without cookie)
    // are skipped silently by the aggregate search UI.
    if (site.isIndex) {
      final title = vod.name.trim();
      if (title.isEmpty) return;
      setState(() {
        _aggregateSearch = true;
        _searchExpanded = false;
      });
      _searchCtrl.text = title;
      await _search();
      return;
    }
    var full = vod;
    try {
      full = await _withProgress(() => _service.detail(site, vod.id));
      // Some sites return placeholder name/pic on detail; keep the
      // list item's real title and cover then.
      if (full.name.isEmpty || full.pic.isEmpty) {
        full = CatpawVod(
          id: full.id,
          name: full.name.isEmpty ? vod.name : full.name,
          pic: full.pic.isEmpty ? vod.pic : full.pic,
          remarks: full.remarks,
          year: full.year,
          area: full.area,
          actor: full.actor,
          director: full.director,
          content: full.content,
          typeName: full.typeName,
          tag: full.tag,
          siteKey: site.key,
          siteName: site.name,
          playGroups: full.playGroups,
        );
      }
    } catch (e) {
      if (vod.playGroups.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('详情加载失败：$e'),
            duration: const Duration(seconds: 6),
            action: SnackBarAction(
              label: '重试',
              onPressed: () => _openVod(vod),
            ),
          ),
        );
        return;
      }
      _toastMsg('详情加载失败，先用列表信息播放：$e');
    }
    if (!mounted) return;
    if (full.toast != null) _toastMsg(full.toast!);
    final detail = full;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppPalette.sheetBg,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DetailBackdropHeader(
                  title: detail.name,
                  subtitle: [
                    detail.typeName,
                    detail.year,
                    detail.area,
                    detail.remarks,
                  ].where((e) => e.isNotEmpty).join(' · '),
                  imageUrl: detail.pic,
                  badges: [(site.name, AppPalette.netflixRed, true)],
                  onClose: () => Navigator.pop(ctx),
                  heroTag: heroTag,
                ),
                if (detail.actor.isNotEmpty || detail.director.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      [
                        if (detail.director.isNotEmpty)
                          '导演：${detail.director}',
                        if (detail.actor.isNotEmpty) '主演：${detail.actor}',
                      ].join('  '),
                      style: TextStyle(
                        color: AppPalette.textSecondary,
                        fontSize: 12,
                        height: 1.45,
                      ),
                    ),
                  ),
                if (detail.content.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    detail.content,
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppPalette.textPrimary,
                      height: 1.5,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                if (!_panTransferAllowed &&
                    detail.playGroups.any(
                      (g) => CatpawService.isNetDiskPlay(
                        flag: g.from,
                        id: g.episodes.isEmpty ? '' : g.episodes.first.id,
                        siteName: site.name,
                      ),
                    ))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      '网盘线路默认拦截：播放会转存到你的网盘（部分源还会自动清理），点集数时会先让你确认。',
                      style: TextStyle(
                        color: AppPalette.warningText,
                        fontSize: 12,
                        height: 1.5,
                      ),
                    ),
                  ),
                if (detail.playGroups.isEmpty)
                  Text(
                    '该条目没有可播放的线路/集数（网盘站可能需先在配置中心填 Cookie）',
                    style: TextStyle(color: AppPalette.textSecondary),
                  ),
                ...detail.playGroups.map(
                  (group) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.from,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: group.episodes
                            .map(
                              (ep) => ActionChip(
                                label: Text(ep.name),
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _play(site, detail, group, ep);
                                },
                              ),
                            )
                            .toList(),
                      ),
                      const SizedBox(height: 14),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _setPanTransferAllowed(bool v) async {
    setState(() => _panTransferAllowed = v);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_panAllowedKey, v);
  }

  /// Net-disk lines transfer （转存） into the user's own drive inside
  /// the source bundle; some sources also auto-clean transferred
  /// files afterwards. There is no protocol switch to disable that,
  /// so default is: do not play them at all. Returns true only when
  /// the user explicitly opts in (once, or remembered).
  Future<bool> _confirmPanTransfer(String flag) async {
    if (_panTransferAllowed) return true;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('网盘线路会转存到你的网盘'),
        content: Text(
          '「$flag」是网盘线路。猫爪源播放网盘文件的方式，是先把分享文件'
          '转存到你自己的网盘再播放：会占用你的网盘空间（空间不足会直接'
          '报「剩余空间不足，无法转存」），部分源还会自动清理/删除转存的'
          '文件。源协议没有「不转存」的开关，App 无法替你关掉。\n\n'
          '默认已拦截，不会静默转存或删文件。确定要播吗？',
          style: const TextStyle(height: 1.55),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'cancel'),
            child: const Text('不播了'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'once'),
            child: const Text('仅本次播放'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'always'),
            child: const Text('允许并记住'),
          ),
        ],
      ),
    );
    if (choice == 'always') {
      await _setPanTransferAllowed(true);
      return true;
    }
    return choice == 'once';
  }

  Future<void> _showPanGuardDialog() async {
    final v = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('网盘转存保护'),
        content: Text(
          _panTransferAllowed
              ? '当前：已允许网盘线路播放。播放时会转存到你的网盘，'
                    '部分源会自动清理转存文件。关掉后网盘线路默认拦截，'
                    '每次播放前都要你确认。'
              : '当前：保护开启。网盘线路（夸克/阿里/UC/115 等）默认'
                    '不播放、不转存、不删文件；点播放时会先弹确认，'
                    '你同意才播。',
          style: const TextStyle(height: 1.55),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, !_panTransferAllowed),
            child: Text(_panTransferAllowed ? '开启保护（默认拦截）' : '允许网盘播放'),
          ),
        ],
      ),
    );
    if (v != null) await _setPanTransferAllowed(v);
  }

  Future<void> _play(
    CatpawSite site,
    CatpawVod vod,
    CatpawPlayGroup group,
    CatpawEpisode episode,
  ) async {
    String? preferredOptionName;
    Future<EpisodePlayTarget?> resolveEp(CatpawEpisode ep) async {
      final t = await _resolveEpisode(
        site,
        vod,
        group,
        ep,
        preferredOptionName: preferredOptionName,
      );
      if (t != null) preferredOptionName = t.stream.name;
      return t;
    }

    final target = await resolveEp(episode);
    if (target == null || !mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VideoPlayerScreen(
          state: state,
          title: target.title,
          stream: target.stream,
          availableStreams: target.availableStreams,
          httpHeaders: target.httpHeaders,
          seriesKey: 'catpaw:${vod.name}',
          episodeSwitcher: EpisodeSwitcher(
            labels: group.episodes.map((e) => e.name).toList(),
            currentIndex: group.episodes.indexOf(episode),
            resolve: (i) => resolveEp(group.episodes[i]),
          ),
        ),
      ),
    );
  }

  Future<EpisodePlayTarget?> _resolveEpisode(
    CatpawSite site,
    CatpawVod vod,
    CatpawPlayGroup group,
    CatpawEpisode episode, {
    String? preferredOptionName,
  }) async {
    if (CatpawService.isNetDiskPlay(
          flag: group.from,
          id: episode.id,
          siteName: site.name,
        ) &&
        !await _confirmPanTransfer(group.from)) {
      return null;
    }
    if (!mounted) return null;
    CatpawPlayResult result;
    try {
      result = await _withProgress(
        () => _service.play(site, flag: group.from, id: episode.id),
      );
    } catch (e) {
      _toastMsg('播放解析失败：$e');
      return null;
    }
    if (!mounted) return null;
    if (result.toast != null) _toastMsg(result.toast!);
    final playable = result.options.where((o) => o.isHttp).toList();
    if (playable.isEmpty) {
      if (result.options.any((o) => o.isPush)) {
        _toastMsg('该集返回的是推送链接（push://），请从详情重新进入或换一条线路');
      } else if (result.parse == 1) {
        _toastMsg('该线路是播放页地址（parse=1 需嗅探），iOS 版无法直接播放，请换一条线路');
      } else {
        _toastMsg('该集没有返回可播放地址（网盘站可能需先在配置中心填 Cookie）');
      }
      return null;
    }
    var chosen = playable.first;
    final preferred = playable
        .where((o) => o.name == preferredOptionName)
        .firstOrNull;
    if (preferred != null) {
      chosen = preferred;
    } else if (playable.length > 1) {
      final picked = await showModalBottomSheet<CatpawPlayOption>(
        context: context,
        backgroundColor: AppPalette.sheetBg,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 18, 20, 6),
                child: Text(
                  '选择画质',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              ...playable.map(
                (o) => ListTile(
                  title: Text(o.name),
                  subtitle: Text(
                    o.isHls ? 'HLS' : '直链',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppPalette.textSecondary,
                    ),
                  ),
                  onTap: () => Navigator.pop(ctx, o),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
      if (picked == null || !mounted) return null;
      chosen = picked;
    }
    state.recordHistory(
      HistoryItem(
        id: 'catpaw_${site.key}_${vod.id.hashCode.abs()}',
        section: AppSection.movies,
        title: vod.name,
        subtitle: '${group.from} · ${episode.name}',
        progress: 0,
        paletteStart: 0xFF1E293B,
        paletteEnd: 0xFF0F172A,
        updatedAt: DateTime.now(),
      ),
    );
    return EpisodePlayTarget(
      title: '${vod.name} · ${episode.name}',
      stream: StremioStream(
        id: 'catpaw_${chosen.url.hashCode.abs()}',
        addonName: 'CatPawOpen · ${site.name}',
        name: chosen.name == '播放' ? group.from : chosen.name,
        title: episode.name,
        quality: chosen.name == '播放'
            ? (chosen.isHls ? 'HLS' : '直链')
            : chosen.name,
        codec: '',
        sizeLabel: '',
        url: chosen.url,
        isDirect: true,
      ),
      httpHeaders: result.headers,
    );
  }

  Future<void> _openConfigCenter() async {
    final opened = await openCatpawConfigCenter(context, state);
    if (!opened || !mounted) return;
    // Cookies may have changed: re-init and reload the current site.
    if (_site == null) {
      await _boot();
    } else {
      await _refresh();
    }
  }

  /// Site switcher: tap the current site name (no resident chips).
  void _showSitePicker() {
    var query = '';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppPalette.sheetBg,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setLocal) {
          final sites = _sites
              .where((s) => query.isEmpty || s.name.contains(query))
              .toList();
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.78,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 18, 20, 6),
                    child: Text(
                      '切换站点',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                    child: TextField(
                      decoration: const InputDecoration(
                        hintText: '筛选站点',
                        prefixIcon: Icon(Icons.search_rounded, size: 20),
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (v) => setLocal(() => query = v.trim()),
                    ),
                  ),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: sites.length,
                      itemBuilder: (_, i) {
                        final site = sites[i];
                        final selected = _site?.key == site.key;
                        return ListTile(
                          dense: true,
                          leading: Icon(
                            selected
                                ? Icons.check_circle_rounded
                                : Icons.circle_outlined,
                            color: selected
                                ? AppPalette.netflixRed
                                : AppPalette.textSecondary,
                          ),
                          title: Text(
                            site.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: site.isIndex
                              ? const Text('发现页 · 点条目聚合搜索')
                              : null,
                          onTap: () {
                            Navigator.pop(sheetCtx);
                            if (!selected) _selectSite(site);
                          },
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Source switcher: selecting another source while Node runs is
  /// saved but only takes effect after an app restart.
  void _showSourcePicker() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppPalette.sheetBg,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: Text(
                '切换猫爪源',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                '内嵌 Node 只能启动一次：切换到其他源会保存选择，完全退出并重启 App 后生效。',
                style: TextStyle(
                  color: AppPalette.textSecondary,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final s in state.catpawSources)
                    ListTile(
                      leading: Icon(
                        state.activeCatpawSourceId == s.id
                            ? Icons.check_circle_rounded
                            : Icons.circle_outlined,
                        color: state.activeCatpawSourceId == s.id
                            ? AppPalette.netflixRed
                            : AppPalette.textSecondary,
                      ),
                      title: Text(s.name, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        [
                          if (_service.isRunning(s.id))
                            '正在运行（127.0.0.1:${_service.port}）',
                          if (state.activeCatpawSourceId == s.id &&
                              _service.needsRestartFor(s))
                            '重启 App 后生效',
                          s.md5Url,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: IconButton(
                        tooltip: '删除该源',
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: () {
                          Navigator.pop(sheetCtx);
                          showCatpawDeleteDialog(context, state, s);
                        },
                      ),
                      onTap: () {
                        Navigator.pop(sheetCtx);
                        if (state.activeCatpawSourceId != s.id) {
                          setCatpawActiveWithNotice(context, state, s);
                        }
                      },
                    ),
                  ListTile(
                    leading: const Icon(Icons.add_rounded),
                    title: const Text('导入猫爪源'),
                    onTap: () {
                      Navigator.pop(sheetCtx);
                      showCatpawImportDialog(context, state);
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// Clean header (v1.3.0 fix): site name (tap to switch site)
  /// plus one overflow menu. Source address, pan-guard toggle,
  /// config centre, refresh, import and source switching all live
  /// in the menu -- no resident icon row. Search opens from the
  /// 搜索 category card.
  Widget _header() {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        MediaQuery.paddingOf(context).top +
            (isWideShell(context) ? 62 : 2),
        6,
        0,
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: _sites.isEmpty ? null : _showSitePicker,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        _site?.name ?? '猫爪源',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppPalette.textSecondary,
                        ),
                      ),
                    ),
                    if (_sites.isNotEmpty)
                      Icon(
                        Icons.arrow_drop_down_rounded,
                        size: 16,
                        color: AppPalette.textSecondary,
                      ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: '更多',
            visualDensity: VisualDensity.compact,
            onPressed: _showHeaderMenu,
            icon: Icon(
              Icons.more_horiz_rounded,
              size: 20,
              color: AppPalette.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  void _showHeaderMenu() {
    final source = _source ?? state.activeCatpawSource;
    final running = source != null && _service.isRunning(source.id);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppPalette.sheetBg,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                _panTransferAllowed
                    ? Icons.shield_outlined
                    : Icons.shield_rounded,
                color: _panTransferAllowed ? null : AppPalette.netflixRed,
              ),
              title: const Text('网盘转存保护'),
              subtitle: Text(
                _panTransferAllowed ? '已允许网盘播放（不拦截）' : '开启中：网盘线路先确认再播',
              ),
              onTap: () {
                Navigator.pop(sheetCtx);
                _showPanGuardDialog();
              },
            ),
            ListTile(
              leading: const Icon(Icons.settings_rounded),
              title: const Text('配置中心（网盘 Cookie）'),
              enabled: state.catpawSources.isNotEmpty,
              onTap: () {
                Navigator.pop(sheetCtx);
                _openConfigCenter();
              },
            ),
            ListTile(
              leading: const Icon(Icons.refresh_rounded),
              title: const Text('刷新站点（重新初始化）'),
              enabled: !_starting && !_loading,
              onTap: () {
                Navigator.pop(sheetCtx);
                _refresh();
              },
            ),
            ListTile(
              leading: const Icon(Icons.swap_horiz_rounded),
              title: const Text('切换猫爪源'),
              subtitle: Text(
                source == null
                    ? '未导入源'
                    : '${source.name} · ${source.md5Url}'
                          '${running ? ' · 127.0.0.1:${_service.port}' : ''}'
                          '${_restartMessage != null ? ' · 重启后生效' : ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              enabled: state.catpawSources.isNotEmpty,
              onTap: () {
                Navigator.pop(sheetCtx);
                _showSourcePicker();
              },
            ),
            ListTile(
              leading: const Icon(Icons.add_rounded),
              title: const Text('导入猫爪源'),
              onTap: () {
                Navigator.pop(sheetCtx);
                showCatpawImportDialog(context, state);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _centerMessage({
    required IconData icon,
    required String text,
    List<Widget> actions = const [],
    bool spinner = false,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (spinner)
              const CircularProgressIndicator()
            else
              Icon(icon, size: 52, color: AppPalette.textSecondary),
            const SizedBox(height: 14),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(color: AppPalette.textSecondary, height: 1.6),
            ),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: actions,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _content() {
    if (state.catpawSources.isEmpty) {
      return _centerMessage(
        icon: Icons.pets_rounded,
        text:
            '还没有猫爪源。点下方按钮，或左滑抽屉进「插件中心」猫爪源页签，粘贴 index.js.md5 地址导入；'
            '脚本会下载到本机校验 MD5 后由内嵌 Node 运行。\n'
            '网盘类站点启动后在「配置中心」填 Cookie。',
        actions: [
          FilledButton(
            onPressed: () => showCatpawImportDialog(context, state),
            child: const Text('导入猫爪源'),
          ),
        ],
      );
    }
    if (_restartMessage != null) {
      final runningId = _service.runningSourceId;
      final runningSource = state.catpawSources
          .where((s) => s.id == runningId)
          .firstOrNull;
      return _centerMessage(
        icon: Icons.restart_alt_rounded,
        text: _restartMessage!,
        actions: [
          if (runningSource != null)
            FilledButton(
              onPressed: () =>
                  state.setActiveCatpawSource(runningSource.id),
              child: Text('继续使用正在运行的「${runningSource.name}」'),
            ),
          OutlinedButton(
            onPressed: _showSourcePicker,
            child: const Text('切换源'),
          ),
        ],
      );
    }
    if (_starting) {
      return _centerMessage(
        icon: Icons.pets_rounded,
        spinner: true,
        text:
            '正在启动猫爪服务…\n首次启动需校验源脚本并拉起内嵌 Node，'
            '可能需要几十秒，请稍候。',
      );
    }
    if (_sites.isEmpty) {
      return _centerMessage(
        icon: Icons.pets_rounded,
        text: _error ?? '猫爪服务还没有可用站点。',
        actions: [
          FilledButton(onPressed: _boot, child: const Text('重试启动')),
          OutlinedButton(
            onPressed: _openConfigCenter,
            child: const Text('打开配置中心'),
          ),
        ],
      );
    }
    final filterGroups = _categoryId == null || _searchMode
        ? const <CatpawFilterGroup>[]
        : _filtersByCategory[_categoryId] ?? const <CatpawFilterGroup>[];
    final selected = _categoryId == null
        ? const <String, String>{}
        : _selectedFilters[_categoryId] ?? const <String, String>{};
    return Column(
      children: [
        if (_searchExpanded) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  focusNode: _searchFocus,
                  decoration: InputDecoration(
                    hintText: _aggregateSearch ? '聚合搜索' : '在当前站内搜索',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: _searchMode
                        ? IconButton(
                            tooltip: '返回列表',
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: _exitSearch,
                          )
                        : null,
                  ),
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _search(),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: () => _search(), child: const Text('搜索')),
            ],
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: const Text('当前站'),
                  selected: !_aggregateSearch,
                  onSelected: (_) =>
                      setState(() => _aggregateSearch = false),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: const Text('聚合搜索'),
                  selected: _aggregateSearch,
                  onSelected: (_) => setState(() => _aggregateSearch = true),
                ),
              ),
              if (_searchMode)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _aggregateSearch
                        ? '聚合结果 · ${_vods.length} 条'
                        : '「$_searchQuery」· 第 $_page/$_pageCount 页',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppPalette.textSecondary,
                    ),
                  ),
                ),
            ],
          ),
        ),
        ],
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CinemaCategoryRail(
            items: [
              CinemaCategory(
                label: '搜索',
                selected: _searchMode,
                imageUrl: cinemaRailPic([for (final v in _vods) v.pic], 0),
                onTap: () {
                  setState(() => _searchExpanded = true);
                  WidgetsBinding.instance.addPostFrameCallback(
                    (_) => _searchFocus.requestFocus(),
                  );
                },
              ),
              if (_homeVods.isNotEmpty)
                CinemaCategory(
                  label: '推荐',
                  selected: !_searchMode && _categoryId == null,
                  imageUrl: cinemaRailPic([for (final v in _homeVods) v.pic], 1),
                  onTap: () => setState(() {
                    _gen++;
                    _searchMode = false;
                    _categoryId = null;
                    _vods = _homeVods;
                    _page = 1;
                    _pageCount = 1;
                    _error = null;
                  }),
                ),
              for (var ci = 0; ci < _categories.length; ci++)
                CinemaCategory(
                  label: cinemaCleanLabel(_categories[ci].name),
                  selected: !_searchMode && _categoryId == _categories[ci].id,
                  imageUrl: cinemaRailPic(
                    [
                      for (final v in _homeVods) v.pic,
                      for (final v in _vods) v.pic,
                    ],
                    ci + 2,
                  ),
                  onTap: () => _loadCategory(_categories[ci].id),
                ),
            ],
          ),
        ),
        if (_vods.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Row(
              children: [
                Expanded(
                  child: CinemaSectionHeader(
                    title: cinemaCleanLabel(
                      _searchMode
                          ? (_aggregateSearch ? '聚合搜索' : '搜索结果')
                          : _categoryId == null
                              ? '推荐'
                              : _categories
                                      .where((c) => c.id == _categoryId)
                                      .firstOrNull
                                      ?.name ??
                                  '推荐',
                    ),
                    countLabel: '${_vods.length} 部',
                  ),
                ),
                if (filterGroups.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(right: 16, bottom: 12),
                    child: _filterButton(filterGroups, selected),
                  ),
              ],
            ),
          ),
        if (_loading && _vods.isNotEmpty)
          const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: _loading && _vods.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _error != null && _vods.isEmpty
              ? _centerMessage(
                  icon: Icons.error_outline_rounded,
                  text: _error!,
                  actions: [
                    OutlinedButton(
                      onPressed: _refresh,
                      child: const Text('重试'),
                    ),
                    OutlinedButton(
                      onPressed: _openConfigCenter,
                      child: const Text('打开配置中心'),
                    ),
                  ],
                )
              : _vods.isEmpty
              ? _centerMessage(
                  icon: Icons.movie_outlined,
                  text: '暂无内容，换个分类、筛选或搜索试试。',
                )
              : NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (_searchExpanded &&
                        n is ScrollUpdateNotification &&
                        (n.scrollDelta ?? 0) > 4) {
                      setState(() => _searchExpanded = false);
                    }
                    return false;
                  },
                  child: CustomScrollView(
                    slivers: cinemaWallSlivers(
                      context: context,
                      itemCount: _vods.length,
                      bottomInset: shellBottomContentInset(context, state),
                      footer: _page >= _pageCount
                          ? null
                          : Center(
                              child: _loadingMore
                                  ? const CircularProgressIndicator()
                                  : OutlinedButton(
                                      onPressed: _loadMore,
                                      child: const Text('加载更多'),
                                    ),
                            ),
                      builder: (i, large) {
                        final vod = _vods[i];
                        final tag = 'catpaw-$i-${vod.id}';
                        return FadeSlideIn(
                          index: i,
                          child: OverlayPosterCard(
                            title: vod.name,
                            subtitle: [vod.remarks, vod.year]
                                .where((e) => e.isNotEmpty)
                                .join(' · '),
                            imageUrl: vod.pic,
                            badgeLabel: _searchMode && _aggregateSearch
                                ? vod.siteName
                                : null,
                            heroTag: tag,
                            large: large,
                            onTap: () => _openVod(vod, heroTag: tag),
                          ),
                        );
                      },
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final body = Column(
          children: [
            _header(),
            Expanded(child: _content()),
          ],
        );
        if (widget.embedded) return body;
        return Scaffold(
          appBar: AppBar(title: const Text('CatPawOpen 猫爪源')),
          body: body,
        );
      },
    );
  }
}

extension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
