import 'package:material_ui/material_ui.dart';

import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/services/tvbox_service.dart';
import 'video_player_screen.dart';

class TvboxScreen extends StatefulWidget {
  const TvboxScreen({super.key, required this.state});
  final AppState state;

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

  AppState get state => widget.state;
  TvboxConfig? get _config => state.activeTvboxConfig;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initSite());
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
      final warehouses = input.startsWith('{')
          ? TvboxService.warehouseUrls(input)
          : const <({String name, String url})>[];
      if (warehouses.isNotEmpty) {
        if (!mounted) return;
        final picked = await showDialog<({String name, String url})>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: const Text('选择仓库'),
            children: warehouses
                .map((w) => SimpleDialogOption(
                      onPressed: () => Navigator.pop(ctx, w),
                      child: Text(w.name),
                    ))
                .toList(),
          ),
        );
        if (picked == null) {
          setState(() => _loading = false);
          return;
        }
        final config = await state.tvboxService
            .fetchConfig(picked.url, name: picked.name);
        state.addTvboxConfig(config);
      } else if (input.startsWith('{')) {
        state.addTvboxConfig(state.tvboxService.parseConfig(input));
      } else {
        // URL: could be a warehouse list or a config.
        final config = await state.tvboxService.fetchConfig(input);
        state.addTvboxConfig(config);
      }
      if (!mounted) return;
      final config = _config!;
      _toast(
        '已导入：${config.sites.length} 个站点（采集站 ${config.supportedSites}，'
        '爬虫站 iOS 不支持 ${config.sites.length - config.supportedSites}），'
        '解析 ${config.parses.length}，直播 ${config.lives.length}',
      );
      _initSite();
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _toast('导入失败：$e');
    }
  }

  Future<void> _importLives() async {
    final config = _config;
    if (config == null || config.lives.isEmpty) return;
    var total = 0;
    for (final live in config.lives) {
      try {
        final channels = await state.tvboxService.fetchLiveChannels(live);
        if (channels.isEmpty) continue;
        state.addIptvSource(
          IptvPlaylistSource(
            id: 'tvbox_live_${live.url.hashCode.abs()}',
            name: live.name.isEmpty ? 'TVBox 直播' : live.name,
            url: live.url,
            channelCount: channels.length,
          ),
          channels,
        );
        total += channels.length;
      } catch (e) {
        _toast('直播「${live.name}」导入失败：$e');
      }
    }
    if (mounted && total > 0) {
      _toast('已导入 $total 个直播频道到 IPTV 板块');
    }
  }

  Future<void> _openVod(TvboxVod vod) async {
    final config = _config;
    final site = config?.sites.where((s) => s.key == vod.siteKey).firstOrNull;
    var full = vod;
    if (full.playGroups.isEmpty && site != null) {
      try {
        full = await state.tvboxService.detail(site, vod.id) ?? vod;
      } catch (e) {
        _toast('详情加载失败：$e');
        return;
      }
    }
    if (!mounted) return;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  full.name,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  [full.siteName, full.typeName, full.year, full.area, full.remarks]
                      .where((e) => e.isNotEmpty)
                      .join(' · '),
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
                if (full.content.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    full.content,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, height: 1.5),
                  ),
                ],
                const SizedBox(height: 14),
                if (full.playGroups.isEmpty)
                  const Text('该条目没有播放地址', style: TextStyle(color: Colors.white60)),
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
    var url = episode.url;
    if (!episode.isDirect) {
      // Play-page address: try type 1 JSON parses (flags hit or any).
      final config = _config;
      final parses = (config?.parses ?? const <TvboxParse>[])
          .where((p) => p.supported)
          .toList();
      if (parses.isEmpty) {
        _toast('该线路是播放页地址，需要 type 1 JSON 解析；当前配置无可用解析（type 0 嗅探 iOS 不支持）');
        return;
      }
      _toast('正在解析播放地址…');
      String? resolved;
      for (final parse in parses) {
        try {
          resolved = await state.tvboxService.resolveParse(parse, url);
          break;
        } catch (_) {}
      }
      if (resolved == null) {
        _toast('解析失败，请换一条线路或站点');
        return;
      }
      url = resolved;
    }
    if (!mounted) return;
    state.recordHistory(
      HistoryItem(
        id: 'tvbox_${vod.siteKey}_${vod.id}',
        section: AppSection.movies,
        title: vod.name,
        subtitle: '${group.from} · ${episode.name}',
        progress: 0,
        paletteStart: 0xFF1E293B,
        paletteEnd: 0xFF0F172A,
        updatedAt: DateTime.now(),
      ),
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VideoPlayerScreen(
          state: state,
          title: '${vod.name} · ${episode.name}',
          stream: StremioStream(
            id: 'tvbox_${url.hashCode.abs()}',
            addonName: 'TVBox · ${vod.siteName}',
            name: group.from,
            title: episode.name,
            quality: url.contains('.m3u8') ? 'HLS' : '直链',
            codec: '',
            sizeLabel: '',
            url: url,
            isDirect: true,
          ),
          availableStreams: const [],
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
          body: config == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.live_tv_rounded, size: 52, color: Colors.white38),
                        const SizedBox(height: 14),
                        const Text(
                          '还没有 TVBox 配置。点右上角 + 粘贴配置 URL 或 JSON 导入。\n'
                          '支持采集站（type 0/1/4）、JSON 解析与直播源；'
                          '爬虫站（type 3，jar/js）在 iOS 上跑不了，会明确标注不支持。',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white60, height: 1.6),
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
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                      child: Row(
                        children: [
                          Expanded(
                            child: DropdownButton<String>(
                              isExpanded: true,
                              value: config.id,
                              items: state.tvboxConfigs
                                  .map((c) => DropdownMenuItem(
                                        value: c.id,
                                        child: Text(
                                          '${c.name}（采集 ${c.supportedSites}/${c.sites.length}）',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ))
                                  .toList(),
                              onChanged: (id) {
                                if (id == null) return;
                                state.setActiveTvboxConfig(id);
                                _initSite();
                              },
                            ),
                          ),
                          if (config.lives.isNotEmpty)
                            IconButton(
                              tooltip: '导入直播源到 IPTV',
                              onPressed: _importLives,
                              icon: const Icon(Icons.live_tv_rounded),
                            ),
                          IconButton(
                            tooltip: '删除此配置',
                            onPressed: () async {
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
                            icon: const Icon(Icons.delete_outline_rounded),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _searchCtrl,
                              decoration: const InputDecoration(
                                hintText: '聚合搜索（所有可搜索采集站）',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              onSubmitted: (_) => _search(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(onPressed: _search, child: const Text('搜索')),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: 46,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        children: config.sites
                            .map((site) => Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    label: Text(site.supported
                                        ? site.name
                                        : '${site.name}（iOS 不支持）'),
                                    selected: _site?.key == site.key,
                                    onSelected: site.supported
                                        ? (_) => _selectSite(site)
                                        : (_) => _toast(
                                              '「${site.name}」是 type ${site.type} 爬虫站（jar/js），iOS 无法运行，已跳过',
                                            ),
                                  ),
                                ))
                            .toList(),
                      ),
                    ),
                    if (_categories.isNotEmpty)
                      SizedBox(
                        height: 42,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: const Text('全部'),
                                selected: _categoryId == null,
                                onSelected: (_) => _loadCategory(null),
                              ),
                            ),
                            ..._categories.map(
                              (cat) => Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: Text(cat.name),
                                  selected: _categoryId == cat.id,
                                  onSelected: (_) => _loadCategory(cat.id),
                                ),
                              ),
                            ),
                          ],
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
                                      style: const TextStyle(color: Colors.white60, height: 1.6),
                                    ),
                                  ),
                                )
                              : _vods.isEmpty
                                  ? const Center(
                                      child: Text(
                                        '暂无内容，换个站点或搜索试试',
                                        style: TextStyle(color: Colors.white60),
                                      ),
                                    )
                                  : GridView.builder(
                                      padding: const EdgeInsets.all(14),
                                      gridDelegate:
                                          const SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount: 3,
                                        mainAxisSpacing: 12,
                                        crossAxisSpacing: 12,
                                        childAspectRatio: 0.58,
                                      ),
                                      itemCount: _vods.length,
                                      itemBuilder: (context, i) {
                                        final vod = _vods[i];
                                        return InkWell(
                                          onTap: () => _openVod(vod),
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Expanded(
                                                child: ClipRRect(
                                                  borderRadius: BorderRadius.circular(10),
                                                  child: vod.pic.startsWith('http')
                                                      ? Image.network(
                                                          vod.pic,
                                                          fit: BoxFit.cover,
                                                          width: double.infinity,
                                                          errorBuilder: (_, _, _) =>
                                                              Container(color: Colors.white10),
                                                        )
                                                      : Container(
                                                          color: Colors.white10,
                                                          child: const Center(
                                                            child: Icon(Icons.movie_rounded),
                                                          ),
                                                        ),
                                                ),
                                              ),
                                              const SizedBox(height: 6),
                                              Text(
                                                vod.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              Text(
                                                [vod.siteName, vod.remarks]
                                                    .where((e) => e.isNotEmpty)
                                                    .join(' · '),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  color: Colors.white54,
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                    ),
                  ],
                ),
        );
      },
    );
  }
}

extension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
