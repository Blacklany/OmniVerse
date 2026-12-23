import 'package:material_ui/material_ui.dart';
import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/services/iptv_service.dart';
import '../../core/theme/app_themes.dart';

class IptvSourcesSheet extends StatefulWidget {
  const IptvSourcesSheet({super.key, required this.state});
  final AppState state;

  @override
  State<IptvSourcesSheet> createState() => _IptvSourcesSheetState();
}

class _IptvSourcesSheetState extends State<IptvSourcesSheet> {
  int _tab = 0; // 0: M3U URL/Text, 1: Xtream Codes
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _m3uCtrl = TextEditingController();
  final TextEditingController _epgCtrl = TextEditingController();
  final TextEditingController _serverCtrl = TextEditingController();
  final TextEditingController _userCtrl = TextEditingController();
  final TextEditingController _passCtrl = TextEditingController();
  bool _loading = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _m3uCtrl.dispose();
    _epgCtrl.dispose();
    _serverCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _importM3u() async {
    final raw = _m3uCtrl.text.trim();
    if (raw.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请粘贴 M3U 订阅链接或频道列表文本')),
      );
      return;
    }
    setState(() => _loading = true);
    try {
      var channels = <IptvChannel>[];
      String? headerEpg;
      if (raw.startsWith('#') || raw.contains('#EXTINF')) {
        channels = IptvService.parseM3u(raw);
        headerEpg = IptvService.epgUrlFromM3u(raw);
      } else {
        final fetched = await widget.state.iptvService.fetchM3uWithEpg(raw);
        channels = fetched.$1;
        headerEpg = fetched.$2;
      }
      if (channels.isEmpty) throw Exception('未解析到有效频道条目');
      final epgUrl = _epgCtrl.text.trim().isNotEmpty
          ? _epgCtrl.text.trim()
          : (headerEpg ?? '');
      var epgNote = '';
      if (epgUrl.isNotEmpty) {
        try {
          channels = await widget.state.iptvService.attachEpg(channels, epgUrl);
          final withEpg = channels.where((c) => c.epg.isNotEmpty).length;
          epgNote = '，EPG 已匹配 $withEpg 个频道';
        } catch (e) {
          epgNote = '，EPG 加载失败（频道已导入）：$e';
        }
      }
      final name = _nameCtrl.text.trim().isEmpty
          ? '自定义 M3U 订阅 (${channels.length})'
          : _nameCtrl.text.trim();
      widget.state.addIptvSource(
        IptvPlaylistSource(
          id: 'iptv_${DateTime.now().millisecondsSinceEpoch}',
          name: name,
          url: raw.startsWith('http') ? raw : 'local://pasted-m3u',
          epgUrl: epgUrl,
          channelCount: channels.length,
        ),
        channels,
      );
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已导入「$name」，共 ${channels.length} 个频道$epgNote')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导入失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _importXtream() async {
    final server = _serverCtrl.text.trim();
    final user = _userCtrl.text.trim();
    final pass = _passCtrl.text.trim();
    if (server.isEmpty || user.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请填写 Xtream 服务器地址和用户名')),
      );
      return;
    }
    setState(() => _loading = true);
    try {
      final channels = await widget.state.iptvService.fetchXtreamCodes(
        server: server,
        username: user,
        password: pass,
      );
      widget.state.addIptvSource(
        IptvPlaylistSource(
          id: 'xt_${DateTime.now().millisecondsSinceEpoch}',
          name: _nameCtrl.text.trim().isEmpty ? 'Xtream Codes 订阅' : _nameCtrl.text.trim(),
          url: server,
          type: 'xtream',
          username: user,
          password: pass,
          channelCount: channels.length,
        ),
        channels,
      );
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Xtream 连接成功，已载入 ${channels.length} 个直播频道')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Xtream 连接失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.84,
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
              segments: const [
                ButtonSegment(value: 0, label: Text('M3U / M3U8 订阅')),
                ButtonSegment(value: 1, label: Text('Xtream Codes 登录')),
              ],
              selected: {_tab},
              onSelectionChanged: (s) => setState(() => _tab = s.first),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
              children: [
                TextField(
                  controller: _nameCtrl,
                  decoration: InputDecoration(
                    labelText: '订阅名称（可选）',
                    filled: true,
                    fillColor: AppPalette.iptvInputFill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (_tab == 0) ...[
                  TextField(
                    controller: _m3uCtrl,
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: 'M3U/M3U8 URL 或直接粘贴 #EXTINF 内容',
                      filled: true,
                      fillColor: AppPalette.iptvInputFill,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _epgCtrl,
                    decoration: InputDecoration(
                      labelText: 'XMLTV EPG 节目单 URL（可选）',
                      filled: true,
                      fillColor: AppPalette.iptvInputFill,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppPalette.iptvAccent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    onPressed: _loading ? null : _importM3u,
                    child: _loading
                        ? const CircularProgressIndicator(strokeWidth: 2)
                        : const Text(
                            '解析并添加频道列表',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                  ),
                ] else ...[
                  TextField(
                    controller: _serverCtrl,
                    decoration: InputDecoration(
                      labelText: '服务器地址（你的 Xtream 服务商地址，可带端口）',
                      filled: true,
                      fillColor: AppPalette.iptvInputFill,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _userCtrl,
                    decoration: InputDecoration(
                      labelText: '用户名',
                      filled: true,
                      fillColor: AppPalette.iptvInputFill,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _passCtrl,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: '密码',
                      filled: true,
                      fillColor: AppPalette.iptvInputFill,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppPalette.iptvAccent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    onPressed: _loading ? null : _importXtream,
                    child: _loading
                        ? const CircularProgressIndicator(strokeWidth: 2)
                        : const Text(
                            '连接 Xtream 服务器',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                  ),
                ],
                const SizedBox(height: 22),
                const Text(
                  '已挂载订阅',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                if (widget.state.iptvSources.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text('还没有订阅，在上方添加 M3U 或 Xtream。',
                        style: TextStyle(color: AppPalette.textSecondary)),
                  ),
                ...widget.state.iptvSources.map(
                  (s) => Card(
                    color: AppPalette.iptvCard,
                    child: ListTile(
                      title: Text(s.name),
                      subtitle: Text(
                        '${s.type.toUpperCase()} · '
                        '${widget.state.iptvChannels.where((c) => c.sourceId == s.id).length} 个频道'
                        '${s.epgUrl.isNotEmpty ? ' · 带 EPG' : ''}',
                      ),
                      trailing: IconButton(
                        tooltip: '删除订阅及其频道',
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: Text('删除订阅「${s.name}」？'),
                              content: const Text('该订阅的频道会一并删除，重启也不会回来。'),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
                                FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('删除')),
                              ],
                            ),
                          );
                          if (ok == true) {
                            widget.state.removeIptvSource(s.id);
                            if (mounted) setState(() {});
                          }
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
