import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/services/music_download_service.dart';

void _toast(BuildContext context, String msg) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(msg), duration: const Duration(seconds: 5)),
  );
}

Rect? _shareOrigin(BuildContext context) {
  final box = context.findRenderObject() as RenderBox?;
  if (box == null || !box.hasSize) return null;
  return box.localToGlobal(Offset.zero) & box.size;
}

/// Shares an already-downloaded file via the iOS share sheet
/// (save to Files, send to other apps, AirDrop...).
Future<void> shareDownloadedTrack(
  BuildContext context,
  AppState state,
  DownloadedTrack record,
) async {
  final file = await state.musicDownloadService.fileFor(record);
  if (!await file.exists()) {
    if (context.mounted) _toast(context, '下载文件已不存在，请重新下载');
    return;
  }
  if (!context.mounted) return;
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path)],
      subject: '${record.title} - ${record.artist}',
      sharePositionOrigin: _shareOrigin(context),
    ),
  );
}

/// Download (at the selected quality) then immediately open the share
/// sheet. Already-downloaded tracks share directly without re-fetching.
Future<void> downloadAndShareTrack(
  BuildContext context,
  AppState state,
  MusicTrack track,
) async {
  final existing = state.downloadedTracks[track.id];
  if (existing != null) {
    await shareDownloadedTrack(context, state, existing);
    return;
  }
  _toast(context, '正在下载「${track.title}」（${state.musicQuality.label}）…');
  final record = await state.downloadTrack(track);
  if (!context.mounted) return;
  if (record == null) {
    _toast(context, state.downloadErrors[track.id] ?? '下载失败');
    return;
  }
  _toast(context, '下载完成（${record.qualityLabel}），打开分享面板…');
  await shareDownloadedTrack(context, state, record);
}

/// Long-press / more menu for a track row.
void showTrackDownloadMenu(
  BuildContext context,
  AppState state,
  MusicTrack track,
) {
  final record = state.downloadedTracks[track.id];
  final status = state.downloadStatusOf(track.id);
  showModalBottomSheet<void>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(
              track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              record != null
                  ? '已下载 · ${record.qualityLabel} · '
                        '${(record.bytes / 1024 / 1024).toStringAsFixed(1)} MB'
                  : status == TrackDownloadStatus.downloading
                  ? '下载中…'
                  : '未下载 · 当前音质 ${state.musicQuality.label}',
            ),
          ),
          if (record == null)
            ListTile(
              leading: const Icon(Icons.download_rounded),
              title: const Text('下载并分享'),
              subtitle: const Text('按当前选定音质下载，完成后直接弹分享面板'),
              onTap: () {
                Navigator.pop(ctx);
                downloadAndShareTrack(context, state, track);
              },
            ),
          if (record != null) ...[
            ListTile(
              leading: const Icon(Icons.ios_share_rounded),
              title: const Text('分享已下载文件'),
              onTap: () {
                Navigator.pop(ctx);
                shareDownloadedTrack(context, state, record);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded),
              title: const Text('删除下载'),
              onTap: () async {
                Navigator.pop(ctx);
                await state.deleteDownload(track.id);
                if (context.mounted) _toast(context, '已删除下载文件');
              },
            ),
          ],
        ],
      ),
    ),
  );
}
