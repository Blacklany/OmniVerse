import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/theme/app_themes.dart';
import '../../widgets/shared_widgets.dart';

class HubScreen extends StatelessWidget {
  const HubScreen({
    super.key,
    required this.state,
    required this.onOpenSearch,
    required this.onNavigate,
  });

  final AppState state;
  final VoidCallback onOpenSearch;
  final void Function(AppSection) onNavigate;

  void _showBackupSheet(BuildContext context) {
    final importCtrl = TextEditingController();
    final davUrlCtrl = TextEditingController(text: state.webDavUrl);
    final davUserCtrl = TextEditingController(text: state.webDavUser);
    final davPassCtrl = TextEditingController();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(context).size.height * 0.85,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            const Text(
              '配置备份 & WebDAV 同步中心',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              '导出/恢复 Stremio 插件、字幕库、音乐插件与歌单、Legado 书源、书架与 IPTV 订阅。备份含你填的插件配置，请勿公开分享。',
              style: TextStyle(
                fontSize: 12,
                color: Colors.white.withValues(alpha: 0.65),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: state.exportBackupJson()));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已复制完整 JSON 备份包到剪贴板')),
                );
              },
              icon: const Icon(Icons.copy_all_rounded),
              label: const Text('一键复制全部配置 JSON'),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: importCtrl,
              maxLines: 4,
              decoration: InputDecoration(
                hintText: '粘贴先前导出的 OmniVerse JSON 备份以恢复…',
                filled: true,
                fillColor: const Color(0xFF1F1F28),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () {
                try {
                  final count = state.importBackupJson(importCtrl.text);
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('恢复成功，已同步 $count 项源与插件')),
                  );
                } catch (e) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('JSON 解析失败：$e')),
                  );
                }
              },
              icon: const Icon(Icons.restore_rounded),
              label: const Text('从 JSON 恢复全部配置'),
            ),
            const Divider(height: 32),
            const Text(
              'WebDAV 云端同步（支持坚果云 / Alist / Nextcloud）',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: davUrlCtrl,
              decoration: const InputDecoration(
                labelText: 'WebDAV 地址',
                hintText: '你的 WebDAV 目录地址',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: davUserCtrl,
              decoration: const InputDecoration(labelText: '账号'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: davPassCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: '密码（不保存，每次同步时填写）',
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonal(
                    onPressed: () {
                      state.updateWebDav(davUrlCtrl.text, davUserCtrl.text);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已保存 WebDAV 地址与账号')),
                      );
                    },
                    child: const Text('保存设置'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () async {
                      state.updateWebDav(davUrlCtrl.text, davUserCtrl.text);
                      try {
                        await state.uploadBackupToWebDav(davPassCtrl.text);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('备份已上传到 WebDAV')),
                          );
                        }
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('$e')),
                          );
                        }
                      }
                    },
                    icon: const Icon(Icons.cloud_upload_rounded, size: 17),
                    label: const Text('上传备份'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      state.updateWebDav(davUrlCtrl.text, davUserCtrl.text);
                      try {
                        final n = await state.downloadBackupFromWebDav(
                          davPassCtrl.text,
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('已从 WebDAV 恢复 $n 项')),
                          );
                        }
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('$e')),
                          );
                        }
                      }
                    },
                    icon: const Icon(Icons.cloud_download_rounded, size: 17),
                    label: const Text('下载恢复'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0B10),
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: const Color(0xFF0B0B10).withValues(alpha: 0.94),
            title: const Text(
              '星幕中枢 · Hub',
              style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
            ),
            actions: [
              IconButton(
                tooltip: '睡眠定时',
                onPressed: () => showSleepTimerSheet(context, state),
                icon: const Icon(Icons.bedtime_rounded),
              ),
              IconButton(
                tooltip: '全局搜索',
                onPressed: onOpenSearch,
                icon: const Icon(Icons.search_rounded),
              ),
            ],
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 110),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Real accumulated stats card
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color(0xFF4C1D95),
                          Color(0xFF1E1B4B),
                          Color(0xFF0F172A),
                        ],
                      ),
                      border: Border.all(
                        color: AppPalette.hubAccent.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Row(
                          children: [
                            QualityBadge(
                              label: 'OMNIVERSE REWIND · 2026',
                              color: Color(0xFFC4B5FD),
                              filled: true,
                            ),
                            Spacer(),
                            Icon(Icons.auto_awesome_rounded, color: Colors.amber),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          '你的跨媒体时光机',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '从 0 开始按真实使用累计：听歌、观影与阅读',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.white.withValues(alpha: 0.72),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            _statBox('${state.totalMusicMinutes}', '听歌分钟', const Color(0xFF1DB954)),
                            const SizedBox(width: 10),
                            _statBox('${state.totalVideoHours}', '观影小时', AppPalette.netflixRed),
                            const SizedBox(width: 10),
                            _statBox('${state.totalChaptersRead}', '已读章节', const Color(0xFFF59E0B)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),

                  // Unified Continue Across All 4 Media Types
                  const Text(
                    '跨媒体最近继续',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  if (state.history.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text('还没有使用记录。看一部片、听一首歌或读一章后会出现在这里。',
                          style: TextStyle(color: Colors.white60, height: 1.5)),
                    ),
                  ...state.history.take(4).map(
                    (h) => Card(
                      color: const Color(0xFF171720),
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        onTap: () => onNavigate(h.section),
                        leading: SizedBox(
                          width: 44,
                          height: 44,
                          child: ProceduralArtwork(
                            title: h.title,
                            paletteStart: h.paletteStart,
                            paletteEnd: h.paletteEnd,
                            showTitle: false,
                            icon: switch (h.section) {
                              AppSection.movies => Icons.movie_rounded,
                              AppSection.music => Icons.music_note_rounded,
                              AppSection.novels => Icons.menu_book_rounded,
                              AppSection.iptv => Icons.live_tv_rounded,
                              AppSection.hub => Icons.dashboard_rounded,
                            },
                          ),
                        ),
                        title: Text(
                          h.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          h.subtitle,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Colors.white.withValues(alpha: 0.6),
                          ),
                        ),
                        trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Creative Bonus Tools Grid
                  const Text(
                    '创意工具与生态设置',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 10),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.55,
                    children: [
                      _toolCard(
                        icon: Icons.cloud_sync_rounded,
                        color: const Color(0xFF38BDF8),
                        title: 'WebDAV / JSON 备份',
                        subtitle: '一键同步插件与书源',
                        onTap: () => _showBackupSheet(context),
                      ),
                      _toolCard(
                        icon: Icons.bedtime_rounded,
                        color: const Color(0xFFA78BFA),
                        title: '全局睡眠定时',
                        subtitle: state.hasSleepTimer
                            ? '剩余 ${(state.sleepTimerRemainingSeconds / 60).ceil()} 分钟'
                            : '音乐 / 听书自动暂停',
                        onTap: () => showSleepTimerSheet(context, state),
                      ),
                      _toolCard(
                        icon: Icons.search_rounded,
                        color: const Color(0xFF1DB954),
                        title: '跨媒体全局搜索',
                        subtitle: '影视/音乐/小说/直播',
                        onTap: onOpenSearch,
                      ),
                      _toolCard(
                        icon: Icons.restore_rounded,
                        color: AppPalette.netflixRed,
                        title: '恢复默认插件/音源',
                        subtitle: 'Cinemeta/Torrentio/酷我/网易云',
                        onTap: () {
                          final a = state.restoreDefaultStremioAddons();
                          final m = state.restoreDefaultMusicPlugins();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                (a + m) > 0
                                    ? '已恢复 $a 个影视插件、$m 个音源'
                                    : '默认插件与音源都在，无需恢复',
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),

                  // Offline Download Queue
                  Row(
                    children: [
                      const Text(
                        '下载任务',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${state.downloads.length} 项',
                        style: const TextStyle(color: Colors.white54, fontSize: 12),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (state.downloads.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 10),
                      child: Text('暂无下载任务。',
                          style: TextStyle(color: Colors.white60)),
                    ),
                  ...state.downloads.map(
                    (d) => Card(
                      color: const Color(0xFF171720),
                      margin: const EdgeInsets.only(bottom: 8),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    d.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                QualityBadge(
                                  label: d.formatLabel,
                                  color: d.status == 'completed'
                                      ? Colors.greenAccent
                                      : const Color(0xFF38BDF8),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                Expanded(
                                  child: LinearProgressIndicator(
                                    value: d.progress,
                                    minHeight: 4,
                                    backgroundColor: Colors.white12,
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      d.status == 'completed'
                                          ? Colors.greenAccent
                                          : const Color(0xFF38BDF8),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  d.sizeLabel,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Colors.white54,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 16),
                  Center(
                    child: Text(
                      'OmniVerse v1.0.1',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.white.withValues(alpha: 0.42),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statBox(String value, String label, Color color) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 20,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(fontSize: 11, color: Colors.white70),
          ),
        ],
      ),
    ),
  );

  Widget _toolCard({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) => InkWell(
    borderRadius: BorderRadius.circular(16),
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF171720),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Icon(icon, color: color, size: 22),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: Colors.white54),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
