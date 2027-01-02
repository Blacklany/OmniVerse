import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/services/webox_service.dart';
import '../../core/theme/app_themes.dart';
import '../../widgets/cinema_wall.dart';
import '../../widgets/shared_widgets.dart';
import 'episode_switcher.dart';
import 'video_player_screen.dart';

/// WeBox plain-text source browser: import `.webox.js` (link / file /
/// pasted script), browse with the source's own filters, search, open
/// detail groups/episodes and play the resolved sources. Encrypted
/// `.webox.enc` scripts are rejected with an explanation.
class WeboxScreen extends StatefulWidget {
  const WeboxScreen({super.key, required this.state, this.embedded = false});
  final AppState state;
  final bool embedded;

  @override
  State<WeboxScreen> createState() => _WeboxScreenState();
}

class _WeboxScreenState extends State<WeboxScreen> {
  WeboxSource? _source;
  List<WeboxField> _filterFields = [];
  Map<String, String> _filterValues = {};
  List<WeboxItem> _items = [];
  String? _nextCursor;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;
  bool _searchMode = false;
  bool _searchExpanded = false;
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();

  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    state.addListener(_onStateChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final active = state.weboxSources
          .where((w) => w.id == state.activeWeboxSourceId)
          .firstOrNull;
      final first = active ??
          (state.weboxSources.isEmpty ? null : state.weboxSources.first);
      if (first != null) _selectSource(first);
    });
  }

  @override
  void dispose() {
    state.removeListener(_onStateChanged);
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// Source picked in the cinema source drawer (v1.3.0).
  void _onStateChanged() {
    if (!mounted) return;
    final id = state.activeWeboxSourceId;
    if (id == null || id == _source?.id) return;
    final next = state.weboxSources.where((w) => w.id == id).firstOrNull;
    if (next != null) _selectSource(next);
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 5)),
    );
  }

  String _err(Object e) => e is WeboxException ? e.userMessage : '$e';

  Future<void> _selectSource(WeboxSource source, {bool refresh = false}) async {
    // Re-read from state so settings/generation are current.
    final current =
        state.weboxSources.where((w) => w.id == source.id).firstOrNull ??
        source;
    if (state.activeWeboxSourceId != current.id) {
      state.activeWeboxSourceId = current.id;
    }
    setState(() {
      _source = current;
      _items = [];
      _nextCursor = null;
      _error = null;
      _loading = true;
      _searchMode = false;
    });
    try {
      final fields = await state.weboxService.filters(
        current,
        refresh: refresh,
      );
      final values = <String, String>{};
      for (final f in fields) {
        if (f.defaultValue != null) values[f.key] = '${f.defaultValue}';
      }
      final page = await state.weboxService.list(
        current,
        filters: values,
        refresh: refresh,
        home: true,
      );
      if (!mounted) return;
      setState(() {
        _filterFields = fields;
        _filterValues = values;
        _items = page.items;
        _nextCursor = page.nextCursor;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _err(e);
      });
    }
  }

  Future<void> _applyFilter(WeboxField field, String value) =>
      _applyFilters({..._filterValues, field.key: value});

  Future<void> _applyFilters(Map<String, String> values) async {
    final source = _source;
    if (source == null) return;
    setState(() {
      _filterValues = values;
      _loading = true;
      _error = null;
      _searchMode = false;
    });
    try {
      final page = await state.weboxService.list(source, filters: values);
      if (!mounted) return;
      setState(() {
        _items = page.items;
        _nextCursor = page.nextCursor;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _err(e);
      });
    }
  }

  Future<void> _search() async {
    final source = _source;
    final q = _searchCtrl.text.trim();
    if (source == null || q.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
      _searchMode = true;
    });
    try {
      final searchable = {
        for (final f in _filterFields)
          if (f.searchable && _filterValues[f.key] != null)
            f.key: _filterValues[f.key]!,
      };
      final page = await state.weboxService.search(
        source,
        q,
        filters: searchable,
      );
      if (!mounted) return;
      setState(() {
        _items = page.items;
        _nextCursor = page.nextCursor;
        _loading = false;
        if (page.items.isEmpty) _error = '没有搜到「$q」';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _err(e);
      });
    }
  }

  Future<void> _loadMore() async {
    final source = _source;
    final cursor = _nextCursor;
    if (source == null || cursor == null || _loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = _searchMode
          ? await state.weboxService.search(
              source,
              _searchCtrl.text.trim(),
              cursor: cursor,
            )
          : await state.weboxService.list(
              source,
              filters: _filterValues,
              cursor: cursor,
            );
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...page.items];
        _nextCursor = page.nextCursor;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      _toast(_err(e));
    }
  }

  Future<void> _importDialog() async {
    final ctrl = TextEditingController();
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('添加 WeBox 源'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: ctrl,
              maxLines: 6,
              decoration: const InputDecoration(
                hintText: '粘贴明文 .webox.js 链接，或整段脚本内容',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '只支持明文 .webox.js；加密的 .webox.enc（WBXJS1）密钥在 '
              'WeBox App 内，无法解密导入。脚本在沙箱运行，无文件访问。',
              style: TextStyle(
                color: AppPalette.textSecondary,
                fontSize: 12,
                height: 1.5,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'file'),
            child: const Text('选文件'),
          ),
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
    if (action == null || action.isEmpty || !mounted) return;
    String input = action;
    if (action == 'file') {
      try {
        final picked = await const MethodChannel(
          'omniverse/file_pick',
        ).invokeMethod<String>('pickTextFile');
        if (picked == null || picked.trim().isEmpty) return;
        input = picked;
      } on MissingPluginException {
        _toast('当前版本不支持选文件，请粘贴链接或脚本内容');
        return;
      } on PlatformException catch (e) {
        _toast('选文件失败：${e.message ?? e.code}');
        return;
      }
    }
    setState(() => _loading = true);
    try {
      final source = await state.weboxService.importInput(input);
      state.addWeboxSource(source);
      _toast(
        '已导入 WeBox 源「${source.name}」'
        '${source.needsCompute ? '（含 compute/WASM，播放依赖真机支持）' : ''}',
      );
      await _selectSource(source);
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      _toast('导入失败：${_err(e)}');
    }
  }

  Future<void> _settingsDialog(WeboxSource source) async {
    if (source.settingsFields.isEmpty) {
      _toast('该源没有可设置项');
      return;
    }
    final values = <String, Object?>{...source.effectiveSettings};
    final controllers = <String, TextEditingController>{};
    for (final f in source.settingsFields) {
      if (f.type != 'select') {
        controllers[f.key] = TextEditingController(
          text: values[f.key]?.toString() ?? '',
        );
      }
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('${source.name} 设置'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final f in source.settingsFields)
                  if (f.visibleFor(values)) ...[
                    Text(
                      f.label,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    if (f.type == 'select')
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: f.options
                            .map(
                              (o) => ChoiceChip(
                                label: Text(o.label),
                                selected: '${values[f.key] ?? ''}' == o.value,
                                onSelected: (_) =>
                                    setLocal(() => values[f.key] = o.value),
                              ),
                            )
                            .toList(),
                      )
                    else
                      TextField(
                        controller: controllers[f.key],
                        obscureText: f.type == 'secret',
                        keyboardType: f.type == 'number'
                            ? TextInputType.number
                            : TextInputType.text,
                        decoration: InputDecoration(
                          hintText: f.placeholder.isEmpty
                              ? (f.defaultValue?.toString() ?? '')
                              : f.placeholder,
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (v) => values[f.key] = f.type == 'number'
                            ? (num.tryParse(v) ?? v)
                            : v,
                      ),
                    if (f.help.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          f.help,
                          style: TextStyle(
                            color: AppPalette.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                    const SizedBox(height: 14),
                  ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    if (saved != true || !mounted) return;
    // Drop values equal to defaults / empty so defaults keep working.
    final cleaned = <String, Object?>{};
    for (final f in source.settingsFields) {
      final v = values[f.key];
      if (v == null || '$v'.isEmpty) continue;
      if ('$v' == '${f.defaultValue ?? ''}') continue;
      cleaned[f.key] = v;
    }
    state.updateWeboxSettings(source.id, cleaned);
    final updated = state.weboxSources
        .where((w) => w.id == source.id)
        .firstOrNull;
    if (updated != null) await _selectSource(updated, refresh: true);
  }

  Future<void> _openItem(WeboxItem item, {String? heroTag}) async {
    final source = _source;
    if (source == null) return;
    WeboxDetail detail;
    try {
      detail = await state.weboxService.detail(source, item.id);
    } catch (e) {
      _toast('详情加载失败：${_err(e)}');
      return;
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
                  title: detail.title.isEmpty ? item.title : detail.title,
                  subtitle: [item.subtitle, item.ratingLabel]
                      .where((e) => e.isNotEmpty)
                      .join(' · '),
                  imageUrl: item.poster,
                  badges: [(source.name, AppPalette.netflixRed, true)],
                  onClose: () => Navigator.pop(ctx),
                  heroTag: heroTag,
                ),
                if (detail.summary.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    detail.summary,
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: AppPalette.textPrimary,
                      height: 1.5,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                if (detail.groups.isEmpty)
                  Text(
                    '该条目没有可播放的线路/集数',
                    style: TextStyle(color: AppPalette.textSecondary),
                  ),
                ...detail.groups.map(
                  (group) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        group.name,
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
                                  _play(source, item, detail, group, ep);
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

  Future<void> _play(
    WeboxSource source,
    WeboxItem item,
    WeboxDetail detail,
    WeboxGroup group,
    WeboxEpisode episode,
  ) async {
    String? preferredSourceName;
    Future<EpisodePlayTarget?> resolveEp(WeboxEpisode ep) async {
      final t = await _resolveEpisode(
        source,
        item,
        detail,
        group,
        ep,
        preferredSourceName: preferredSourceName,
      );
      if (t != null) preferredSourceName = t.stream.name;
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
          seriesKey: 'webox:${item.title}',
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
    WeboxSource source,
    WeboxItem item,
    WeboxDetail detail,
    WeboxGroup group,
    WeboxEpisode episode, {
    String? preferredSourceName,
  }) async {
    List<WeboxPlaySource> sources;
    try {
      sources = await state.weboxService.play(
        source,
        contentId: detail.id.isNotEmpty ? detail.id : item.id,
        groupId: group.id,
        episodeId: episode.id,
      );
    } catch (e) {
      _toast('播放解析失败：${_err(e)}');
      return null;
    }
    if (!mounted) return null;
    if (sources.isEmpty) {
      _toast('该集没有返回可播放地址');
      return null;
    }
    var chosen = sources.first;
    final preferred = sources
        .where((x) => x.name == preferredSourceName)
        .firstOrNull;
    if (preferred != null) {
      chosen = preferred;
    } else if (sources.length > 1) {
      final picked = await showModalBottomSheet<WeboxPlaySource>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  '选择播放源',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              ...sources.map(
                (s) => ListTile(
                  title: Text(s.name.isEmpty ? s.id : s.name),
                  subtitle: Text(s.mime),
                  onTap: () => Navigator.pop(ctx, s),
                ),
              ),
            ],
          ),
        ),
      );
      if (picked == null || !mounted) return null;
      chosen = picked;
    }
    state.recordHistory(
      HistoryItem(
        id: 'webox_${source.id}_${item.id}',
        section: AppSection.movies,
        title: item.title,
        subtitle: '${group.name} · ${episode.name}',
        progress: 0,
        paletteStart: 0xFF1E293B,
        paletteEnd: 0xFF0F172A,
        updatedAt: DateTime.now(),
      ),
    );
    return EpisodePlayTarget(
      title: '${item.title} · ${episode.name}',
      stream: StremioStream(
        id: 'webox_${chosen.url.hashCode.abs()}',
        addonName: 'WeBox · ${source.name}',
        name: chosen.name.isEmpty ? group.name : chosen.name,
        title: episode.name,
        quality: chosen.isHls ? 'HLS' : '直链',
        codec: '',
        sizeLabel: '',
        url: chosen.url,
        isDirect: true,
      ),
      httpHeaders: chosen.headers,
    );
  }

  Future<void> _deleteSource(WeboxSource s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除 WeBox 源'),
        content: Text('删除「${s.name}」及其设置？'),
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
      state.removeWeboxSource(s.id);
      if (_source?.id == s.id && state.weboxSources.isNotEmpty) {
        _selectSource(state.weboxSources.first);
      }
    }
  }

  /// Source switcher (v1.1.3+20): no resident chips row; tap the
  /// current source name in the header to open this list.
  void _showSourcePicker() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppPalette.sheetBg,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 6),
              child: Text(
                '切换 WeBox 源',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            for (final s in state.weboxSources)
              ListTile(
                leading: Icon(
                  _source?.id == s.id
                      ? Icons.check_circle_rounded
                      : Icons.circle_outlined,
                  color: _source?.id == s.id
                      ? AppPalette.netflixRed
                      : AppPalette.textSecondary,
                ),
                title: Text(
                  s.needsCompute ? '${s.name}（WASM）' : s.name,
                ),
                trailing: IconButton(
                  tooltip: '删除该源',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () {
                    Navigator.pop(sheetCtx);
                    _deleteSource(s);
                  },
                ),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  if (_source?.id != s.id) _selectSource(s);
                },
              ),
            ListTile(
              leading: const Icon(Icons.add_rounded),
              title: const Text('添加 WeBox 源'),
              onTap: () {
                Navigator.pop(sheetCtx);
                _importDialog();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// Non-default selections among the collapsed filter fields
  /// (everything except the category-rail field).
  int _activeFilterCount(List<WeboxField> visible) {
    var n = 0;
    for (final f in visible.skip(1)) {
      final v = _filterValues[f.key] ?? '';
      if (v.isNotEmpty && v != '${f.defaultValue ?? ''}') n++;
    }
    return n;
  }

  Widget _filterButton(List<WeboxField> visible) {
    final n = _activeFilterCount(visible);
    return OutlinedButton.icon(
      onPressed: () => _showFilterSheet(visible),
      icon: const Icon(Icons.tune_rounded, size: 16),
      label: Text(n == 0 ? '筛选' : '筛选 · $n'),
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        foregroundColor: n == 0 ? null : cinemaAccent,
        side: n == 0 ? null : const BorderSide(color: cinemaAccent),
      ),
    );
  }

  /// Collapsed filters (v1.3.0 fix): the 地区/类型/年份/画质/排序
  /// rows used to sit resident over half the screen. They now
  /// live in this sheet; pick, tap 确定, sheet closes and the
  /// list refreshes once.
  void _showFilterSheet(List<WeboxField> visible) {
    final pending = {..._filterValues};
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
                      for (final field in visible.skip(1)) ...[
                        Text(
                          cinemaCleanLabel(field.label),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final o in field.options)
                              ChoiceChip(
                                label: Text(cinemaCleanLabel(o.label)),
                                selected:
                                    (pending[field.key] ?? '') == o.value,
                                onSelected: (_) => setLocal(
                                  () => pending[field.key] = o.value,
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
                          final reset = {..._filterValues};
                          for (final f in visible.skip(1)) {
                            if (f.defaultValue != null) {
                              reset[f.key] = '${f.defaultValue}';
                            } else {
                              reset.remove(f.key);
                            }
                          }
                          _applyFilters(reset);
                        },
                        child: const Text('重置'),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: () {
                            Navigator.pop(sheetCtx);
                            _applyFilters(pending);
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

  /// Overflow menu (v1.3.0 fix): source settings / refresh /
  /// add source, instead of a resident icon row.
  void _showHeaderMenu(WeboxSource? source) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppPalette.sheetBg,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (source != null)
              ListTile(
                leading: const Icon(Icons.tune_rounded),
                title: const Text('源设置'),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _settingsDialog(source);
                },
              ),
            if (source != null)
              ListTile(
                leading: const Icon(Icons.refresh_rounded),
                title: const Text('刷新（绕过缓存）'),
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _selectSource(source, refresh: true);
                },
              ),
            ListTile(
              leading: const Icon(Icons.add_rounded),
              title: const Text('添加 WeBox 源'),
              onTap: () {
                Navigator.pop(sheetCtx);
                _importDialog();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _sourceTitle() {
    final current = _source ?? state.weboxSources.firstOrNull;
    return InkWell(
      onTap: state.weboxSources.isEmpty ? null : _showSourcePicker,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                current?.name ?? 'WeBox 源',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppPalette.textSecondary,
                ),
              ),
            ),
            if (state.weboxSources.isNotEmpty)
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
        final sources = state.weboxSources;
        final source = _source;
        final Widget content = sources.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.extension_rounded,
                          size: 52,
                          color: AppPalette.textSecondary,
                        ),
                        const SizedBox(height: 14),
                        Text(
                          '还没有 WeBox 源。点下方按钮，或左滑抽屉进「插件中心」WeBox 页签，粘贴明文 .webox.js '
                          '链接、选文件或粘贴脚本导入。\n'
                          '加密的 .webox.enc（WBXJS1）无法解密，不支持；'
                          '脚本在 JavaScriptCore 沙箱运行，无文件访问，'
                          '网络走受限桥。',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: AppPalette.textSecondary,
                            height: 1.6,
                          ),
                        ),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: _importDialog,
                          child: const Text('添加 WeBox 源'),
                        ),
                      ],
                    ),
                  ),
                )
              : Column(
                  children: [
                    if (_searchExpanded)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _searchCtrl,
                              focusNode: _searchFocus,
                              decoration: InputDecoration(
                                hintText: '在当前源内搜索',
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
                          FilledButton(
                            onPressed: _search,
                            child: const Text('搜索'),
                          ),
                        ],
                      ),
                    ),
                    Builder(
                      builder: (context) {
                        final visible = _filterFields
                            .where(
                              (f) => f.visibleFor(
                                _filterValues.map((k, v) => MapEntry(k, v)),
                              ),
                            )
                            .toList();
                        final railField =
                            visible.isEmpty ? null : visible.first;
                        return Column(
                          children: [
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: CinemaCategoryRail(
                                items: [
                                  CinemaCategory(
                                    label: '搜索',
                                    selected: _searchMode || _searchExpanded,
                                    imageUrl: cinemaRailPic(
                                      [for (final i in _items) i.poster],
                                      0,
                                    ),
                                    onTap: () {
                                      setState(() => _searchExpanded = true);
                                      WidgetsBinding.instance
                                          .addPostFrameCallback(
                                        (_) => _searchFocus.requestFocus(),
                                      );
                                    },
                                  ),
                                  if (railField == null)
                                    CinemaCategory(
                                      label: '推荐',
                                      selected: !_searchMode,
                                      imageUrl: cinemaRailPic(
                                        [for (final i in _items) i.poster],
                                        1,
                                      ),
                                      onTap: () {},
                                    )
                                  else
                                    for (var oi = 0;
                                        oi < railField.options.length;
                                        oi++)
                                      CinemaCategory(
                                        label: cinemaCleanLabel(
                                          railField.options[oi].label,
                                        ),
                                        selected: !_searchMode &&
                                            (_filterValues[railField.key] ??
                                                    '') ==
                                                railField.options[oi].value,
                                        imageUrl: cinemaRailPic(
                                          [for (final i in _items) i.poster],
                                          oi + 1,
                                        ),
                                        onTap: () => _applyFilter(
                                          railField,
                                          railField.options[oi].value,
                                        ),
                                      ),
                                ],
                              ),
                            ),
                            if (_items.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 16),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: CinemaSectionHeader(
                                  title: cinemaCleanLabel(
                                    _searchMode
                                        ? '搜索结果'
                                        : railField == null
                                            ? '推荐'
                                            : railField.options
                                                    .where(
                                                      (o) =>
                                                          o.value ==
                                                          (_filterValues[
                                                                  railField
                                                                      .key] ??
                                                              ''),
                                                    )
                                                    .firstOrNull
                                                    ?.label ??
                                                '推荐',
                                  ),
                                      countLabel: '${_items.length} 部',
                                    ),
                                    ),
                                    if (visible.length > 1)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          right: 16,
                                          bottom: 12,
                                        ),
                                        child: _filterButton(visible),
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    Expanded(
                      child: _loading
                          ? const Center(child: CircularProgressIndicator())
                          : _error != null && _items.isEmpty
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _error!,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: AppPalette.textSecondary,
                                        height: 1.6,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    OutlinedButton(
                                      onPressed: source == null
                                          ? null
                                          : () => _selectSource(
                                              source,
                                              refresh: true,
                                            ),
                                      child: const Text('重试'),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : _items.isEmpty
                          ? Center(
                              child: Text(
                                '暂无内容，换个筛选或搜索试试',
                                style: TextStyle(
                                  color: AppPalette.textSecondary,
                                ),
                              ),
                            )
                          : CustomScrollView(
                              slivers: cinemaWallSlivers(
                                context: context,
                                itemCount: _items.length,
                                bottomInset:
                                    shellBottomContentInset(context, state),
                                footer: _nextCursor == null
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
                                  final item = _items[i];
                                  final tag = 'webox-$i-${item.id}';
                                  return FadeSlideIn(
                                    index: i,
                                    child: OverlayPosterCard(
                                      title: item.title,
                                      subtitle: [
                                        item.ratingLabel,
                                        item.subtitle,
                                      ]
                                          .where((e) => e.isNotEmpty)
                                          .join(' · '),
                                      imageUrl: item.poster,
                                      heroTag: tag,
                                      large: large,
                                      onTap: () =>
                                          _openItem(item, heroTag: tag),
                                    ),
                                  );
                                },
                              ),
                            ),
                    ),
                  ],
                );
        final actions = <Widget>[
          IconButton(
            tooltip: '更多',
            visualDensity: VisualDensity.compact,
            onPressed: () => _showHeaderMenu(source),
            icon: Icon(
              Icons.more_horiz_rounded,
              size: 20,
              color: AppPalette.textSecondary,
            ),
          ),
        ];
        if (widget.embedded) {
          return Column(
            children: [
              SizedBox(
                height: MediaQuery.paddingOf(context).top +
                    (isWideShell(context) ? 62 : 2),
              ),
              Row(
                children: [
                  const SizedBox(width: 12),
                  Expanded(child: Align(alignment: Alignment.centerLeft, child: _sourceTitle())),
                  ...actions,
                ],
              ),
              Expanded(child: content),
            ],
          );
        }
        return Scaffold(
          appBar: AppBar(title: _sourceTitle(), actions: actions),
          body: content,
        );
      },
    );
  }
}

extension<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
