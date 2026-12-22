import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import '../../core/models/media_models.dart';
import '../../core/services/app_state.dart';
import '../../core/services/subtitle_service.dart';
import '../../core/theme/app_themes.dart';

class VideoPlayerScreen extends StatefulWidget {
  const VideoPlayerScreen({
    super.key,
    required this.state,
    required this.title,
    required this.stream,
    required this.availableStreams,
    this.subtitle,
    this.availableSubtitles = const [],
    this.accentHex = 0xFFE50914,
  });

  final AppState state;
  final String title;
  final StremioStream stream;
  final List<StremioStream> availableStreams;
  final SubtitleItem? subtitle;
  final List<SubtitleItem> availableSubtitles;
  final int accentHex;

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  VideoPlayerController? _controller;
  bool _videoReady = false;
  bool _showControls = true;
  bool _locked = false;
  bool _isPlaying = true;
  double _speed = 1.0;
  Duration _position = Duration.zero;
  Duration _duration = const Duration(seconds: 90);
  Timer? _simTimer;
  late StremioStream _activeStream;
  SubtitleItem? _activeSubtitle;

  final List<String> _danmakuSamples = const [
    '画质太震撼了 4K HDR 质感拉满！',
    '中英双语字幕时间轴超准～',
    '这个转场帅炸了',
    'OmniVerse 星幕影院 YYDS',
    '杜比声场听感很立体',
  ];

  @override
  void initState() {
    super.initState();
    _activeStream = widget.stream;
    _activeSubtitle = widget.subtitle;
    _initStream(_activeStream);
  }

