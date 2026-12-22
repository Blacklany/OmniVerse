import 'package:material_ui/material_ui.dart';
import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/theme/app_themes.dart';
import '../../widgets/shared_widgets.dart';

class StremioAddonsSheet extends StatefulWidget {
  const StremioAddonsSheet({super.key, required this.state});
  final AppState state;

  @override
  State<StremioAddonsSheet> createState() => _StremioAddonsSheetState();
}

class _StremioAddonsSheetState extends State<StremioAddonsSheet> {
  final TextEditingController _urlCtrl = TextEditingController();
  bool _installing = false;
  int _tab = 0; // 0: Stremio addons, 1: Subtitle libraries

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _installAddon() async {
    final raw = _urlCtrl.text.trim();
    if (raw.isEmpty) return;
    setState(() => _installing = true);
    try {
      final addon = await widget.state.stremioService.fetchManifest(raw);
      widget.state.addStremioAddon(addon);
      _urlCtrl.clear();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已安装 Stremio 插件：${addon.name}')),
      );
      setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('安装失败：$e（提示：可粘贴有效 HTTPS manifest.json）')),
      );
    } finally {
      if (mounted) setState(() => _installing = false);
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
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.86,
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
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(
                  value: 0,
                  icon: Icon(Icons.extension_rounded, size: 17),
                  label: Text('Stremio 插件'),
                ),
                ButtonSegment(
                  value: 1,
                  icon: Icon(Icons.subtitles_rounded, size: 17),
                  label: Text('中文字幕库'),
                ),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => setState(() => _tab = s.first),
            ),
          ),
          Expanded(
            child: _tab == 0 ? _buildAddonsTab() : _buildSubtitlesTab(),
          ),
        ],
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
        const SizedBox(height: 16),
        ...widget.state.stremioAddons.map(
          (addon) => Card(
            color: const Color(0xFF1D1D24),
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
                        color: Colors.white70,
                      ),
                      Switch(
                        value: addon.enabled,
                        activeThumbColor: AppPalette.netflixRed,
                        onChanged: (_) {
                          widget.state.toggleStremioAddon(addon.id);
                          setState(() {});
                        },
                      ),
                    ],
                  ),
                  Text(
                    addon.description,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.68),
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

  Widget _buildSubtitlesTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
      children: [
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
            color: const Color(0xFF1D1D24),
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
                      color: Colors.white.withValues(alpha: 0.65),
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
