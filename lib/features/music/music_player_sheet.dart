import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import '../../widgets/cached_artwork_image.dart';
import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/theme/app_themes.dart';
import '../../core/services/music_download_service.dart';
import '../../core/services/music_source_service.dart';
import '../../widgets/shared_widgets.dart';
import 'downloads_sheet.dart';
import 'music_download_actions.dart';

class MusicPlayerSheet extends StatefulWidget {
  const MusicPlayerSheet({super.key, required this.state});
  final AppState state;

  @override
  State<MusicPlayerSheet> createState() => _MusicPlayerSheetState();
}

class _MusicPlayerSheetState extends State<MusicPlayerSheet> {
  bool _showLyrics = false;
  final PageController _pageCtrl = PageController();

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  void _goPage(int page) {
    _pageCtrl.animateToPage(
      page,
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  /// Honest EQ status: just_audio ships AndroidEqualizer only;
  /// there is no Darwin (iOS) equalizer effect to attach, so we
  /// label it instead of faking sliders that do nothing.
  void _showEqualizerNote() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '均衡器',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Text(
                '当前播放引擎 just_audio 在 iOS 上没有可用的均衡器音效'
                '（官方只有 Android 的 AndroidEqualizer，iOS 侧无对应实现），'
                '所以这里不做假装能调的滑杆。\n\n'
                '想调音色可以用系统设置 → 音乐 → 均衡器（对系统音乐 App 生效），'
                '或耳机自带的 EQ；等播放引擎支持 iOS 音效后再接入真均衡器。',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.55,
                  color: AppPalette.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) {
        final track = widget.state.activeTrack;
        if (track == null) {
          return Container(
            height: MediaQuery.of(context).size.height * 0.5,
            alignment: Alignment.center,
            color: AppPalette.sheetBg,
            child: Text('还没有播放的歌曲，先搜索一首歌播放。', style: TextStyle(color: AppPalette.textSecondary)),
          );
        }
        final style = widget.state.musicUiStyle;
        final tokens = AppPalette.forMusicStyle(style);
        final liked = widget.state.likedTrackIds.contains(track.id);
        final maxSec = widget.state.musicDuration.inSeconds.clamp(1, 36000);
        final curSec = widget.state.musicPosition.inSeconds.clamp(0, maxSec);

        return Container(
          height: MediaQuery.of(context).size.height * 0.92,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: AppPalette.lightMode
                  ? [tokens.accent.withValues(alpha: 0.16), tokens.background]
                  : style == MusicUiStyle.tidal
                  ? [const Color(0xFF0A0A0C), Colors.black]
                  : [Color(track.paletteStart), tokens.background],
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Cover-art color wash: the artwork itself, heavily
              // blurred under a palette gradient.
              if (track.artworkUrl != null && track.artworkUrl!.isNotEmpty)
                ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(sigmaX: 48, sigmaY: 48),
                  child: CachedArtworkImage(
                    url: track.artworkUrl,
                    fit: BoxFit.cover,
                    cacheWidth: 300,
                    fallback: const SizedBox.shrink(),
                  ),
                ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(track.paletteStart).withValues(
                        alpha: AppPalette.lightMode ? 0.45 : 0.62,
                      ),
                      tokens.background.withValues(alpha: 0.88),
                      tokens.background,
                    ],
                    stops: const [0.0, 0.62, 1.0],
                  ),
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 10, 24, 20),
                  child: Column(
                    children: [
                      Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: AppPalette.dragHandle,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          IconButton(
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Icons.keyboard_arrow_down_rounded),
                          ),
                          Expanded(
                            child: Column(
                              children: [
                                Text(
                                  tokens.badgeLabel.toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 10,
                                    letterSpacing: 1.2,
                                    color: tokens.textSecondary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  track.sourcePluginName,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () {
                              const speeds = [0.75, 1.0, 1.25, 1.5, 2.0];
                              final next = speeds[
                                  (speeds.indexOf(widget.state.musicSpeed) + 1) %
                                      speeds.length];
                              widget.state.setMusicSpeed(next);
                            },
                            icon: const Icon(Icons.speed_rounded, size: 18),
                            label: Text(
                              '${widget.state.musicSpeed}x',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Cover <-> synced lyrics: swipe or tap the
                      // lyrics button below.
                      Expanded(
                        child: PageView(
                          controller: _pageCtrl,
                          onPageChanged: (i) =>
                              setState(() => _showLyrics = i == 1),
                          children: [
                            Center(
                              child: AspectRatio(
                                aspectRatio: 1,
                                child: ProceduralArtwork(
                                  title: track.title,
                                  subtitle: track.album,
                                  paletteStart: track.paletteStart,
                                  paletteEnd: track.paletteEnd,
                                  accentHex: tokens.accent.toARGB32(),
                                  icon: Icons.album_rounded,
                                  imageUrl: track.artworkUrl,
                                  borderRadius: style == MusicUiStyle.tidal
                                      ? 6
                                      : 20,
                                ),
                              ),
                            ),
                            _buildLyricsView(track, tokens),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var i = 0; i < 2; i++)
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 220),
                              margin: const EdgeInsets.symmetric(horizontal: 3),
                              width: (_showLyrics ? 1 : 0) == i ? 16 : 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: (_showLyrics ? 1 : 0) == i
                                    ? tokens.accent
                                    : tokens.textSecondary.withValues(
                                        alpha: 0.35,
                                      ),
                                borderRadius: BorderRadius.circular(99),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Track info & Fidelity badge
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 21,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${track.artist} · ${track.album}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => widget.state.toggleLikeTrackObject(track),
                            icon: Icon(
                              liked
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              color: liked ? tokens.accent : tokens.textSecondary,
                              size: 26,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          QualityBadge(
                            label: widget.state.actualQualityLabel.isEmpty
                                ? '音质 ${widget.state.musicQuality.label}'
                                : widget.state.actualQualityLabel,
                            color: tokens.accent,
                            filled: style == MusicUiStyle.tidal,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              widget.state.qualityNotice ??
                                  '所选音质：${widget.state.musicQuality.label}'
                                      '${widget.state.musicQuality == MusicQuality.auto ? '（最高可用）' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                color: widget.state.qualityNotice != null
                                    ? AppPalette.warningText
                                    : tokens.textSecondary,
                              ),
                            ),
                          ),
                          const Spacer(),
                          if (track.isrc != null)
                            Text(
                              'ISRC ${track.isrc}',
                              style: TextStyle(
                                fontSize: 10,
                                color: tokens.textSecondary,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      // Load hints are mutually exclusive and never show
                      // while actually playing.
                      if (widget.state.isResolvingTrack &&
                          !widget.state.isMusicPlaying)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                              const SizedBox(width: 8),
                              Text('正在取播放链接…', style: TextStyle(color: tokens.textSecondary, fontSize: 12)),
                            ],
                          ),
                        )
                      else if (widget.state.isBufferingMusic &&
                          !widget.state.isMusicPlaying)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                              const SizedBox(width: 8),
                              Text('缓冲中…', style: TextStyle(color: tokens.textSecondary, fontSize: 12)),
                            ],
                          ),
                        )
                      else if (widget.state.musicError != null &&
                          !widget.state.isMusicPlaying)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Flexible(
                                child: Text(
                                  widget.state.musicError!,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: AppPalette.warningText, fontSize: 12, height: 1.4),
                                ),
                              ),
                              TextButton(
                                onPressed: () =>
                                    widget.state.playTrack(track),
                                child: const Text('重试'),
                              ),
                            ],
                          ),
                        ),
                      // Progress slider
                      Slider(
                        activeColor: tokens.accent,
                        inactiveColor: AppPalette.trackFill,
                        value: curSec.toDouble(),
                        min: 0,
                        max: maxSec.toDouble(),
                        onChanged: (v) =>
                            widget.state.seekMusic(Duration(seconds: v.round())),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _fmt(widget.state.musicPosition),
                            style: TextStyle(fontSize: 11, color: tokens.textSecondary),
                          ),
                          Text(
                            _fmt(widget.state.musicDuration),
                            style: TextStyle(fontSize: 11, color: tokens.textSecondary),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Transport Controls
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          IconButton(
                            onPressed: widget.state.toggleMusicShuffle,
                            icon: Icon(
                              Icons.shuffle_rounded,
                              color: widget.state.musicShuffle
                                  ? tokens.accent
                                  : tokens.textSecondary,
                            ),
                          ),
                          IconButton(
                            iconSize: 36,
                            onPressed: widget.state.skipPreviousTrack,
                            icon: const Icon(Icons.skip_previous_rounded),
                          ),
                          IconButton.filled(
                            style: IconButton.styleFrom(
                              backgroundColor: style == MusicUiStyle.spotify
                                  ? tokens.accent
                                  : tokens.textPrimary,
                              foregroundColor: style == MusicUiStyle.spotify
                                  ? tokens.onAccent
                                  : tokens.background,
                              minimumSize: const Size(66, 66),
                            ),
                            onPressed: widget.state.toggleMusicPlayPause,
                            icon: Icon(
                              widget.state.isMusicPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 38,
                            ),
                          ),
                          IconButton(
                            iconSize: 36,
                            onPressed: widget.state.skipNextTrack,
                            icon: const Icon(Icons.skip_next_rounded),
                          ),
                          IconButton(
                            onPressed: widget.state.toggleMusicRepeat,
                            icon: Icon(
                              widget.state.musicRepeatMode ==
                                      MusicRepeatMode.one
                                  ? Icons.repeat_one_rounded
                                  : Icons.repeat_rounded,
                              color: widget.state.musicRepeat
                                  ? tokens.accent
                                  : tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Bottom Tools Row
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          TextButton.icon(
                            onPressed: () => _goPage(_showLyrics ? 0 : 1),
                            icon: Icon(
                              Icons.lyrics_rounded,
                              color: _showLyrics ? tokens.accent : tokens.textSecondary,
                              size: 18,
                            ),
                            label: Text(
                              _showLyrics ? '显示封面' : '同步歌词',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => _showQualityPicker(context),
                            icon: Icon(
                              Icons.high_quality_rounded,
                              color: tokens.accent,
                              size: 18,
                            ),
                            label: Text(
                              widget.state.musicQuality.label,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          _downloadButton(context, track, tokens),
                          TextButton.icon(
                            onPressed: _showEqualizerNote,
                            icon: Icon(
                              Icons.equalizer_rounded,
                              color: tokens.textSecondary,
                              size: 18,
                            ),
                            label: const Text('均衡器', style: TextStyle(fontSize: 12)),
                          ),
                          TextButton.icon(
                            onPressed: () => showSleepTimerSheet(context, widget.state),
                            icon: Icon(
                              Icons.bedtime_rounded,
                              color: widget.state.hasSleepTimer
                                  ? tokens.accent
                                  : tokens.textSecondary,
                              size: 18,
                            ),
                            label: const Text('定时关闭', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }


  void _showQualityPicker(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text('播放音质', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text('自动 = 从高到低尝试，拿到哪档播哪档；手动选档失败自动降档并提示。下载用同一档位。'),
            ),
            ...MusicQuality.values.map(
              (q) => ListTile(
                leading: Icon(
                  widget.state.musicQuality == q
                      ? Icons.check_circle_rounded
                      : Icons.circle_outlined,
                ),
                title: Text(q.label),
                subtitle: q == MusicQuality.auto
                    ? const Text('无损 FLAC → 320k → 192k → 128k')
                    : null,
                onTap: () {
                  Navigator.pop(ctx);
                  widget.state.setMusicQuality(q);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _downloadButton(
    BuildContext context,
    MusicTrack track,
    MusicThemeTokens tokens,
  ) {
    final status = widget.state.downloadStatusOf(track.id);
    final progress = widget.state.downloadProgress[track.id];
    final (icon, label) = switch (status) {
      TrackDownloadStatus.downloading => (
        Icons.downloading_rounded,
        progress == null ? '下载中' : '${(progress * 100).round()}%',
      ),
      TrackDownloadStatus.done => (Icons.download_done_rounded, '已下载'),
      TrackDownloadStatus.failed => (Icons.error_outline_rounded, '重试下载'),
      TrackDownloadStatus.idle => (Icons.download_rounded, '下载'),
    };
    return TextButton.icon(
      onPressed: status == TrackDownloadStatus.downloading
          ? null
          : status == TrackDownloadStatus.done
          ? () => showDownloadsSheet(context, widget.state)
          : () => downloadTrackAction(context, widget.state, track),
      onLongPress: () => showTrackDownloadMenu(context, widget.state, track),
      icon: Icon(
        icon,
        color: status == TrackDownloadStatus.done
            ? tokens.accent
            : tokens.textSecondary,
        size: 18,
      ),
      label: Text(label, style: const TextStyle(fontSize: 12)),
    );
  }

  Widget _buildLyricsView(MusicTrack track, MusicThemeTokens tokens) {
    final lines = widget.state.currentLyrics.isNotEmpty ? widget.state.currentLyrics : track.lyrics;
    if (lines.isEmpty) {
      return Center(
        child: Text(
          '暂无歌词\n酷我/网易云歌词会自动拉取，没有就是这首歌暂无歌词',
          textAlign: TextAlign.center,
          style: TextStyle(color: tokens.textSecondary),
        ),
      );
    }
    final sec = widget.state.musicPosition.inSeconds;
    var activeIdx = 0;
    for (var i = 0; i < lines.length; i++) {
      if (sec >= lines[i].timestamp.inSeconds) activeIdx = i;
    }

    final scale = widget.state.lyricFontScale;
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            IconButton(
              tooltip: '歌词字号减小',
              visualDensity: VisualDensity.compact,
              onPressed: scale <= 0.8
                  ? null
                  : () => widget.state.setLyricFontScale(scale - 0.1),
              icon: const Text('A-', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            ),
            Text(
              '${(scale * 100).round()}%',
              style: TextStyle(fontSize: 11, color: tokens.textSecondary),
            ),
            IconButton(
              tooltip: '歌词字号放大',
              visualDensity: VisualDensity.compact,
              onPressed: scale >= 1.5
                  ? null
                  : () => widget.state.setLyricFontScale(scale + 0.1),
              icon: const Text('A+', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
        Expanded(
          child: ListView.builder(
      itemCount: lines.length,
      itemBuilder: (_, i) {
        final line = lines[i];
        final isActive = i == activeIdx;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 220),
                style: TextStyle(
                  fontSize: (isActive ? 22 : 17) * scale,
                  fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                  color: isActive
                      ? tokens.textPrimary
                      : tokens.textSecondary.withValues(alpha: 0.6),
                ),
                child: Text(line.text),
              ),
              if (line.translation != null)
                Text(
                  line.translation!,
                  style: TextStyle(
                    fontSize: 13 * scale,
                    color: isActive
                        ? tokens.accentSoft.withValues(alpha: 0.9)
                        : tokens.textSecondary.withValues(alpha: 0.55),
                  ),
                ),
            ],
          ),
        );
      },
          ),
        ),
      ],
    );
  }
}
