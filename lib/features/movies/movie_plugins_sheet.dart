import 'package:material_ui/material_ui.dart';
import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/services/tvbox_service.dart';
import '../../core/theme/app_themes.dart';
import '../../widgets/shared_widgets.dart';
import 'catpaw_screen.dart';
import 'tvbox_actions.dart';
import 'tvbox_screen.dart';
import 'webox_screen.dart';

/// Unified movie plugin center: Stremio addons, TVBox configs, WeBox
/// sources, CatPaw sources and subtitle libraries are all
/// added/managed from this sheet.
class MoviePluginsSheet extends StatefulWidget {
  const MoviePluginsSheet({super.key, required this.state});
  final AppState state;

  @override
  State<MoviePluginsSheet> createState() => _MoviePluginsSheetState();
}

class _MoviePluginsSheetState extends State<MoviePluginsSheet> {
  final TextEditingController _urlCtrl = TextEditingController();
  final TextEditingController _tvboxCtrl = TextEditingController();
  bool _installing = false;
  bool _importingTvbox = false;
  int _tab = 0; // 0: Stremio, 1: TVBox, 2: WeBox, 3: CatPaw, 4: Subtitles

  @override
  void dispose() {
    _urlCtrl.dispose();
    _tvboxCtrl.dispose();
    super.dispose();
  }

