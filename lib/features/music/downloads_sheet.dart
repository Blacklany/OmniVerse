import 'package:material_ui/material_ui.dart';

import '../../core/services/app_state.dart';
import '../../core/theme/app_themes.dart';
import '../../core/services/music_download_service.dart';
import 'music_download_actions.dart';
import 'music_player_sheet.dart';

String _sizeLabel(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '$bytes B';
}

String _dateLabel(int ms) {
  if (ms <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
}

void showDownloadsSheet(BuildContext context, AppState state) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppPalette.sheetBg,
    builder: (_) => DownloadsSheet(state: state),
  );
}

/// 已下载 list: every file in Documents/OmniVerseMusic, including
/// downloads from older versions. Play / share / delete / clear all.
class DownloadsSheet extends StatefulWidget {
  const DownloadsSheet({super.key, required this.state});

  final AppState state;

  @override
  State<DownloadsSheet> createState() => _DownloadsSheetState();
}

class _DownloadsSheetState extends State<DownloadsSheet> {
  bool _scanning = true;

  @override
  void initState() {
    super.initState();
    widget.state.refreshDownloads().whenComplete(() {
      if (mounted) setState(() => _scanning = false);
    });
  }

  Future<void> _play(DownloadedTrack record) async {
    final ok = await widget.state.playDownloaded(record);
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.state.musicError ?? '播放失败')),
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => MusicPlayerSheet(state: widget.state),
    );
  }

  Future<void> _confirmClear(int count) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空已下载'),
        content: Text('删除全部 $count 首下载文件？此操作不可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('全部删除', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (yes == true) await widget.state.clearAllDownloads();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.state,
      builder: (context, _) {
        final list = widget.state.downloadedList;
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.82,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 12, 4),
                  child: Row(
                    children: [
                      const Text(
                        '已下载',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '${list.length} 首 · ${_sizeLabel(widget.state.downloadedTotalBytes)}',
                        style: TextStyle(color: AppPalette.textSecondary),
                      ),
                      const Spacer(),
                      if (list.isNotEmpty)
                        TextButton.icon(
                          onPressed: () => _confirmClear(list.length),
                          icon: const Icon(
                            Icons.delete_sweep_rounded,
                            size: 17,
                            color: Colors.redAccent,
                          ),
                          label: const Text(
                            '清空',
                            style: TextStyle(color: Colors.redAccent),
                          ),
                        ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: Text(
                    '文件保存在 App 文档目录，在「文件」App → 我的 iPhone → OmniVerse → OmniVerseMusic 里也能找到，可离线播放。',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.45,
                      color: AppPalette.textSecondary,
                    ),
                  ),
                ),
                Divider(height: 1, color: AppPalette.hairline),
                Expanded(
                  child: _scanning && list.isEmpty
                      ? const Center(child: CircularProgressIndicator())
                      : list.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              '还没有下载的音乐。在歌曲上长按或点下载按钮，下载后会出现在这里。',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: AppPalette.textSecondary),
                            ),
                          ),
                        )
                      : ListView.separated(
                          itemCount: list.length,
                          separatorBuilder: (_, _) => Divider(
                            height: 1,
                            indent: 20,
                            color: AppPalette.hairline,
                          ),
                          itemBuilder: (context, i) {
                            final d = list[i];
                            final meta = [
                              if (d.artist.isNotEmpty) d.artist,
                              _sizeLabel(d.bytes),
                              if (d.format.isNotEmpty) d.format,
                              if (d.qualityLabel.isNotEmpty &&
                                  d.qualityLabel.toUpperCase() != d.format)
                                d.qualityLabel,
                              _dateLabel(d.downloadedAtMs),
                            ].where((e) => e.isNotEmpty).join(' · ');
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 4,
                              ),
                              leading: CircleAvatar(
                                backgroundColor: AppPalette.trackFill,
                                child: Icon(
                                  widget.state.activeTrack?.id == d.trackId &&
                                          widget.state.isMusicPlaying
                                      ? Icons.equalizer_rounded
                                      : Icons.music_note_rounded,
                                  color: AppPalette.textSecondary,
                                ),
                              ),
                              title: Text(
                                d.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                meta,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppPalette.textSecondary,
                                ),
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: '播放',
                                    icon: const Icon(
                                      Icons.play_circle_fill_rounded,
                                    ),
                                    onPressed: () => _play(d),
                                  ),
                                  IconButton(
                                    tooltip: '分享',
                                    icon: const Icon(Icons.ios_share_rounded),
                                    onPressed: () => shareDownloadedTrack(
                                      context,
                                      widget.state,
                                      d,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: '删除',
                                    icon: const Icon(
                                      Icons.delete_outline_rounded,
                                      color: Colors.redAccent,
                                    ),
                                    onPressed: () async {
                                      await widget.state.deleteDownload(
                                        d.trackId,
                                      );
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(
                                            content: Text('已删除「${d.title}」'),
                                          ),
                                        );
                                      }
                                    },
                                  ),
                                ],
                              ),
                              onTap: () => _play(d),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
