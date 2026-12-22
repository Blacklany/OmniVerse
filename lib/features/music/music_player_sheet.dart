import 'dart:ui';
import 'package:material_ui/material_ui.dart';
import '../../core/data/app_defaults.dart';
import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/theme/app_themes.dart';
import '../../widgets/shared_widgets.dart';

class MusicPlayerSheet extends StatefulWidget {
  const MusicPlayerSheet({super.key, required this.state});
  final AppState state;

  @override
  State<MusicPlayerSheet> createState() => _MusicPlayerSheetState();
}

class _MusicPlayerSheetState extends State<MusicPlayerSheet> {
  bool _showLyrics = false;

  String _fmt(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _openEqSheet(BuildContext context, MusicThemeTokens tokens) {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setEqState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.equalizer_rounded, color: tokens.accent),
                    const SizedBox(width: 8),
                    const Text(
                      '10 段均衡器预设',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: List.generate(AppDefaults.eqPresets.length, (i) {
                    final preset = AppDefaults.eqPresets[i];
                    return ChoiceChip(
                      label: Text(preset.name),
                      selected: widget.state.selectedEqPresetIndex == i,
                      selectedColor: tokens.accent,
                      labelStyle: TextStyle(
                        color: widget.state.selectedEqPresetIndex == i
                            ? tokens.onAccent
                            : Colors.white,
                        fontSize: 12,
                      ),
                      onSelected: (_) {
                        widget.state.applyEqPreset(i);
                        setEqState(() {});
                      },
                    );
                  }),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 140,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: List.generate(10, (i) {
                      const freqs = [
                        '31',
                        '62',
                        '125',
                        '250',
                        '500',
                        '1k',
                        '2k',
                        '4k',
                        '8k',
                        '16k',
                      ];
                      return Column(
                        children: [
                          Expanded(
                            child: RotatedBox(
                              quarterTurns: 3,
                              child: Slider(
                                min: -6,
                                max: 6,
                                activeColor: tokens.accent,
                                value: widget.state.eqBands[i],
                                onChanged: (v) {
                                  widget.state.updateEqBand(i, v);
                                  setEqState(() {});
                                },
                              ),
                            ),
                          ),
                          Text(
                            freqs[i],
                            style: const TextStyle(
                              fontSize: 10,
                              color: Colors.white54,
                            ),
                          ),
                        ],
                      );
                    }),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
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
            child: const Text('还没有播放的歌曲，先搜索一首歌播放。', style: TextStyle(color: Colors.white60)),
          );
        }
        final style = widget.state.musicUiStyle;
        final tokens = AppPalette.forMusicStyle(style);
        final liked = widget.state.likedTrackIds.contains(track.id);
        final maxSec = widget.state.musicDuration.inSeconds.clamp(1, 36000);
        final curSec = widget.state.musicPosition.inSeconds.clamp(0, maxSec);

        return Container(
          height: MediaQuery.of(context).size.height * 0.92,
          decoration: BoxDecoration(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: style == MusicUiStyle.tidal
                  ? [const Color(0xFF0A0A0C), Colors.black]
                  : [Color(track.paletteStart), tokens.background],
            ),
          ),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            child: BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: style == MusicUiStyle.appleMusic ? 30 : 0,
                sigmaY: style == MusicUiStyle.appleMusic ? 30 : 0,
              ),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 10, 24, 20),
                  child: Column(
                    children: [
                      Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white30,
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
                                    color: Colors.white.withValues(alpha: 0.65),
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
                          IconButton(
                            tooltip: '10 段均衡器',
                            onPressed: () => _openEqSheet(context, tokens),
                            icon: const Icon(Icons.equalizer_rounded),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Cover OR Synced Lyrics
                      Expanded(
                        child: _showLyrics
                            ? _buildLyricsView(track, tokens)
                            : Center(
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
                      ),
                      const SizedBox(height: 20),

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
                                    color: Colors.white.withValues(alpha: 0.72),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => widget.state.toggleLikeTrack(track.id),
                            icon: Icon(
                              liked
                                  ? Icons.favorite_rounded
                                  : Icons.favorite_border_rounded,
                              color: liked ? tokens.accent : Colors.white70,
                              size: 26,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          QualityBadge(
                            label: track.qualityBadge,
                            color: tokens.accent,
                            filled: style == MusicUiStyle.tidal,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${track.codec} · ${track.bitrateLabel}',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.white.withValues(alpha: 0.6),
                            ),
                          ),
                          const Spacer(),
                          if (track.isrc != null)
                            Text(
                              'ISRC ${track.isrc}',
                              style: TextStyle(
                                fontSize: 10,
                                color: Colors.white.withValues(alpha: 0.45),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),

                      if (widget.state.isResolvingTrack)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                              SizedBox(width: 8),
                              Text('正在取播放链接…', style: TextStyle(color: Colors.white60, fontSize: 12)),
                            ],
                          ),
                        )
                      else if (widget.state.musicError != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            widget.state.musicError!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.orangeAccent, fontSize: 12, height: 1.4),
                          ),
                        ),
                      // Progress slider
                      Slider(
                        activeColor: tokens.accent,
                        inactiveColor: Colors.white24,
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
                            style: const TextStyle(fontSize: 11, color: Colors.white60),
                          ),
                          Text(
                            _fmt(widget.state.musicDuration),
                            style: const TextStyle(fontSize: 11, color: Colors.white60),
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
                                  : Colors.white54,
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
                                  : Colors.white,
                              foregroundColor: Colors.black,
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
                              Icons.repeat_rounded,
                              color: widget.state.musicRepeat
                                  ? tokens.accent
                                  : Colors.white54,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Bottom Tools Row
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          TextButton.icon(
                            onPressed: () => setState(() => _showLyrics = !_showLyrics),
                            icon: Icon(
                              Icons.lyrics_rounded,
                              color: _showLyrics ? tokens.accent : Colors.white70,
                              size: 18,
                            ),
                            label: Text(
                              _showLyrics ? '显示封面' : '同步歌词',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => showSleepTimerSheet(context, widget.state),
                            icon: Icon(
                              Icons.bedtime_rounded,
                              color: widget.state.hasSleepTimer
                                  ? tokens.accent
                                  : Colors.white70,
                              size: 18,
                            ),
                            label: const Text('定时关闭', style: TextStyle(fontSize: 12)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildLyricsView(MusicTrack track, MusicThemeTokens tokens) {
    final lines = widget.state.currentLyrics.isNotEmpty ? widget.state.currentLyrics : track.lyrics;
    if (lines.isEmpty) {
      return Center(
        child: Text(
          '暂无歌词\n酷我/网易云歌词会自动拉取，没有就是这首歌暂无歌词',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white.withValues(alpha: 0.6)),
        ),
      );
    }
    final sec = widget.state.musicPosition.inSeconds;
    var activeIdx = 0;
    for (var i = 0; i < lines.length; i++) {
      if (sec >= lines[i].timestamp.inSeconds) activeIdx = i;
    }

    return ListView.builder(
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
                  fontSize: isActive ? 22 : 17,
                  fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                  color: isActive
                      ? Colors.white
                      : Colors.white.withValues(alpha: 0.35),
                ),
                child: Text(line.text),
              ),
              if (line.translation != null)
                Text(
                  line.translation!,
                  style: TextStyle(
                    fontSize: 13,
                    color: isActive
                        ? tokens.accentSoft.withValues(alpha: 0.9)
                        : Colors.white.withValues(alpha: 0.25),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