  Future<void> _confirmDelete(StremioAddon addon) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除插件「${addon.name}」？'),
        content: const Text('删除后立即生效，重启也不会回来。需要时重新粘贴 manifest 链接添加。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('删除')),
        ],
      ),
    );
    if (ok == true) {
      widget.state.removeStremioAddon(addon.id);
      if (mounted) setState(() {});
    }
  }

  Future<void> _installAddon() async {
    final raw = _urlCtrl.text.trim();
    if (raw.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先粘贴插件 manifest 链接')),
      );
      return;
    }
    setState(() => _installing = true);
    try {
      final addon = await widget.state.stremioService.fetchManifest(raw);
      widget.state.addStremioAddon(addon);
      _urlCtrl.clear();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(content: Text('已安装 Stremio 插件：${addon.name}')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('安装失败：$e（提示：可粘贴有效 HTTPS manifest.json）')),
      );
    } finally {
      if (mounted) setState(() => _installing = false);
    }
  }


  /// Unified edit (rename / change address) for every ecosystem in
  /// the plugin centre. Returns null on cancel.
  Future<({String name, String url})?> _editSourceDialog({
    required String title,
    required String name,
    required String url,
    required String urlHint,
  }) async {
    final nameCtrl = TextEditingController(text: name);
    final urlCtrl = TextEditingController(text: url);
    final result = await showDialog<({String name, String url})>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: '名称',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: urlCtrl,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: '地址',
                  hintText: urlHint,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '改地址会重新拉取该源，旧条目随之替换；只改名不重新拉取。',
                style: TextStyle(
                  color: AppPalette.textSecondary,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, (
              name: nameCtrl.text.trim(),
              url: urlCtrl.text.trim(),
            )),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    urlCtrl.dispose();
    return result;
  }

  Future<void> _editAddon(StremioAddon addon) async {
    final edited = await _editSourceDialog(
      title: '编辑 Stremio 插件',
      name: addon.name,
      url: addon.manifestUrl,
      urlHint: 'manifest.json 地址',
    );
    if (edited == null || !mounted) return;
    try {
      if (edited.url.isNotEmpty && edited.url != addon.manifestUrl) {
        final fetched =
            await widget.state.stremioService.fetchManifest(edited.url);
        widget.state.removeStremioAddon(addon.id);
        widget.state.addStremioAddon(
          fetched.copyWith(
            name: edited.name.isEmpty ? fetched.name : edited.name,
            enabled: addon.enabled,
          ),
        );
      } else if (edited.name.isNotEmpty && edited.name != addon.name) {
        widget.state.renameStremioAddon(addon.id, edited.name);
      }
      if (mounted) setState(() {});
    } catch (e) {
      _toast('保存失败：$e');
    }
  }

  Future<void> _editTvbox(TvboxConfig config) async {
    final edited = await _editSourceDialog(
      title: '编辑 TVBox 配置',
      name: config.name,
      url: config.url,
      urlHint: '配置 URL（粘贴导入的没有地址，填了会重新拉取）',
    );
    if (edited == null || !mounted) return;
    try {
      if (edited.url.isNotEmpty && edited.url != config.url) {
        final wasActive =
            widget.state.activeTvboxConfig?.id == config.id;
        final fetched = await widget.state.tvboxService.fetchConfig(
          edited.url,
          name: edited.name,
        );
        widget.state.removeTvboxConfig(config.id);
        widget.state.addTvboxConfig(fetched);
        if (!wasActive) widget.state.setActiveTvboxConfig(config.id);
      } else if (edited.name.isNotEmpty && edited.name != config.name) {
        widget.state.renameTvboxConfig(config.id, edited.name);
      }
      if (mounted) setState(() {});
    } catch (e) {
      _toast('保存失败：${TvboxService.readableError(e)}');
    }
  }

  Future<void> _editWebox(dynamic source) async {
    final edited = await _editSourceDialog(
      title: '编辑 WeBox 源',
      name: source.name as String,
      url: source.sourceUrl as String,
      urlHint: '.webox.js 链接（粘贴导入的没有地址，填了会重新拉取）',
    );
    if (edited == null || !mounted) return;
    try {
      if (edited.url.isNotEmpty && edited.url != source.sourceUrl) {
        final fetched =
            await widget.state.weboxService.importInput(edited.url);
        final settings = source.settings as Map<String, Object?>;
        widget.state.removeWeboxSource(source.id as String);
        widget.state.addWeboxSource(fetched);
        if (settings.isNotEmpty) {
          widget.state.updateWeboxSettings(fetched.id, settings);
        }
        if (edited.name.isNotEmpty && edited.name != fetched.name) {
          widget.state.renameWeboxSource(fetched.id, edited.name);
        }
      } else if (edited.name.isNotEmpty && edited.name != source.name) {
        widget.state.renameWeboxSource(source.id as String, edited.name);
      }
      if (mounted) setState(() {});
    } catch (e) {
      _toast('保存失败：$e');
    }
  }

  Future<void> _editCatpaw(dynamic source) async {
    final edited = await _editSourceDialog(
      title: '编辑猫爪源',
      name: source.name as String,
      url: source.md5Url as String,
      urlHint: 'index.js.md5 地址',
    );
    if (edited == null || !mounted) return;
    try {
      if (edited.url.isNotEmpty && edited.url != source.md5Url) {
        final wasActive =
            widget.state.activeCatpawSourceId == source.id;
        final fetched = await widget.state.catpawService.importInput(
          edited.url,
          name: edited.name,
        );
        if (fetched.id != source.id) {
          widget.state.removeCatpawSource(source.id as String);
        }
        widget.state.addCatpawSource(fetched, setActive: wasActive);
        _toast('已更新猫爪源地址；若服务正在运行，重启 App 后生效');
      } else if (edited.name.isNotEmpty && edited.name != source.name) {
        widget.state.renameCatpawSource(source.id as String, edited.name);
      }
      if (mounted) setState(() {});
    } catch (e) {
      _toast('保存失败：$e');
    }
  }

  void _editSubtitleKey(SubtitleProvider provider) {
    final ctrl = TextEditingController(text: provider.apiKey);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${provider.name} API Key / Token'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            hintText: '粘贴你的 API Key 或 Token…',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              widget.state.updateSubtitleProvider(
                provider.id,
                apiKey: ctrl.text.trim(),
              );
              Navigator.pop(ctx);
              setState(() {});
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppPalette.sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.86,
      child: Column(
        children: [
          const SizedBox(height: 12),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppPalette.dragHandle,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
            child: SegmentedButton<int>(
              // Five segments on a narrow phone: short labels and a
              // smaller font keep them on one line without scrolling.
              style: SegmentedButton.styleFrom(
                textStyle: const TextStyle(fontSize: 11.5),
                padding: const EdgeInsets.symmetric(horizontal: 2),
                visualDensity: VisualDensity.compact,
              ),
              segments: const [
                ButtonSegment(value: 0, label: Text('Stremio')),
                ButtonSegment(value: 1, label: Text('TVBox')),
                ButtonSegment(value: 2, label: Text('WeBox')),
                ButtonSegment(value: 3, label: Text('猫爪源')),
                ButtonSegment(value: 4, label: Text('字幕库')),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => setState(() => _tab = s.first),
            ),
          ),
          Expanded(
            child: switch (_tab) {
              1 => _buildTvboxTab(),
              2 => _buildWeboxTab(),
              3 => _buildCatpawTab(),
              4 => _buildSubtitlesTab(),
              _ => _buildAddonsTab(),
            },
          ),
          ],
        ),
      ),
    );
  }

  Widget _buildAddonsTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _urlCtrl,
                decoration: InputDecoration(
                  hintText: '粘贴 manifest.json 或 stremio:// 地址',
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
                backgroundColor: AppPalette.netflixRed,
              ),
              onPressed: _installing ? null : _installAddon,
              child: _installing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('安装'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          'App 不带任何内置插件，片库、播放流都来自你自己添加的 Stremio 插件：把插件的 manifest 链接粘贴到上方安装即可（带 catalog 资源的提供片库与详情，带 stream 资源的提供播放流；种子流插件未配 debrid 时是 infoHash，可在 App 内 P2P 边下边播或复制 magnet，配好 debrid 的 manifest 带直链可直接播放）。所有插件都可删除。',
          style: TextStyle(color: AppPalette.textSecondary, fontSize: 12, height: 1.45),
        ),
        const SizedBox(height: 16),
        if (widget.state.stremioAddons.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text('还没有插件。粘贴你自己的 Stremio 插件 manifest 链接安装，片库和播放流都来自你添加的插件。', style: TextStyle(color: AppPalette.textSecondary, height: 1.5)),
          ),
        ...widget.state.stremioAddons.map(
          (addon) => Card(
            color: AppPalette.elevated,
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          addon.name,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      QualityBadge(
                        label: 'v${addon.version}',
                        color: AppPalette.textSecondary,
                      ),
                      Switch(
                        value: addon.enabled,
                        activeThumbColor: AppPalette.netflixRed,
                        onChanged: (_) {
                          widget.state.toggleStremioAddon(addon.id);
                          setState(() {});
                        },
                      ),
                      IconButton(
                        tooltip: '编辑插件',
                        icon: const Icon(Icons.edit_outlined, size: 20),
                        onPressed: () => _editAddon(addon),
                      ),
                      IconButton(
                        tooltip: '删除插件',
                        icon: const Icon(Icons.delete_outline_rounded, size: 20),
                        onPressed: () => _confirmDelete(addon),
                      ),
                    ],
                  ),
                  Text(
                    addon.description,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppPalette.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: addon.resources
                        .map(
                          (r) => QualityBadge(
                            label: r.toUpperCase(),
                            color: AppPalette.iptvAccent,
                          ),
                        )
                        .toList(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }


  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 5)),
    );
  }

  Future<void> _importTvbox() async {
    final input = _tvboxCtrl.text.trim();
    if (input.isEmpty) {
      _toast('请先粘贴 TVBox 配置 URL 或整段配置 JSON');
      return;
    }
    setState(() => _importingTvbox = true);
    try {
      final config = await importTvboxConfigInput(
        context: context,
        state: widget.state,
        input: input,
      );
      if (!mounted) return;
      if (config == null) return; // warehouse picker cancelled
      _tvboxCtrl.clear();
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(
          content: Text(tvboxImportSummary(config)),
          duration: const Duration(seconds: 6),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      _toast('导入失败：${TvboxService.readableError(e)}');
    } finally {
      if (mounted) setState(() => _importingTvbox = false);
    }
  }

  Future<void> _confirmDeleteTvbox(TvboxConfig config) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除 TVBox 配置「${config.name}」？'),
        content: const Text('删除后立即生效，重启也不会回来。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('删除')),
        ],
      ),
    );
    if (ok == true) {
      widget.state.removeTvboxConfig(config.id);
      if (mounted) setState(() {});
    }
  }

  Future<void> _importTvboxLives(TvboxConfig config) async {
    final total = await importTvboxLivesToIptv(
      state: widget.state,
      config: config,
      onError: (msg) {
        if (mounted) _toast(msg);
      },
    );
    if (mounted && total > 0) {
      _toast('已导入 $total 个直播频道到 IPTV 板块');
    }
  }

  void _openTvboxSites(TvboxConfig config) {
    widget.state.setActiveTvboxConfig(config.id);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TvboxScreen(state: widget.state),
      ),
    );
  }

  Widget _buildTvboxTab() {
    final activeId = widget.state.activeTvboxConfig?.id;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
      children: [
        TextField(
          controller: _tvboxCtrl,
          maxLines: 4,
          decoration: InputDecoration(
            hintText: '粘贴 TVBox 配置 URL，或整段配置 JSON',
            filled: true,
            fillColor: AppPalette.inputFill,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppPalette.netflixRed,
            ),
            onPressed: _importingTvbox ? null : _importTvbox,
            icon: _importingTvbox
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.add_rounded, size: 18),
            label: const Text('添加 TVBox 配置'),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '支持采集站（type 0/1/4）、drpy JS 站点（type 3，沙箱运行规则）、JSON 解析与直播源；Python/JAR 爬虫站 iOS 无运行时，会明确标注不支持。导入后点「进入站点浏览」选站、搜索、选集播放。',
          style: TextStyle(color: AppPalette.textSecondary, fontSize: 12, height: 1.45),
        ),
        const SizedBox(height: 16),
        if (widget.state.tvboxConfigs.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text('还没有 TVBox 配置，粘贴配置 URL 或 JSON 添加。', style: TextStyle(color: AppPalette.textSecondary)),
          ),
        ...widget.state.tvboxConfigs.map(
          (config) => Card(
            color: AppPalette.elevated,
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          config.name,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (config.id == activeId)
                        const QualityBadge(
                          label: '当前使用',
                          color: AppPalette.iptvAccent,
                        ),
                      IconButton(
                        tooltip: '编辑配置',
                        icon: const Icon(Icons.edit_outlined, size: 20),
                        onPressed: () => _editTvbox(config),
                      ),
                      IconButton(
                        tooltip: '删除配置',
                        icon: const Icon(Icons.delete_outline_rounded, size: 20),
                        onPressed: () => _confirmDeleteTvbox(config),
                      ),
                    ],
                  ),
                  Text(
                    '站点 ${config.sites.length}（采集 ${config.cmsSites}，JS ${config.jsSites}，不支持 ${config.sites.length - config.supportedSites}）'
                    ' · 解析 ${config.parses.length} · 直播 ${config.lives.length}',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppPalette.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppPalette.netflixRed,
                        ),
                        onPressed: () => _openTvboxSites(config),
                        icon: const Icon(Icons.live_tv_rounded, size: 17),
                        label: const Text('进入站点浏览'),
                      ),
                      if (config.id != activeId)
                        OutlinedButton(
                          onPressed: () {
                            widget.state.setActiveTvboxConfig(config.id);
                            setState(() {});
                          },
                          child: const Text('设为当前'),
                        ),
                      if (config.lives.isNotEmpty)
                        OutlinedButton.icon(
                          onPressed: () => _importTvboxLives(config),
                          icon: const Icon(Icons.playlist_add_rounded, size: 17),
                          label: const Text('导入直播到 IPTV'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWeboxTab() {
    final sources = widget.state.weboxSources;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
      children: [
        Text(
          '导入明文 .webox.js 源（链接 / 粘贴脚本 / 选文件），在沙箱里浏览、搜索与播放。加密的 .webox.enc（WBXJS1）密钥在 WeBox App 内，无法解密，不支持。',
          style: TextStyle(color: AppPalette.textSecondary, fontSize: 12, height: 1.45),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: AppPalette.netflixRed),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => WeboxScreen(state: widget.state),
            ),
          ),
          icon: const Icon(Icons.extension_rounded, size: 18),
          label: Text(sources.isEmpty ? '添加 WeBox 源' : '进入 WeBox 源浏览'),
        ),
        const SizedBox(height: 16),
        if (sources.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text('还没有 WeBox 源，点上方按钮导入。', style: TextStyle(color: AppPalette.textSecondary)),
          ),
        ...sources.map(
          (source) => Card(
            color: AppPalette.elevated,
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              leading: const Icon(Icons.extension_rounded, color: AppPalette.iptvAccent),
              title: Text(source.name, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
              subtitle: Text(
                source.needsCompute ? '明文 .webox.js · 含 WASM compute' : '明文 .webox.js',
                style: TextStyle(fontSize: 12, color: AppPalette.textSecondary),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: '编辑该源',
                    icon: const Icon(Icons.edit_outlined, size: 20),
                    onPressed: () => _editWebox(source),
                  ),
                  const Icon(Icons.chevron_right_rounded),
                ],
              ),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => WeboxScreen(state: widget.state),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }


  String _catpawDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Widget _buildCatpawTab() {
    final state = widget.state;
    final sources = state.catpawSources;
    final activeId = state.activeCatpawSourceId;
    final service = state.catpawService;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
      children: [
        Text(
          '粘贴 index.js.md5 地址导入猫爪源：脚本下载到本机校验 MD5 后由内嵌 Node 运行，'
          '网盘 Cookie 在「配置中心」里填。内嵌 Node 只能启动一次，'
          '切换到其他源会保存选择，完全退出并重启 App 后生效。',
          style: TextStyle(
            color: AppPalette.textSecondary,
            fontSize: 12,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppPalette.netflixRed,
              ),
              onPressed: () async {
                final source = await showCatpawImportDialog(context, state);
                if (source != null && mounted) setState(() {});
              },
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('导入猫爪源'),
            ),
            OutlinedButton.icon(
              onPressed: sources.isEmpty
                  ? null
                  : () async {
                      await openCatpawConfigCenter(context, state);
                      if (mounted) setState(() {});
                    },
              icon: const Icon(Icons.settings_rounded, size: 17),
              label: const Text('配置中心'),
            ),
            OutlinedButton.icon(
              onPressed: sources.isEmpty
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => CatpawScreen(state: state),
                      ),
                    ),
              icon: const Icon(Icons.pets_rounded, size: 17),
              label: const Text('进入猫爪浏览'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (sources.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              '还没有猫爪源，点上方「导入猫爪源」粘贴 index.js.md5 地址。',
              style: TextStyle(color: AppPalette.textSecondary),
            ),
          ),
        ...sources.map((source) {
          final isActive = source.id == activeId;
          final isRunning = service.isRunning(source.id);
          final pendingRestart = isActive && service.needsRestartFor(source);
          return Card(
            color: AppPalette.elevated,
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          source.name,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isRunning)
                        const QualityBadge(
                          label: '正在运行',
                          color: AppPalette.iptvAccent,
                        )
                      else if (pendingRestart)
                        const QualityBadge(
                          label: '重启后生效',
                          color: Colors.amber,
                        )
                      else if (isActive)
                        const QualityBadge(
                          label: '当前选择',
                          color: AppPalette.iptvAccent,
                        ),
                      IconButton(
                        tooltip: '编辑该源',
                        icon: const Icon(Icons.edit_outlined, size: 20),
                        onPressed: () => _editCatpaw(source),
                      ),
                      IconButton(
                        tooltip: '删除该源',
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 20,
                        ),
                        onPressed: () async {
                          final deleted = await showCatpawDeleteDialog(
                            context,
                            state,
                            source,
                          );
                          if (deleted && mounted) setState(() {});
                        },
                      ),
                    ],
                  ),
                  Text(
                    source.md5Url,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppPalette.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '导入于 ${_catpawDate(source.addedAt)}'
                    '${isRunning ? ' · 127.0.0.1:${service.port}' : ''}',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppPalette.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (!isActive)
                        OutlinedButton(
                          onPressed: () {
                            setCatpawActiveWithNotice(context, state, source);
                            setState(() {});
                          },
                          child: const Text('设为当前'),
                        ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          if (!isActive && !isRunning) {
                            _toast('先把「${source.name}」设为当前源，再打开它的配置中心');
                            return;
                          }
                          await openCatpawConfigCenter(context, state);
                          if (mounted) setState(() {});
                        },
                        icon: const Icon(Icons.settings_rounded, size: 16),
                        label: const Text('配置中心'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildSubtitlesTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
      children: [
        Text(
          'App 不带内置字幕源。填入你自己的 Assrt Token / SubDL API Key 后自动启用，播放时按片名搜索字幕；也可以在播放页粘贴字幕直链导入。',
          style: TextStyle(color: AppPalette.textSecondary, fontSize: 12, height: 1.45),
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('搜索结果优先排序简体/繁体/双语中文字幕'),
          value: widget.state.subtitleStyle.preferChinese,
          onChanged: (v) {
            widget.state.updateSubtitleStyle(
              widget.state.subtitleStyle.copyWith(preferChinese: v),
            );
            setState(() {});
          },
        ),
        const SizedBox(height: 8),
        ...widget.state.subtitleProviders.map(
          (p) => Card(
            color: AppPalette.elevated,
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          p.name,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Switch(
                        value: p.enabled,
                        activeThumbColor: AppPalette.netflixRed,
                        onChanged: (_) {
                          widget.state.updateSubtitleProvider(
                            p.id,
                            enabled: !p.enabled,
                          );
                          setState(() {});
                        },
                      ),
                    ],
                  ),
                  Text(
                    p.description,
                    style: TextStyle(
                      fontSize: 12,
                      color: AppPalette.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: p.languages
                              .map((l) => QualityBadge(label: l, color: Colors.amber))
                              .toList(),
                        ),
                      ),
                      if (p.requiresKey)
                        TextButton.icon(
                          onPressed: () => _editSubtitleKey(p),
                          icon: const Icon(Icons.key_rounded, size: 16),
                          label: Text(
                            p.apiKey.isEmpty ? '填 Key' : '已配置',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
