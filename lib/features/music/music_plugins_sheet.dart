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
    if (url.isEmpty) return;
    setState(() => _installing = true);
    try {
      final plugin = await widget.state.musicPluginService.installFromUrl(url);
      widget.state.addMusicPlugin(plugin);
      _urlCtrl.clear();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已安装 ${plugin.format.label}：${plugin.name}')),
      );
      setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('插件拉取失败：$e')),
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
              color: Colors.white24,
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 12, 8),
            child: Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '音乐插件与媒体库生态',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                      ),
                      Text(
                        '兼容 Eclipse Addon · SpotiFLAC 扩展 · 8SPINE 自建库',
                        style: TextStyle(fontSize: 11.5, color: Colors.white60),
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
                      hintText: '粘贴 Eclipse manifest.json 或 SpotiFLAC registry.json',
                      isDense: true,
                      filled: true,
                      fillColor: const Color(0xFF1F1F28),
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
              children: widget.state.musicPlugins.map((p) {
                return Card(
                  color: const Color(0xFF1D1D24),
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
                            color: Colors.white.withValues(alpha: 0.68),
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
                              p.healthy ? '在线 · ${p.latencyMs}ms' : '未连接/待配置',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.white70,
                              ),
                            ),
                            const Spacer(),
                            if (p.settingsSchema.isNotEmpty)
                              TextButton.icon(
                                onPressed: () => _openPluginSettings(p),
                                icon: const Icon(Icons.tune_rounded, size: 16),
                                label: const Text('设置', style: TextStyle(fontSize: 12)),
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
                                      : Colors.white70,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}
