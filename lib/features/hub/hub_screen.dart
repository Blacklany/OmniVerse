import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/models/media_models.dart';
import '../../core/responsive.dart';
import '../../core/services/app_state.dart';
import '../../core/services/p2p_cache_service.dart';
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

  Future<bool> _confirmRestore(
    BuildContext context,
    BackupData data,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('覆盖恢复？'),
        content: SingleChildScrollView(
          child: Text(
            '备份版本 ${data.version ?? '旧版（未标注）'}，共 ${data.totalCount} 项，'
            '将覆盖当前对应数据（备份中没有/为空的类别保持不变）：\n\n'
            '${data.summaryLines.join('\n')}',
            style: const TextStyle(height: 1.55, fontSize: 13),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('覆盖恢复'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  void _showBackupSheet(BuildContext context) {
    final importCtrl = TextEditingController();
    final davUrlCtrl = TextEditingController(text: state.webDavUrl);
    final davUserCtrl = TextEditingController(text: state.webDavUser);
    final davPassCtrl = TextEditingController();
    var busy = false;
    var busyLabel = '';
    var includeBookContent = false;
    var includeEpg = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> runBusy(
            String label,
            Future<void> Function() task,
          ) async {
            if (busy) return;
            setSheetState(() {
              busy = true;
              busyLabel = label;
            });
            try {
              await task();
            } finally {
              if (ctx.mounted) {
                setSheetState(() {
                  busy = false;
                  busyLabel = '';
                });
              }
            }
          }

          void toast(String msg) {
            if (context.mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(msg)));
            }
          }

          return SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.85,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              children: [
                const Text(
                  '配置备份 & WebDAV 同步中心',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  '导出/恢复插件、字幕库、歌单与收藏、书源与书架、IPTV、TVBox、历史与偏好设置。'
                  '默认不含书籍正文与 EPG（体积大、可重新拉取）；书架与阅读进度始终包含在备份中。备份含你填的插件配置与账号信息，请勿公开分享。'
                  '${state.lastBackupAt == null ? '本机还没有备份记录。' : '上次备份：${state.lastBackupAt!.year}-${state.lastBackupAt!.month.toString().padLeft(2, '0')}-${state.lastBackupAt!.day.toString().padLeft(2, '0')} ${state.lastBackupAt!.hour.toString().padLeft(2, '0')}:${state.lastBackupAt!.minute.toString().padLeft(2, '0')}。'}',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppPalette.textSecondary,
                  ),
                ),
                if (busy) ...[
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 10),
                      Text(busyLabel, style: const TextStyle(fontSize: 12.5)),
                    ],
                  ),
                ],
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('包含书籍正文', style: TextStyle(fontSize: 13.5)),
                  subtitle: const Text(
                    '关：只备目录与进度，正文恢复后重新拉取',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  value: includeBookContent,
                  onChanged: busy
                      ? null
                      : (v) => setSheetState(() => includeBookContent = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('包含 EPG 节目单', style: TextStyle(fontSize: 13.5)),
                  subtitle: const Text(
                    '关：只备频道，节目单恢复后重新拉取',
                    style: TextStyle(fontSize: 11.5),
                  ),
                  value: includeEpg,
                  onChanged: busy
                      ? null
                      : (v) => setSheetState(() => includeEpg = v),
                ),
                FilledButton.icon(
                  onPressed: busy
                      ? null
                      : () => runBusy('正在生成备份…', () async {
                          final json = await state.exportBackupJsonAsync(
                            includeBookContent: includeBookContent,
                            includeEpg: includeEpg,
                          );
                          await Clipboard.setData(ClipboardData(text: json));
                          state.markBackupDone();
                          toast(
                            '已复制 JSON 备份到剪贴板（${(json.length / 1024).toStringAsFixed(0)} KB）',
                          );
                        }),
                  icon: const Icon(Icons.copy_all_rounded),
                  label: const Text('一键复制全部配置 JSON'),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: importCtrl,
                  maxLines: 4,
                  enabled: !busy,
                  decoration: InputDecoration(
                    hintText: '粘贴先前导出的 OmniVerse JSON 备份以恢复…',
                    filled: true,
                    fillColor: AppPalette.inputFill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () => runBusy('正在校验备份…', () async {
                          try {
                            final data = await state.previewBackupJson(
                              importCtrl.text,
                            );
                            if (!ctx.mounted) return;
                            if (!await _confirmRestore(ctx, data)) return;
                            setSheetState(() => busyLabel = '正在恢复并保存…');
                            final result = await state.applyBackup(data);
                            if (ctx.mounted) Navigator.pop(ctx);
                            toast(
                              '恢复成功，已同步 ${result.count} 项'
                              '${result.dropped > 0 ? '，过滤丢弃 ${result.dropped} 项无效数据' : ''}',
                            );
                          } catch (e) {
                            toast('$e'.replaceFirst('FormatException: ', ''));
                          }
                        }),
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
                  enabled: !busy,
                  decoration: const InputDecoration(
                    labelText: 'WebDAV 地址',
                    hintText: '你的 WebDAV 目录地址',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: davUserCtrl,
                  enabled: !busy,
                  decoration: const InputDecoration(labelText: '账号'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: davPassCtrl,
                  enabled: !busy,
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
                        onPressed: busy
                            ? null
                            : () {
                                state.updateWebDav(
                                  davUrlCtrl.text,
                                  davUserCtrl.text,
                                );
                                toast('已保存 WebDAV 地址与账号');
                              },
                        child: const Text('保存设置'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: busy
                            ? null
                            : () => runBusy('正在上传备份到 WebDAV…', () async {
                                state.updateWebDav(
                                  davUrlCtrl.text,
                                  davUserCtrl.text,
                                );
                                try {
                                  await state.uploadBackupToWebDav(
                                    davPassCtrl.text,
                                    includeBookContent: includeBookContent,
                                    includeEpg: includeEpg,
                                  );
                                  toast('备份已上传到 WebDAV');
                                } catch (e) {
                                  toast(
                                    '$e'.replaceFirst('Exception: ', ''),
                                  );
                                }
                              }),
                        icon: const Icon(
                          Icons.cloud_upload_rounded,
                          size: 17,
                        ),
                        label: const Text('上传备份'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () => runBusy('正在从 WebDAV 下载校验…', () async {
                                state.updateWebDav(
                                  davUrlCtrl.text,
                                  davUserCtrl.text,
                                );
                                try {
                                  final data = await state
                                      .downloadBackupFromWebDav(
                                        davPassCtrl.text,
                                      );
                                  if (!ctx.mounted) return;
                                  if (!await _confirmRestore(ctx, data)) {
                                    return;
                                  }
                                  setSheetState(
                                    () => busyLabel = '正在恢复并保存…',
                                  );
                                  final result = await state.applyBackup(
                                    data,
                                  );
                                  if (ctx.mounted) Navigator.pop(ctx);
                                  toast(
                                    '已从 WebDAV 恢复 ${result.count} 项'
                                    '${result.dropped > 0 ? '，过滤丢弃 ${result.dropped} 项' : ''}',
                                  );
                                } catch (e) {
                                  toast(
                                    '$e'
                                        .replaceFirst('Exception: ', '')
                                        .replaceFirst('FormatException: ', ''),
                                  );
                                }
                              }),
                        icon: const Icon(
                          Icons.cloud_download_rounded,
                          size: 17,
                        ),
                        label: const Text('下载恢复'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showSettingsSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => ListenableBuilder(
        listenable: state,
        builder: (ctx, _) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '设置',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    state.themeMode == AppThemeMode.system
                        ? Icons.brightness_auto_rounded
                        : state.isLightTheme
                        ? Icons.light_mode_rounded
                        : Icons.dark_mode_rounded,
                  ),
                  title: const Text('外观'),
                  subtitle: Text(
                    state.themeMode == AppThemeMode.system
                        ? '跟随系统（当前系统为${state.isLightTheme ? '浅色' : '深色'}）'
                        : '当前：${state.themeMode.label}（全 App 背景/导航生效）',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SegmentedButton<AppThemeMode>(
                    segments: [
                      for (final m in AppThemeMode.values)
                        ButtonSegment(value: m, label: Text(m.label)),
                    ],
                    selected: {state.themeMode},
                    onSelectionChanged: (sel) =>
                        state.setThemeMode(sel.first),
                  ),
                ),
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.cloud_outlined),
                  title: Text('iCloud 同步'),
                  subtitle: Text(
                    '未启用：iCloud 需要 App ID 开通 iCloud 能力并写入 entitlements，'
                    '共享证书签名通常不带这个能力，硬加会导致签名/安装失败。'
                    '跨设备同步请用下方 WebDAV / JSON 备份（含书架分组、片头片尾与外观设置）。',
                    style: TextStyle(height: 1.5, fontSize: 12),
                  ),
                ),
                const Divider(),
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.storage_rounded),
                  title: Text('P2P 边下边播缓存'),
                  subtitle: Text(
                    '存放在系统临时目录的 omniverse_p2p 子目录；退出播放自动删除，'
                    '强杀残留会在下次启动时清理。与已下载音乐（文档目录，永久保留）无关。',
                    style: TextStyle(height: 1.5, fontSize: 12),
                  ),
                ),
                FutureBuilder<int>(
                  future: state.p2pCacheService.sizeBytes(),
                  builder: (context, snap) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      snap.hasData
                          ? '当前占用 ${P2pCacheService.formatBytes(snap.data!)}'
                              ' / 上限 ${state.p2pCacheLimitMb >= 1024 ? '${state.p2pCacheLimitMb ~/ 1024}GB' : '${state.p2pCacheLimitMb}MB'}'
                          : '正在统计缓存占用…',
                      style: const TextStyle(fontSize: 13.5),
                    ),
                    trailing: OutlinedButton.icon(
                      onPressed: () async {
                        final freed = await state.p2pCacheService.clear();
                        state.setP2pCacheLimitMb(state.p2pCacheLimitMb);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                '已清理 P2P 缓存 ${P2pCacheService.formatBytes(freed)}'
                                '（播放中请勿清理当前影片缓存）',
                              ),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.cleaning_services_rounded, size: 16),
                      label: const Text('清理缓存'),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      const Text('缓存上限', style: TextStyle(fontSize: 13.5)),
                      const SizedBox(width: 12),
                      for (final mb in const [500, 1024, 2048])
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(mb >= 1024 ? '${mb ~/ 1024}GB' : '${mb}MB'),
                            selected: state.p2pCacheLimitMb == mb,
                            onSelected: (_) => state.setP2pCacheLimitMb(mb),
                          ),
                        ),
                    ],
                  ),
                ),
                const Divider(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.sync_rounded),
                  title: const Text('Trakt 同步'),
                  subtitle: Text(
                    state.traktClientId.isEmpty
                        ? '未配置：Trakt 同步需要你自己的 API Client ID（免费申请），点这里填'
                        : '已填 Client ID（${state.traktClientId.length} 位）；OAuth 授权与观看同步下一版接入',
                    style: const TextStyle(height: 1.5, fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                  onTap: () => _showTraktDialog(context),
                ),
                const Divider(),
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.info_outline_rounded),
                  title: Text('OmniVerse'),
                  subtitle: Text(
                    '版本 ${AppState.appVersion} (${AppState.appBuildNumber})\n'
                    '影视 / 音乐 / 小说 / IPTV 四合一：Stremio 与 TVBox 线路、'
                    '酷我/网易云音乐、Legado 书源、M3U/Xtream 直播，'
                    'P2P 边下边播与 WebDAV 备份。',
                    style: TextStyle(height: 1.5, fontSize: 12),
                  ),
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.code_rounded),
                  title: const Text('项目主页'),
                  subtitle: const Text('github.com/Blacklany/OmniVerse'),
                  trailing: const Icon(Icons.open_in_new_rounded, size: 16),
                  onTap: () async {
                    final uri = Uri.parse(
                      'https://github.com/Blacklany/OmniVerse',
                    );
                    var opened = false;
                    try {
                      opened = await launchUrl(
                        uri,
                        mode: LaunchMode.externalApplication,
                      );
                    } catch (_) {
                      opened = false;
                    }
                    if (!opened) {
                      await Clipboard.setData(
                        ClipboardData(text: uri.toString()),
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('无法打开浏览器，项目链接已复制'),
                          ),
                        );
                      }
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showTraktDialog(BuildContext context) async {
    final ctrl = TextEditingController(text: state.traktClientId);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Trakt 同步'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Trakt 的 OAuth 需要每个应用自备 API 凭据，OmniVerse 不内置共享 key。'
                '免费申请：浏览器打开 trakt.tv/oauth/applications，登录后 New Application，'
                'Redirect URI 填 urn:ietf:wg:oauth:2.0:oob，保存后把 Client ID 粘到下面。'
                '本版先保存 Client ID；OAuth 设备码授权与观看记录同步在下一版接入，填好后无需再填。',
                style: TextStyle(height: 1.6, fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                decoration: const InputDecoration(
                  labelText: 'Trakt Client ID',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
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
    );
    if (saved == true) {
      state.setTraktClientId(ctrl.text);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Trakt Client ID 已保存')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppPalette.cinemaBg,
      body: responsiveBody(CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: AppPalette.cinemaBg,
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
              padding: EdgeInsets.fromLTRB(
                16,
                4,
                16,
                shellBottomContentInset(context, state),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Real accumulated stats card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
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
                            Flexible(
                              child: QualityBadge(
                                label: 'OMNIVERSE REWIND · 2026',
                                color: Color(0xFFC4B5FD),
                                filled: true,
                              ),
                            ),
                            SizedBox(width: 8),
                            Icon(Icons.auto_awesome_rounded,
                                color: Colors.amber, size: 20),
                          ],
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          '你的跨媒体时光机',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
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
                        const SizedBox(height: 12),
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
                  const SizedBox(height: 16),

                  // Unified Continue Across All 4 Media Types
                  Row(
                    children: [
                      const Text(
                        '跨媒体最近继续',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(),
                      if (state.history.isNotEmpty)
                        TextButton.icon(
                          onPressed: () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('清空最近继续？'),
                                content: const Text(
                                  '将删除全部播放/阅读历史记录（书架、收藏不受影响）。',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(ctx, false),
                                    child: const Text('取消'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.pop(ctx, true),
                                    child: const Text('清空'),
                                  ),
                                ],
                              ),
                            );
                            if (ok == true) state.clearHistory();
                          },
                          icon: const Icon(
                            Icons.delete_sweep_rounded,
                            size: 16,
                          ),
                          label: const Text('清空'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (state.history.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Text('还没有使用记录。看一部片、听一首歌或读一章后会出现在这里。',
                          style: TextStyle(color: AppPalette.textSecondary, height: 1.5)),
                    ),
                  ...state.dedupedHistory.take(4).map(
                    (h) => Card(
                      color: AppPalette.card,
                      margin: const EdgeInsets.only(bottom: 6),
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
                            color: AppPalette.textSecondary,
                          ),
                        ),
                        trailing: IconButton(
                          tooltip: '删除这条记录',
                          icon: Icon(
                            Icons.close_rounded,
                            size: 17,
                            color: AppPalette.textSecondary,
                          ),
                          onPressed: () => state.removeHistoryItem(h),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Creative Bonus Tools (compact list rows)
                  const Text(
                    '创意工具与生态设置',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    decoration: BoxDecoration(
                      color: AppPalette.card,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppPalette.hairline),
                    ),
                    child: Column(
                      children: [
                      _toolCard(
                                              icon: Icons.cloud_sync_rounded,
                                              color: const Color(0xFF38BDF8),
                                              title: 'WebDAV / JSON 备份',
                                              subtitle: '一键同步插件与书源',
                                              onTap: () => _showBackupSheet(context),
                                            ),
                      const Divider(height: 1, indent: 62),
                      _toolCard(
                                              icon: Icons.bedtime_rounded,
                                              color: const Color(0xFFA78BFA),
                                              title: '全局睡眠定时',
                                              subtitle: state.hasSleepTimer
                                                  ? '剩余 ${(state.sleepTimerRemainingSeconds / 60).ceil()} 分钟'
                                                  : '音乐 / 听书自动暂停',
                                              onTap: () => showSleepTimerSheet(context, state),
                                            ),
                      const Divider(height: 1, indent: 62),
                      _toolCard(
                                              icon: Icons.search_rounded,
                                              color: const Color(0xFF1DB954),
                                              title: '跨媒体全局搜索',
                                              subtitle: '影视/音乐/小说/直播',
                                              onTap: onOpenSearch,
                                            ),
                      const Divider(height: 1, indent: 62),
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
                      const Divider(height: 1, indent: 62),
                      _toolCard(
                                              icon: Icons.settings_rounded,
                                              color: const Color(0xFF34D399),
                                              title: '设置',
                                              subtitle: state.isLightTheme ? '浅色模式 · 关于' : '深色模式 · 关于',
                                              onTap: () => _showSettingsSheet(context),
                                            ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  Center(
                    child: Text(
                      'OmniVerse v${AppState.appVersion} (${AppState.appBuildNumber})',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        color: AppPalette.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      )),
    );
  }

  Widget _statBox(String value, String label, Color color) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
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
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              icon,
              color: AppPalette.lightMode
                  ? Color.lerp(color, Colors.black, 0.3)
                  : color,
              size: 19,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppPalette.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: AppPalette.textSecondary,
          ),
        ],
      ),
    ),
  );
}
