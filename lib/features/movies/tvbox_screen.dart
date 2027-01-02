import 'package:material_ui/material_ui.dart';

import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/services/tvbox_service.dart';
import '../../core/theme/app_themes.dart';
import '../../widgets/cinema_wall.dart';
import '../../widgets/shared_widgets.dart';
import 'tvbox_actions.dart';
import 'episode_switcher.dart';
import 'video_player_screen.dart';

class TvboxScreen extends StatefulWidget {
  const TvboxScreen({super.key, required this.state, this.embedded = false});
  final AppState state;
  final bool embedded;

  @override
  State<TvboxScreen> createState() => _TvboxScreenState();
}

class _TvboxScreenState extends State<TvboxScreen> {
  TvboxSite? _site;
  List<TvboxCategory> _categories = [];
  String? _categoryId;
  List<TvboxVod> _vods = [];
  bool _loading = false;
  String? _error;
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  bool _searchExpanded = false;

  AppState get state => widget.state;
  TvboxConfig? get _config => state.activeTvboxConfig;

  String? _configId;

  @override
  void initState() {
    super.initState();
    _configId = state.activeTvboxConfigId;
    state.addListener(_onStateChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _initSite());
  }

  @override
  void dispose() {
    state.removeListener(_onStateChanged);
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// Config picked in the cinema source drawer (v1.3.0): reload
  /// the first supported site of the new config.
  void _onStateChanged() {
    if (!mounted) return;
    if (state.activeTvboxConfigId == _configId) return;
    _configId = state.activeTvboxConfigId;
    _initSite();
  }

  void _initSite() {
    final config = _config;
    if (config == null) return;
    final first = config.sites.where((s) => s.supported).firstOrNull;
    if (first != null) _selectSite(first);
  }

  Future<void> _selectSite(TvboxSite site) async {
    setState(() {
      _site = site;
      _categories = [];
      _categoryId = null;
      _vods = [];
      _loading = true;
      _error = null;
    });
    try {
      final cats = await state.tvboxService.categories(site);
      final vods = await state.tvboxService.listVods(site);
      if (!mounted) return;
      setState(() {
        _categories = cats;
        _vods = vods;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _loadCategory(String? id) async {
    final site = _site;
    if (site == null) return;
    setState(() {
      _categoryId = id;
      _loading = true;
      _error = null;
    });
    try {
      final vods = await state.tvboxService.listVods(site, typeId: id);
      if (!mounted) return;
      setState(() {
        _vods = vods;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  Future<void> _search() async {
    final q = _searchCtrl.text.trim();
    final config = _config;
    if (q.isEmpty || config == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await state.tvboxService.searchAll(config.sites, q);
    if (!mounted) return;
    setState(() {
      _vods = result.vods;
      _loading = false;
      _error = result.vods.isEmpty
          ? '没有搜到「$q」${result.errors.isEmpty ? '' : '；部分站点失败：${result.errors.take(2).join('；')}'}'
          : null;
    });
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 5)),
    );
  }

  Future<void> _addConfigDialog() async {
    final ctrl = TextEditingController();
    final input = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('添加 TVBox 配置'),
        content: TextField(
          controller: ctrl,
          maxLines: 6,
          decoration: const InputDecoration(
            hintText: '粘贴 TVBox 配置 URL，或整段配置 JSON',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    if (input == null || input.isEmpty || !mounted) return;
    await _importConfig(input);
  }

  Future<void> _importConfig(String input) async {
    setState(() => _loading = true);
    try {
      final config = await importTvboxConfigInput(
        context: context,
        state: state,
        input: input,
      );
      if (!mounted) return;
      if (config == null) {
        setState(() => _loading = false);
        return;
      }
      _toast(tvboxImportSummary(config));
      _initSite();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _toast('导入失败：${TvboxService.readableError(e)}');
    }
  }

  Future<void> _importLives() async {
    final config = _config;
    if (config == null || config.lives.isEmpty) return;
    final total = await importTvboxLivesToIptv(
      state: state,
      config: config,
      onError: _toast,
    );
    if (mounted && total > 0) {
      _toast('已导入 $total 个直播频道到 IPTV 板块');
    }
  }

  Future<void> _openVod(TvboxVod vod, {String? heroTag}) async {
    final config = _config;
    final site = config?.sites.where((s) => s.key == vod.siteKey).firstOrNull;
    var full = vod;
    if (full.playGroups.isEmpty && site != null) {
      try {
        final detail = await state.tvboxService.detail(site, vod.id);
        if (detail != null) {
          // drpy 二级:'*' rules return placeholder name/pic; keep the
          // list item's real title and cover in that case.
          full = TvboxVod(
            id: vod.id,
            name: detail.name.isEmpty || detail.name == '片名'
                ? vod.name
                : detail.name,
            pic: detail.pic.isEmpty ? vod.pic : detail.pic,
            remarks: detail.remarks,
            year: detail.year,
            area: detail.area,
            actor: detail.actor,
            director: detail.director,
            content: detail.content,
            typeName: detail.typeName,
            siteKey: vod.siteKey,
            siteName: vod.siteName,
            playGroups: detail.playGroups,
          );
        }
      } catch (e) {
        _toast('详情加载失败：$e');
        return;
      }
    }
    if (!mounted) return;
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
                  title: full.name,
                  subtitle: [full.typeName, full.year, full.area, full.remarks]
                      .where((e) => e.isNotEmpty)
                      .join(' · '),
                  imageUrl: full.pic,
                  badges: [
                    if (full.siteName.isNotEmpty)
                      (full.siteName, AppPalette.netflixRed, true),
                  ],
                  onClose: () => Navigator.pop(ctx),
                  heroTag: heroTag,
                ),
                if (full.content.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    full.content,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: AppPalette.textPrimary, height: 1.5),
                  ),
                ],
                const SizedBox(height: 14),
                if (full.playGroups.isEmpty)
                  Text('该条目没有播放地址', style: TextStyle(color: AppPalette.textSecondary)),
                ...full.playGroups.map(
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
                            .map((ep) => ActionChip(
                                  label: Text(ep.name),
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    _playEpisode(full, group, ep);
                                  },
                                ))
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

  Future<void> _playEpisode(
    TvboxVod vod,
    TvboxPlayGroup group,
    TvboxEpisode episode,
  ) async {
    final target = await _resolveEpisode(vod, group, episode);
    if (target == null || !mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VideoPlayerScreen(
          state: state,
          title: target.title,
          stream: target.stream,
          availableStreams: target.availableStreams,
          httpHeaders: target.httpHeaders,
          seriesKey: 'tvbox:${vod.name}',
          episodeSwitcher: EpisodeSwitcher(
            labels: group.episodes.map((e) => e.name).toList(),
            currentIndex: group.episodes.indexOf(episode),
            resolve: (i) => _resolveEpisode(vod, group, group.episodes[i]),
          ),
        ),
      ),
    );
  }

  Future<EpisodePlayTarget?> _resolveEpisode(
    TvboxVod vod,
    TvboxPlayGroup group,
    TvboxEpisode episode,
  ) async {
    var url = episode.url;
    var playGroup = group;
    var playHeaders = const <String, String>{
      'User-Agent':
          'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) '
          'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 '
          'Mobile/15E148 Safari/604.1',
    };
    // JS spider: run the rule's lazy/play first. parse=0 or a direct
    // stream URL plays immediately; parse=1 falls through to the
    // type 1 JSON parse path below (no WebView sniffer on iOS).
    final jsSite = _config?.sites
        .where((s) => s.key == vod.siteKey && s.isJsSpider)
        .firstOrNull;
    if (jsSite != null) {
      try {
        final resolved = await state.tvboxService.jsSpider.play(
          jsSite,
          group.from,
          episode.url,
        );
        if (resolved.headers.isNotEmpty) {
          playHeaders = {...playHeaders, ...resolved.headers};
        }
        if (resolved.isDirect) {
          url = resolved.url;
        } else if (resolved.jx == 1 || resolved.parse == 1) {
          url = resolved.url;
        }
      } catch (e) {
        _toast('JS 规则解析失败：$e');
        return null;
      }
    }
    if (!episode.isDirect) {
      // Many CMS sites list a share/play-page line first and the direct
      // m3u8 line second (e.g. liangzi + lzm3u8). Prefer the same
      // episode on a direct line over JSON parses.
      for (final other in vod.playGroups) {
        final match = other.episodes
            .where((e) => e.name == episode.name && e.isDirect)
            .firstOrNull;
        if (match != null) {
          url = match.url;
          playGroup = other;
          _toast('已自动切换到直链线路「${other.from}」');
          break;
        }
      }
    }
    if (!url.startsWith('http') ||
        !(url.contains('.m3u8') ||
            url.contains('.mp4') ||
            url.contains('.flv'))) {
      // Play-page address: try type 1 JSON parses (flags hit or any).
      final config = _config;
      final parses = (config?.parses ?? const <TvboxParse>[])
          .where((p) => p.supported)
          .toList();
      if (parses.isEmpty) {
        _toast('该线路是播放页地址（parse=1 需嗅探），需要 type 1 JSON 解析；当前配置无可用解析（iOS 无 WebView 嗅探）');
        return null;
      }
      String? resolved;
      for (final parse in parses) {
        try {
          resolved = await state.tvboxService.resolveParse(parse, url);
          break;
        } catch (_) {}
      }
      if (resolved == null) {
        _toast('解析失败，请换一条线路或站点');
        return null;
      }
      url = resolved;
    }
    if (!mounted) return null;
    state.recordHistory(
      HistoryItem(
        id: 'tvbox_${vod.siteKey}_${vod.id}',
        section: AppSection.movies,
        title: vod.name,
        subtitle: '${playGroup.from} · ${episode.name}',
        progress: 0,
        paletteStart: 0xFF1E293B,
        paletteEnd: 0xFF0F172A,
        updatedAt: DateTime.now(),
      ),
    );
    return EpisodePlayTarget(
      title: '${vod.name} · ${episode.name}',
      stream: StremioStream(
        id: 'tvbox_${url.hashCode.abs()}',
        addonName: 'TVBox · ${vod.siteName}',
        name: playGroup.from,
        title: episode.name,
        quality: url.contains('.m3u8') ? 'HLS' : '直链',
        codec: '',
        sizeLabel: '',
        url: url,
        isDirect: true,
      ),
      httpHeaders: playHeaders,
    );
  }

  /// Site/config switcher (v1.1.3+20): no resident site chips row;
  /// tap the current site name to open this list.
  void _showSitePicker(TvboxConfig config) {
    var query = '';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppPalette.sheetBg,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setLocal) {
          final sites = config.sites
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
                  if (state.tvboxConfigs.length > 1) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 2),
                      child: Text(
                        '配置',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppPalette.textSecondary,
                        ),
                      ),
                    ),
                    for (final c in state.tvboxConfigs)
                      ListTile(
                        dense: true,
                        leading: Icon(
                          c.id == config.id
                              ? Icons.check_circle_rounded
                              : Icons.circle_outlined,
                          color: c.id == config.id
                              ? AppPalette.netflixRed
                              : AppPalette.textSecondary,
                        ),
                        title: Text(
                          '${c.name}（可用 ${c.supportedSites}/${c.sites.length}）',
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          if (c.id != config.id) {
                            state.setActiveTvboxConfig(c.id);
                            _initSite();
                          }
                        },
                      ),
                    const Divider(height: 1),
                  ],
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
                            site.isJsSpider
                                ? '${site.name}（JS）'
                                : site.supported
                                    ? site.name
                                    : '${site.name}（iOS 不支持）',
                            overflow: TextOverflow.ellipsis,
                            style: site.supported
                                ? null
                                : TextStyle(
                                    color: AppPalette.textSecondary,
                                  ),
                          ),
                          onTap: () {
                            Navigator.pop(sheetCtx);
                            if (site.supported) {
                              if (!selected) _selectSite(site);
                            } else {
                              _toast(
                                '「${site.name}」${site.supportLabel}，已跳过',
                              );
                            }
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

  /// Overflow menu (v1.3.0 fix): JS-rule refresh, live-source
  /// import, add/delete config live here, not as a resident
  /// icon row next to the site name.
  void _showHeaderMenu(TvboxConfig config) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppPalette.sheetBg,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.live_tv_rounded),
              title: Text(config.name),
              subtitle: Text(
                '可用站点 ${config.supportedSites}/${config.sites.length}',
              ),
            ),
            if (_site?.isJsSpider ?? false)
              ListTile(
                leading: const Icon(Icons.refresh_rounded),
                title: const Text('更新 JS 规则（清缓存重拉）'),
                onTap: () async {
                  Navigator.pop(sheetCtx);
                  final site = _site!;
                  await state.tvboxService.jsSpider.refreshSite(site);
                  _toast('已清 JS 规则缓存，重新加载中…');
                  _selectSite(site);
                },
              ),
            if (config.lives.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.live_tv_rounded),
                title: const Text('导入直播源到 IPTV'),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _importLives();
                },
              ),
            ListTile(
              leading: const Icon(Icons.add_rounded),
              title: const Text('添加 TVBox 配置'),
              onTap: () {
                Navigator.pop(sheetCtx);
                _addConfigDialog();
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded),
              title: const Text('删除此配置'),
              subtitle: Text(config.name),
              onTap: () async {
                Navigator.pop(sheetCtx);
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('删除 TVBox 配置'),
                    content: Text('删除「${config.name}」？重启后也不会回来。'),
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
                if (ok == true) {
                  state.removeTvboxConfig(config.id);
                  _initSite();
                }
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _siteTitle(TvboxConfig config) {
    return InkWell(
      onTap: () => _showSitePicker(config),
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                _site?.name ?? '选择站点',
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
              size: 16,
              color: AppPalette.textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final config = _config;
        final Widget body = config == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.live_tv_rounded, size: 52, color: AppPalette.textSecondary),
                        const SizedBox(height: 14),
                        Text(
                          '还没有 TVBox 配置。点下方按钮，或左滑抽屉进「插件中心」TVBox 页签，粘贴配置 URL 或 JSON 导入。\n'
                          '支持采集站（type 0/1/4）、drpy JS 站点（type 3，沙箱运行规则）、'
                          'JSON 解析与直播源；支持 CMS（type 0/1）、T4（type 4）、M3U/TXT 直播、'
                          '多仓与 Base64 加密配置；Python/JAR 站点 iOS 无运行时不支持。',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppPalette.textSecondary, height: 1.6),
                        ),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: _addConfigDialog,
                          child: const Text('添加 TVBox 配置'),
                        ),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        16,
                        MediaQuery.paddingOf(context).top +
                            (isWideShell(context) ? 62 : 2),
                        6,
                        0,
                      ),
                      child: Row(
                        children: [
                          Expanded(child: _siteTitle(config)),
                          IconButton(
                            tooltip: '更多',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _showHeaderMenu(config),
                            icon: Icon(
                              Icons.more_horiz_rounded,
                              size: 20,
                              color: AppPalette.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (config.supportedSites == 0)
                      Container(
                        margin: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.amber.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Colors.amber.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Text(
                          '这份配置没有可用站点（采集站或 drpy JS 站点），都是 Python/JAR 爬虫站，'
                          'iOS 无运行时不支持。请换一份含采集站（type 0/1/4）或 JS 站点的配置。',
                          style: TextStyle(color: AppPalette.amberText, height: 1.5),
                        ),
                      ),
                    if (_searchExpanded)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _searchCtrl,
                              focusNode: _searchFocus,
                              decoration: InputDecoration(
                                hintText: '聚合搜索',
                                border: const OutlineInputBorder(),
                                isDense: true,
                                suffixIcon: IconButton(
                                  tooltip: '收起搜索',
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                  onPressed: () =>
                                      setState(() => _searchExpanded = false),
                                ),
                              ),
                              onSubmitted: (_) => _search(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(onPressed: _search, child: const Text('搜索')),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: CinemaCategoryRail(
                        items: [
                          CinemaCategory(
                            label: '搜索',
                            selected: _searchExpanded,
                            imageUrl: cinemaRailPic(
                              [for (final v in _vods) v.pic],
                              0,
                            ),
                            onTap: () {
                              setState(() => _searchExpanded = true);
                              WidgetsBinding.instance.addPostFrameCallback(
                                (_) => _searchFocus.requestFocus(),
                              );
                            },
                          ),
                          CinemaCategory(
                            label: '全部',
                            selected: _categoryId == null,
                            imageUrl: cinemaRailPic(
                              [for (final v in _vods) v.pic],
                              1,
                            ),
                            onTap: () => _loadCategory(null),
                          ),
                          for (var ci = 0; ci < _categories.length; ci++)
                            CinemaCategory(
                              label: cinemaCleanLabel(_categories[ci].name),
                              selected: _categoryId == _categories[ci].id,
                              imageUrl: cinemaRailPic(
                                [for (final v in _vods) v.pic],
                                ci + 2,
                              ),
                              onTap: () =>
                                  _loadCategory(_categories[ci].id),
                            ),
                        ],
                      ),
                    ),
                    if (_vods.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: CinemaSectionHeader(
                          title: _categoryId == null
                              ? '全部'
                              : _categories
                                      .where((c) => c.id == _categoryId)
                                      .firstOrNull
                                      ?.name ??
                                  '全部',
                          countLabel: '${_vods.length} 部',
                        ),
                      ),
                    Expanded(
                      child: _loading
                          ? const Center(child: CircularProgressIndicator())
                          : _error != null
                              ? Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Text(
                                      _error!,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(color: AppPalette.textSecondary, height: 1.6),
                                    ),
                                  ),
                                )
                              : _vods.isEmpty
                                  ? Center(
                                      child: Text(
                                        '暂无内容，换个站点或搜索试试',
                                        style: TextStyle(color: AppPalette.textSecondary),
                                      ),
                                    )
                                  : CustomScrollView(
                                      slivers: cinemaWallSlivers(
                                        context: context,
                                        itemCount: _vods.length,
                                        bottomInset: shellBottomContentInset(
                                            context, state),
                                        builder: (i, large) {
                                          final vod = _vods[i];
                                          final tag = 'tvbox-$i-${vod.id}';
                                          return FadeSlideIn(
                                            index: i,
                                            child: OverlayPosterCard(
                                              title: vod.name,
                                              subtitle: [
                                                vod.remarks,
                                                vod.year,
                                              ]
                                                  .where((e) => e.isNotEmpty)
                                                  .join(' · '),
                                              imageUrl: vod.pic,
                                              badgeLabel: vod.siteName,
                                              heroTag: tag,
                                              large: large,
                                              onTap: () =>
                                                  _openVod(vod, heroTag: tag),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                    ),
                  ],
                );
        if (widget.embedded) return body;
        return Scaffold(
          appBar: AppBar(
            title: const Text('TVBox'),
            actions: [
              IconButton(
                tooltip: '添加 TVBox 配置',
                onPressed: _addConfigDialog,
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
          body: body,
        );
      },
    );
  }
}

extension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
