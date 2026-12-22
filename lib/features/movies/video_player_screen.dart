import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import '../../core/models/media_models.dart';
import '../../core/orientation_policy.dart';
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
    this.httpHeaders = const {},
  });

  final AppState state;
  final String title;
  final StremioStream stream;
  final List<StremioStream> availableStreams;
  final SubtitleItem? subtitle;
  final List<SubtitleItem> availableSubtitles;
  final int accentHex;
  final Map<String, String> httpHeaders;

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
  Duration _duration = Duration.zero;
  late StremioStream _activeStream;
  SubtitleItem? _activeSubtitle;
  String? _error;
  bool _buffering = false;
  bool _landscape = true;
  int _generation = 0;
  DateTime? _playStartedAt;
  int _watchedSeconds = 0;

  @override
  void initState() {
    super.initState();
    _activeStream = widget.stream;
    _activeSubtitle = widget.subtitle;
    OrientationPolicy.lockLandscape();
    _initStream(_activeStream);
    if (_activeSubtitle != null) _loadSubtitleCues(_activeSubtitle!);
  }

  Future<void> _loadSubtitleCues(SubtitleItem item) async {
    if (item.cues.isNotEmpty) return;
    try {
      final cues = await widget.state.subtitleService.fetchCues(item);
      if (!mounted || _activeSubtitle?.id != item.id) return;
      setState(() => _activeSubtitle = item.copyWith(cues: cues));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('字幕下载失败，请换一条字幕')),
      );
    }
  }

  Future<void> _initStream(StremioStream stream) async {
    final generation = ++_generation;
    final old = _controller;
    _controller = null;
    old?.removeListener(_onVideoTick);
    await old?.dispose();
    if (!mounted) return;
    setState(() {
      _videoReady = false;
      _error = null;
      _position = Duration.zero;
      _duration = Duration.zero;
    });
    final url = stream.url;
    if (url == null || !url.startsWith('http')) {
      setState(() => _error = '这条线路没有可直连播放的地址，请换一条线路');
      return;
    }
    try {
      final ctrl = VideoPlayerController.networkUrl(
        Uri.parse(url),
        httpHeaders: widget.httpHeaders,
      );
      _controller = ctrl;
      await ctrl.initialize().timeout(const Duration(seconds: 20));
      if (!mounted || generation != _generation) {
        await ctrl.dispose();
        return;
      }
      ctrl.addListener(_onVideoTick);
      await ctrl.setPlaybackSpeed(_speed);
      await ctrl.play();
      _playStartedAt = DateTime.now();
      setState(() {
        _videoReady = true;
        _isPlaying = true;
        _duration = ctrl.value.duration;
      });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _videoReady = false;
        _isPlaying = false;
        _error = '播放失败：$e\n可点重试，或换一条线路（右下角画质按钮）';
      });
    }
  }

  void _onVideoTick() {
    if (!mounted || _controller == null) return;
    final val = _controller!.value;
    if (val.hasError && _error == null) {
      setState(() => _error = '播放出错：${val.errorDescription ?? '未知错误'}，可重试或换线路');
    }
    setState(() {
      _position = val.position;
      if (val.duration > Duration.zero) _duration = val.duration;
      _isPlaying = val.isPlaying;
      _buffering = val.isBuffering;
    });
  }

  void _toggleOrientation() {
    setState(() => _landscape = !_landscape);
    if (_landscape) {
      OrientationPolicy.lockLandscape();
    } else {
      OrientationPolicy.lockPortrait();
    }
  }

  @override
  void dispose() {
    OrientationPolicy.lockPortrait();
    if (_playStartedAt != null) {
      _watchedSeconds += DateTime.now().difference(_playStartedAt!).inSeconds;
    }
    widget.state.addVideoWatchSeconds(_watchedSeconds);
    _controller?.removeListener(_onVideoTick);
    _controller?.dispose();
    super.dispose();
  }

  void _togglePlay() {
    if (_controller == null || !_videoReady) return;
    if (_controller!.value.isPlaying) {
      _controller!.pause();
    } else {
      _controller!.play();
    }
  }

  void _seek(Duration target) {
    final clamped = target < Duration.zero
        ? Duration.zero
        : (_duration > Duration.zero && target > _duration ? _duration : target);
    setState(() => _position = clamped);
    if (_controller != null && _videoReady) {
      _controller!.seekTo(clamped);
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
                          label: Text('${s.language} · ${s.providerName}'),
                          selected: _activeSubtitle?.id == s.id,
                          onSelected: (_) {
                            setState(() => _activeSubtitle = s);
                            setModalState(() {});
                            _loadSubtitleCues(s);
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
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final subCfg = widget.state.subtitleStyle;
    final activeCue = _activeSubtitle != null
        ? SubtitleService.activeCueAt(
            _activeSubtitle!.cues,
            _position,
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
              // Fill the screen keeping the video's aspect ratio
              // (cover-fit, never stretched).
              SizedBox.expand(
                child: FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: _controller!.value.size.width == 0
                        ? 1280
                        : _controller!.value.size.width,
                    height: _controller!.value.size.height == 0
                        ? 720
                        : _controller!.value.size.height,
                    child: VideoPlayer(_controller!),
                  ),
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
                    if (_error == null) ...[
                      const CircularProgressIndicator(),
                      const SizedBox(height: 14),
                      Text(
                        '正在加载 ${_activeStream.quality} 线路…',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.68),
                          fontSize: 13,
                        ),
                      ),
                    ] else ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70, height: 1.5),
                        ),
                      ),
                      const SizedBox(height: 14),
                      ElevatedButton(
                        onPressed: () => _initStream(_activeStream),
                        child: const Text('重试'),
                      ),
                    ],
                  ],
                ),
              ),

            if (_buffering && _videoReady)
              const Center(child: CircularProgressIndicator()),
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
                  padding: EdgeInsets.fromLTRB(8, MediaQuery.of(context).padding.top + 6, 12, 16),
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
                  padding: EdgeInsets.fromLTRB(16, 12, 16, MediaQuery.of(context).padding.bottom + 12),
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
                          TextButton.icon(
                            onPressed: _toggleOrientation,
                            icon: Icon(
                              _landscape
                                  ? Icons.stay_current_portrait_rounded
                                  : Icons.stay_current_landscape_rounded,
                              size: 18,
                            ),
                            label: Text(
                              _landscape ? '竖屏' : '横屏',
                              style: const TextStyle(fontSize: 12),
                            ),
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
