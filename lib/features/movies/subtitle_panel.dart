import 'package:material_ui/material_ui.dart';

import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';

/// Shared subtitle state for every player (Stremio direct, TVBox, IPTV,
/// P2P). Default-on: on player open it picks the best track
/// already known (Chinese first), otherwise searches online by title,
/// then loads cues — with a visible status at every step so the
/// subtitle button never looks like a dead switch.
class PlayerSubtitleController extends ChangeNotifier {
  PlayerSubtitleController({
    required this.state,
    required this.title,
    SubtitleItem? initial,
    List<SubtitleItem> options = const [],
  }) : _active = initial,
       _options = List.of(options) {
    if (initial != null && !_options.any((o) => o.id == initial.id)) {
      _options.insert(0, initial);
    }
  }

  final AppState state;
  String title;

  List<SubtitleItem> _options;
  SubtitleItem? _active;
  String _status = '';
  bool _searching = false;
  bool _loadingCues = false;
  bool _userTurnedOff = false;
  bool _disposed = false;

  List<String> _embeddedTracks = const [];
  void Function(int index)? _onSelectEmbedded;
  List<String> get embeddedTracks => _embeddedTracks;

  /// mpv embedded subtitle tracks detected by the torrent player.
  void setEmbeddedTracks(
    List<String> labels,
    void Function(int index) onSelect,
  ) {
    _embeddedTracks = labels;
    _onSelectEmbedded = onSelect;
    if (!_disposed) notifyListeners();
  }

  void selectEmbedded(int index) => _onSelectEmbedded?.call(index);

  void noteEmbeddedSelected(String label) {
    _active = null;
    _userTurnedOff = false;
    _setStatus('已切换到内嵌字幕轨：$label（由播放器直接渲染）');
  }

  List<SubtitleItem> get options => _options;
  SubtitleItem? get active => _active;
  String get status => _status;
  bool get searching => _searching;
  bool get loadingCues => _loadingCues;
  bool get hasBilingual =>
      (_active?.isBilingual ?? false) ||
      (_active?.cues.any((c) => c.secondaryText != null) ?? false);

  String get buttonLabel {
    if (_searching) return '字幕搜索中';
    if (_loadingCues) return '字幕加载中';
    return _active?.language ?? '字幕关';
  }

  void _setStatus(String s) {
    _status = s;
    if (!_disposed) notifyListeners();
  }

  /// Episode switch: drop the previous episode's track/options and
  /// re-run default subtitle selection for the new title. A user
  /// who turned subtitles off stays off.
  Future<void> resetForEpisode(String newTitle) async {
    title = newTitle;
    _active = null;
    _options = [];
    _embeddedTracks = const [];
    _onSelectEmbedded = null;
    _setStatus('');
    if (!_userTurnedOff) await ensureDefault();
  }

  /// Called once when the player opens.
  Future<void> ensureDefault() async {
    if (_active != null) {
      await _loadCues(_active!);
      return;
    }
    if (_options.isNotEmpty) {
      await select(_options.first);
      return;
    }
    await searchOnline(autoSelect: true);
  }

  Future<void> searchOnline({bool autoSelect = false}) =>
      _searchByTitle(title, autoSelect: autoSelect);

  /// Manual retry with a user-typed title (e.g. English original name)
  /// or IMDb id (tt0111161) when auto matching failed.
  Future<void> searchManual(String query) async {
    final q = query.trim();
    if (q.isEmpty) return;
    await _searchByTitle(q, autoSelect: _active == null);
  }

  Future<void> _searchByTitle(
    String rawTitle, {
    bool autoSelect = false,
  }) async {
    if (_searching) return;
    _searching = true;
    _setStatus('正在按片名在线搜索字幕…');
    try {
      final outcome = await state.subtitleService.searchOnlineByTitle(
        rawTitle: rawTitle,
        providers: state.subtitleProviders,
        preferChinese: state.subtitleStyle.preferChinese,
      );
      if (_disposed) return;
      final known = _options.map((o) => o.id).toSet();
      _options = [
        ..._options,
        ...outcome.items.where((i) => !known.contains(i.id)),
      ];
      _searching = false;
      _setStatus(outcome.message);
      if (autoSelect &&
          !_userTurnedOff &&
          _active == null &&
          outcome.items.isNotEmpty) {
        await select(outcome.items.first);
      }
    } catch (e) {
      _searching = false;
      _setStatus('在线搜索字幕失败：$e');
    }
  }