  Future<void> _initStream(StremioStream stream) async {
    _simTimer?.cancel();
    await _controller?.dispose();
    _controller = null;
    _videoReady = false;

    final url = stream.url;
    if (url != null && url.startsWith('http')) {
      try {
        final ctrl = VideoPlayerController.networkUrl(Uri.parse(url));
        _controller = ctrl;
        await ctrl.initialize().timeout(const Duration(seconds: 8));
        if (!mounted) return;
        ctrl.addListener(_onVideoTick);
        await ctrl.setPlaybackSpeed(_speed);
        await ctrl.play();
        setState(() {
          _videoReady = true;
          _isPlaying = true;
          if (ctrl.value.duration > Duration.zero) {
            _duration = ctrl.value.duration;
          }
        });
        return;
      } catch (_) {
        // Fallback to smooth subtitle/timeline preview if remote stream blocked
      }
    }

    _simTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted || !_isPlaying) return;
      setState(() {
        _position += Duration(milliseconds: (500 * _speed).round());
        if (_position >= _duration) _position = Duration.zero;
      });
    });
  }

  void _onVideoTick() {
    if (!mounted || _controller == null) return;
    final val = _controller!.value;
    setState(() {
      _position = val.position;
      if (val.duration > Duration.zero) _duration = val.duration;
      _isPlaying = val.isPlaying;
    });
  }

  @override
  void dispose() {
    _simTimer?.cancel();
    _controller?.removeListener(_onVideoTick);
    _controller?.dispose();
    super.dispose();
  }

  void _togglePlay() {
    if (_controller != null && _videoReady) {
      if (_controller!.value.isPlaying) {
        _controller!.pause();
      } else {
        _controller!.play();
      }
    } else {
      setState(() => _isPlaying = !_isPlaying);
    }
  }

  void _seek(Duration target) {
    setState(() => _position = target);
    if (_controller != null && _videoReady) {
      _controller!.seekTo(target);
    }
  }

  void _showSubtitleSettings() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final cfg = widget.state.subtitleStyle;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '字幕轨道与样式微调',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: const Text('关闭字幕'),
                        selected: _activeSubtitle == null,
                        onSelected: (_) {
                          setState(() => _activeSubtitle = null);
                          setModalState(() {});
                        },
                      ),
                      ...widget.availableSubtitles.map(
                        (s) => ChoiceChip(
                          label: Text(s.language),
                          selected: _activeSubtitle?.id == s.id,
                          onSelected: (_) {
                            setState(() => _activeSubtitle = s);
                            setModalState(() {});
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Text('字号'),
                      Expanded(
                        child: Slider(
                          value: cfg.fontSize,
                          min: 13,
                          max: 28,
                          onChanged: (v) {
                            widget.state.updateSubtitleStyle(
                              cfg.copyWith(fontSize: v),
                            );
                            setState(() {});
                            setModalState(() {});
                          },
                        ),
                      ),
                      Text('${cfg.fontSize.round()}'),
                    ],
                  ),
                  Row(
                    children: [
                      const Text('时间轴偏移'),
                      Expanded(
                        child: Slider(
                          value: cfg.offsetSeconds,
                          min: -5,
                          max: 5,
                          divisions: 20,
                          onChanged: (v) {
                            widget.state.updateSubtitleStyle(
                              cfg.copyWith(offsetSeconds: v),
                            );
                            setState(() {});
                            setModalState(() {});
                          },
                        ),
                      ),
                      Text('${cfg.offsetSeconds >= 0 ? '+' : ''}${cfg.offsetSeconds.toStringAsFixed(1)}s'),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('显示中英双语副字幕'),
                    value: cfg.showBilingual,
                    onChanged: (v) {
                      widget.state.updateSubtitleStyle(
                        cfg.copyWith(showBilingual: v),
                      );
                      setState(() {});
                      setModalState(() {});
                    },
                  ),
                ],
              ),
            ),
          );
        },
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
    final subCfg = widget.state.subtitleStyle;
    final activeCue = _activeSubtitle != null
        ? SubtitleService.activeCueAt(
            _activeSubtitle!.cues,
            Duration(seconds: _position.inSeconds % 34),
            subCfg.offsetSeconds,
          )
        : null;
    final totalMs = _duration.inMilliseconds.clamp(1, 99999999);
    final posMs = _position.inMilliseconds.clamp(0, totalMs);

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: () => setState(() => _showControls = !_showControls),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Video Surface
            if (_videoReady && _controller != null)
              Center(
                child: AspectRatio(
                  aspectRatio: _controller!.value.aspectRatio == 0
                      ? 16 / 9
                      : _controller!.value.aspectRatio,
                  child: VideoPlayer(_controller!),
                ),
              )
            else
              Container(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment.center,
                    radius: 1.1,
                    colors: [
                      Color(widget.accentHex).withValues(alpha: 0.35),
                      Colors.black,
                    ],
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.movie_filter_rounded,
                      color: Colors.white.withValues(alpha: 0.35),
                      size: 64,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '正在准备流媒体轨道 · ${_activeStream.quality}',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.68),
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      '（真机 iOS 可直接硬解 MP4 / HLS M3U8）',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.42),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),

            // Toggleable Danmaku Overlay
            if (widget.state.danmakuEnabled)
              Positioned(
                top: 90,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: _danmakuSamples.take(3).toList().asMap().entries.map(
                      (entry) {
                        final shift =
                            ((_position.inMilliseconds / 18) + entry.key * 130) %
                            360;
                        return Padding(
                          padding: EdgeInsets.only(right: shift, bottom: 8),
                          child: Text(
                            entry.value,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.72),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              shadows: const [
                                Shadow(color: Colors.black, blurRadius: 6),
                              ],
                            ),
                          ),
                        );
                      },
                    ).toList(),
                  ),
                ),
              ),

            // Subtitle Overlay
            if (activeCue != null)
              Positioned(
                left: 24,
                right: 24,
                bottom: _showControls ? 116 : subCfg.bottomOffset,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: subCfg.backgroundOpacity),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          activeCue.text,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Color(subCfg.textColorHex),
                            fontSize: subCfg.fontSize,
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                          ),
                        ),
                        if (subCfg.showBilingual &&
                            activeCue.secondaryText != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            activeCue.secondaryText!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.85),
                              fontSize: (subCfg.fontSize * 0.76).clamp(11, 20),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),

            // Player HUD Controls
            if (_showControls) ...[
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(8, 38, 12, 16),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.black87, Colors.transparent],
                    ),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.arrow_back_ios_new_rounded),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${_activeStream.addonName} · ${_activeStream.quality} ${_activeStream.codec}',
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.white.withValues(alpha: 0.65),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: '开关弹幕',
                        onPressed: () {
                          widget.state.toggleDanmaku();
                          setState(() {});
                        },
                        icon: Icon(
                          widget.state.danmakuEnabled
                              ? Icons.comment_rounded
                              : Icons.comments_disabled_outlined,
                          color: widget.state.danmakuEnabled
                              ? AppPalette.netflixRed
                              : Colors.white54,
                        ),
                      ),
                      IconButton(
                        tooltip: '锁定屏幕',
                        onPressed: () => setState(() => _locked = !_locked),
                        icon: Icon(
                          _locked ? Icons.lock_rounded : Icons.lock_open_rounded,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (!_locked)
                Center(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        iconSize: 38,
                        onPressed: () =>
                            _seek(_position - const Duration(seconds: 10)),
                        icon: const Icon(Icons.replay_10_rounded),
                      ),
                      const SizedBox(width: 24),
                      IconButton.filled(
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: Colors.black,
                          minimumSize: const Size(64, 64),
                        ),
                        onPressed: _togglePlay,
                        icon: Icon(
                          _isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          size: 38,
                        ),
                      ),
                      const SizedBox(width: 24),
                      IconButton(
                        iconSize: 38,
                        onPressed: () =>
                            _seek(_position + const Duration(seconds: 10)),
                        icon: const Icon(Icons.forward_10_rounded),
                      ),
                    ],
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 26),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [Colors.black87, Colors.transparent],
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          Text(_fmt(_position), style: const TextStyle(fontSize: 11.5)),
                          Expanded(
                            child: Slider(
                              activeColor: AppPalette.netflixRed,
                              value: posMs.toDouble(),
                              min: 0,
                              max: totalMs.toDouble(),
                              onChanged: (v) => _seek(Duration(milliseconds: v.round())),
                            ),
                          ),
                          Text(_fmt(_duration), style: const TextStyle(fontSize: 11.5)),
                        ],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          TextButton.icon(
                            onPressed: _showSubtitleSettings,
                            icon: const Icon(Icons.subtitles_rounded, size: 18),
                            label: Text(
                              _activeSubtitle?.language ?? '字幕关',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () {
                              const speeds = [0.75, 1.0, 1.25, 1.5, 2.0];
                              final next = speeds[
                                  (speeds.indexOf(_speed) + 1) % speeds.length];
                              setState(() => _speed = next);
                              _controller?.setPlaybackSpeed(next);
                            },
                            icon: const Icon(Icons.speed_rounded, size: 18),
                            label: Text('${_speed}x', style: const TextStyle(fontSize: 12)),
                          ),
                          if (widget.availableStreams.length > 1)
                            TextButton.icon(
                              onPressed: () {
                                final idx = widget.availableStreams.indexWhere(
                                  (s) => s.id == _activeStream.id,
                                );
                                final next = widget.availableStreams[
                                    (idx + 1) % widget.availableStreams.length];
                                setState(() => _activeStream = next);
                                _initStream(next);
                              },
                              icon: const Icon(Icons.high_quality_rounded, size: 18),
                              label: Text(
                                _activeStream.quality,
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
