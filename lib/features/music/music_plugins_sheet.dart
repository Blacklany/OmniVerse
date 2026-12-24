import 'package:material_ui/material_ui.dart';
import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/theme/app_themes.dart';
import '../../widgets/shared_widgets.dart';

class MusicPluginsSheet extends StatefulWidget {
  const MusicPluginsSheet({super.key, required this.state});
  final AppState state;

  @override
  State<MusicPluginsSheet> createState() => _MusicPluginsSheetState();
}

class _MusicPluginsSheetState extends State<MusicPluginsSheet> {
  final TextEditingController _urlCtrl = TextEditingController();
  bool _installing = false;
  bool _checking = false;

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _install() async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先粘贴插件链接（Eclipse manifest.json 或 SpotiFLAC registry.json）')),
      );
      return;
    }
    setState(() => _installing = true);
    try {
      final plugin = await widget.state.musicPluginService.installFromUrl(url);
      widget.state.addMusicPlugin(plugin);
      _urlCtrl.clear();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            plugin.format == MusicPluginFormat.spine8
                ? '已添加 8SPINE 模块：${plugin.name}（解码引擎待支持，暂不能搜歌）'
                : '已安装 ${plugin.format.label}：${plugin.name}',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('添加失败：${'$e'.replaceFirst('Exception: ', '')}'),
          duration: const Duration(seconds: 6),
        ),
      );
    } finally {
      if (mounted) setState(() => _installing = false);
    }
  }

  Future<void> _runHealthCheck() async {
    setState(() => _checking = true);
    for (final p in widget.state.musicPlugins) {
      final (ok, ms) = await widget.state.musicPluginService.healthCheck(p);
      widget.state.updateMusicPluginHealth(p.id, ok, ms);
    }
    if (mounted) {
      setState(() => _checking = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已完成所有音乐插件节点健康检测')),
      );
    }
  }

  void _openPluginSettings(MusicPlugin plugin) {
    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text('${plugin.name} 设置'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: plugin.settingsSchema.map((s) {
              final curVal = plugin.settingsValues[s.key] ?? s.defaultValue;
              if (s.type == 'toggle') {
                return SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.label, style: const TextStyle(fontSize: 13.5)),
                  subtitle: s.help != null
                      ? Text(s.help!, style: const TextStyle(fontSize: 11))
                      : null,
                  value: curVal == true,
                  onChanged: (v) {
                    widget.state.updateMusicPluginSetting(plugin.id, s.key, v);
                    setDlgState(() {});
                    setState(() {});
                  },
                );
              }
              if (s.type == 'select') {
                return DropdownButtonFormField<String>(
                  initialValue: curVal?.toString(),
                  decoration: InputDecoration(labelText: s.label),
                  items: s.options
                      .map(
                        (opt) => DropdownMenuItem(
                          value: opt['value'],
                          child: Text(opt['label'] ?? ''),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      widget.state.updateMusicPluginSetting(plugin.id, s.key, v);
                      setDlgState(() {});
                      setState(() {});
                    }
                  },
                );
              }
              return TextFormField(
                initialValue: curVal?.toString() ?? '',
                decoration: InputDecoration(labelText: s.label),
                onChanged: (v) =>
                    widget.state.updateMusicPluginSetting(plugin.id, s.key, v),
              );
            }).toList(),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('完成'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(MusicPlugin plugin) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除「${plugin.name}」？'),
        content: const Text('删除后立即生效，重启也不会回来。内置酷我/网易云可通过「恢复默认音源」加回。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('删除')),
        ],
      ),
    );
    if (ok == true) {
      widget.state.removeMusicPlugin(plugin.id);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppPalette.forMusicStyle(widget.state.musicUiStyle);
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.88,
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
            padding: const EdgeInsets.fromLTRB(18, 14, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '音乐插件与媒体库生态',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                      ),
                      Text(
                        '内置酷我/网易云可直接搜播；也可添加 Eclipse / 8SPINE 插件',
                        style: TextStyle(fontSize: 11.5, color: AppPalette.textSecondary),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: _checking ? null : _runHealthCheck,
                  icon: _checking
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.network_check_rounded, size: 17),
                  label: const Text('测速'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _urlCtrl,
                    decoration: InputDecoration(
                      hintText: '粘贴 Eclipse manifest / SpotiFLAC registry / 8SPINE 模块链接',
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
                    backgroundColor: tokens.accent,
                    foregroundColor: tokens.onAccent,
                  ),
                  onPressed: _installing ? null : _install,
                  child: _installing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('添加'),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      final n = widget.state.restoreDefaultMusicPlugins();
                      setState(() {});
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(n > 0 ? '已恢复 $n 个默认音源' : '默认音源都在，无需恢复')),
                      );
                    },
                    icon: const Icon(Icons.restore_rounded, size: 17),
                    label: const Text('恢复默认音源'),
                  ),
                ),
                const SizedBox(height: 12),
                if (widget.state.musicPlugins.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text('还没有音源插件。点「恢复默认音源」加回酷我/网易云，或在上方粘贴 Eclipse 插件链接添加。', style: TextStyle(color: AppPalette.textSecondary, height: 1.5)),
                  ),
                ...widget.state.musicPlugins.map((p) {
                return Card(
                  color: AppPalette.elevated,
                  margin: const EdgeInsets.only(bottom: 12),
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
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            QualityBadge(
                              label: p.format.label,
                              color: tokens.accent,
                            ),
                            Switch(
                              value: p.enabled,
                              activeThumbColor: tokens.accent,
                              onChanged: (_) {
                                widget.state.toggleMusicPlugin(p.id);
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
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Icon(
                              Icons.circle,
                              size: 8,
                              color: p.healthy
                                  ? Colors.greenAccent
                                  : Colors.orangeAccent,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              p.isBuiltin
                                  ? (p.enabled ? '内置音源 · 已开启' : '内置音源 · 已关闭')
                                  : p.format == MusicPluginFormat.spine8
                                      ? '已添加 · 解码引擎待支持'
                                      : (p.healthy ? '在线 · ${p.latencyMs}ms' : '未连接/测速失败'),
                              style: TextStyle(
                                fontSize: 11,
                                color: AppPalette.textSecondary,
                              ),
                            ),
                            const Spacer(),
                            if (p.settingsSchema.isNotEmpty)
                              TextButton.icon(
                                onPressed: () => _openPluginSettings(p),
                                icon: const Icon(Icons.tune_rounded, size: 16),
                                label: const Text('设置', style: TextStyle(fontSize: 12)),
                              ),
                            IconButton(
                              tooltip: '删除插件',
                              icon: const Icon(Icons.delete_outline_rounded, size: 19),
                              onPressed: () => _confirmDelete(p),
                            ),
                            TextButton(
                              onPressed: () {
                                widget.state.setDefaultMusicPlugin(p.id);
                                setState(() {});
                              },
                              child: Text(
                                p.isDefaultPlayback ? '默认播放源 ✓' : '设为默认',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.isDefaultPlayback
                                      ? tokens.accent
                                      : AppPalette.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