  Future<void> select(SubtitleItem? item) async {
    _userTurnedOff = item == null;
    _active = item;
    if (item == null) {
      _setStatus('字幕已关闭');
      return;
    }
    if (!_options.any((o) => o.id == item.id)) {
      _options = [item, ..._options];
    }
    notifyListeners();
    await _loadCues(item);
  }

  Future<void> _loadCues(SubtitleItem item) async {
    if (item.cues.isNotEmpty) {
      _active = item;
      _setStatus('已加载${item.language}字幕 ${item.cues.length} 条');
      return;
    }
    _loadingCues = true;
    _setStatus('正在下载${item.language}字幕…');
    try {
      final cues = await state.subtitleService.fetchCues(item);
      if (_disposed || _active?.id != item.id) return;
      _loadingCues = false;
      _active = item.copyWith(cues: cues);
      _options = _options
          .map((o) => o.id == item.id ? _active! : o)
          .toList();
      _setStatus('已加载${item.language}字幕 ${cues.length} 条');
    } catch (e) {
      if (_disposed) return;
      _loadingCues = false;
      _setStatus('字幕加载失败：$e');
    }
  }

  Future<void> importUrl(String url) async {
    _loadingCues = true;
    _setStatus('正在导入字幕链接…');
    try {
      final item = await state.subtitleService.importFromUrl(url);
      if (_disposed) return;
      _loadingCues = false;
      _userTurnedOff = false;
      _options = [item, ..._options.where((o) => o.id != item.id)];
      _active = item;
      _setStatus('已导入字幕 ${item.cues.length} 条');
    } catch (e) {
      if (_disposed) return;
      _loadingCues = false;
      _setStatus('导入失败：$e');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

void showSubtitlePanel(
  BuildContext context, {
  required AppState state,
  required PlayerSubtitleController controller,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF14141C),
    builder: (_) => SubtitlePanelSheet(state: state, controller: controller),
  );
}

class SubtitlePanelSheet extends StatefulWidget {
  const SubtitlePanelSheet({
    super.key,
    required this.state,
    required this.controller,
  });
  final AppState state;
  final PlayerSubtitleController controller;

  @override
  State<SubtitlePanelSheet> createState() => _SubtitlePanelSheetState();
}

class _SubtitlePanelSheetState extends State<SubtitlePanelSheet> {
  final TextEditingController _urlCtrl = TextEditingController();
  final TextEditingController _manualCtrl = TextEditingController();
  String _langFilter = '全部';

  @override
  void dispose() {
    _urlCtrl.dispose();
    _manualCtrl.dispose();
    super.dispose();
  }

  static bool _inGroup(SubtitleItem o, String group) => switch (group) {
    '全部' => true,
    '简体' => o.language == '简体中文',
    '繁体' => o.language == '繁体中文',
    '双语' => o.language.contains('双语') || o.isBilingual,
    'English' => o.language == 'English',
    _ =>
      !o.language.contains('中文') &&
          o.language != 'English' &&
          !o.isBilingual,
  };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        final cfg = widget.state.subtitleStyle;
        // Number duplicate language labels so chips are distinguishable.
        final counts = <String, int>{};
        final labels = <String, String>{};
        for (final o in controller.options) {
          final key = '${o.language} · ${o.providerName}';
          counts[key] = (counts[key] ?? 0) + 1;
          labels[o.id] = counts[key]! > 1 ? '$key #${counts[key]}' : key;
        }
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.85,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '字幕轨道与样式',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      if (controller.searching || controller.loadingCues)
                        const Padding(
                          padding: EdgeInsets.only(right: 8),
                          child: SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      Expanded(
                        child: Text(
                          controller.status.isEmpty
                              ? '点「在线搜索字幕」按片名匹配，或粘贴字幕链接导入'
                              : controller.status,
                          style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 12.5,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (controller.embeddedTracks.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10261A),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.greenAccent),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '这条线路自带内嵌字幕轨，可直接选：',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.greenAccent,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (var i = 0;
                                  i < controller.embeddedTracks.length;
                                  i++)
                                ActionChip(
                                  avatar: const Icon(
                                    Icons.subtitles_rounded,
                                    size: 15,
                                  ),
                                  label: Text(controller.embeddedTracks[i]),
                                  onPressed: () =>
                                      controller.selectEmbedded(i),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (controller.options.isEmpty &&
                      !controller.searching &&
                      controller.status.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1F1F28),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text(
                        '搜不到字幕时可以：\n'
                        '1. 换一条带内嵌字幕的线路（名称含中字/双语/CHS 的发布组通常自带）；\n'
                        '2. 在插件中心给 ASSRT / SubDL 填自己的 Key 后多源合并搜索；\n'
                        '3. 手动输入英文原名或 IMDb ID 再搜；\n'
                        '4. 粘贴字幕直链导入；新片可能字幕库暂无，过几天再试。',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.55,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  // Language groups with counts: English tracks stay
                  // reachable instead of being buried past a flat
                  // Chinese-first truncation.
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final group in const [
                        '全部',
                        '简体',
                        '繁体',
                        '双语',
                        'English',
                        '其他',
                      ])
                        if (group == '全部' ||
                            controller.options.any(
                              (o) => _inGroup(o, group),
                            ))
                          ChoiceChip(
                            label: Text(
                              '$group ${controller.options.where((o) => _inGroup(o, group)).length}',
                            ),
                            selected: _langFilter == group,
                            onSelected: (_) =>
                                setState(() => _langFilter = group),
                          ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('关闭字幕'),
                        selected: controller.active == null,
                        onSelected: (_) => controller.select(null),
                      ),
                      ...controller.options
                          .where((o) => _inGroup(o, _langFilter))
                          .take(60)
                          .map(
                            (s) => ChoiceChip(
                              label: Text(labels[s.id] ?? s.language),
                              selected: controller.active?.id == s.id,
                              onSelected: (_) => controller.select(s),
                            ),
                          ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: controller.searching
                              ? null
                              : () => controller.searchOnline(
                                  autoSelect: controller.active == null,
                                ),
                          icon: const Icon(Icons.search_rounded, size: 17),
                          label: const Text('在线搜索字幕'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _manualCtrl,
                          decoration: InputDecoration(
                            hintText: '输入英文原名或 IMDb ID',
                            isDense: true,
                            filled: true,
                            fillColor: const Color(0xFF1F1F28),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: controller.searching
                            ? null
                            : () => controller.searchManual(_manualCtrl.text),
                        child: const Text('手动搜索'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _urlCtrl,
                          decoration: InputDecoration(
                            hintText: '粘贴字幕链接',
                            isDense: true,
                            filled: true,
                            fillColor: const Color(0xFF1F1F28),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: controller.loadingCues
                            ? null
                            : () => controller.importUrl(_urlCtrl.text),
                        child: const Text('导入链接'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Text('字号'),
                      Expanded(
                        child: Slider(
                          value: cfg.fontSize,
                          min: 13,
                          max: 28,
                          onChanged: (v) {
                            widget.state.updateSubtitleStyle(
                              cfg.copyWith(fontSize: v),
                            );
                            setState(() {});
                          },
                        ),
                      ),
                      Text('${cfg.fontSize.round()}'),
                    ],
                  ),
                  Row(
                    children: [
                      const Text('时间轴偏移'),
                      Expanded(
                        child: Slider(
                          value: cfg.offsetSeconds,
                          min: -5,
                          max: 5,
                          divisions: 20,
                          onChanged: (v) {
                            widget.state.updateSubtitleStyle(
                              cfg.copyWith(offsetSeconds: v),
                            );
                            setState(() {});
                          },
                        ),
                      ),
                      Text(
                        '${cfg.offsetSeconds >= 0 ? '+' : ''}${cfg.offsetSeconds.toStringAsFixed(1)}s',
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('显示中英双语副字幕'),
                    subtitle: controller.hasBilingual
                        ? null
                        : const Text(
                            '当前字幕没有副字幕行，此开关暂不生效',
                            style: TextStyle(fontSize: 11.5),
                          ),
                    value: cfg.showBilingual && controller.hasBilingual,
                    onChanged: controller.hasBilingual
                        ? (v) {
                            widget.state.updateSubtitleStyle(
                              cfg.copyWith(showBilingual: v),
                            );
                            setState(() {});
                          }
                        : null,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
