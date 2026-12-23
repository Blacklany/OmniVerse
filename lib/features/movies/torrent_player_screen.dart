import 'dart:async';

import 'package:libtorrent_flutter/libtorrent_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/models/media_models.dart';
import '../../core/orientation_policy.dart';
import '../../core/services/app_state.dart';
import '../../core/services/subtitle_service.dart';
import 'subtitle_panel.dart';

/// P2P playback for Torrentio infoHash streams: libtorrent downloads
/// pieces and serves them over a local HTTP stream; media_kit (mpv)
/// plays it, including MKV/x265 that AVPlayer cannot handle.
class TorrentPlayerScreen extends StatefulWidget {
  const TorrentPlayerScreen({
    super.key,
    required this.state,
    required this.title,
    required this.stream,
    this.subtitle,
    this.availableSubtitles = const [],
  });

  final AppState state;
  final String title;
  final StremioStream stream;
  final SubtitleItem? subtitle;
  final List<SubtitleItem> availableSubtitles;

  @override
  State<TorrentPlayerScreen> createState() => _TorrentPlayerScreenState();
}

class _TorrentPlayerScreenState extends State<TorrentPlayerScreen> {
  late final Player _player = Player();
  late final VideoController _controller = VideoController(_player);
  StreamSubscription<Map<int, TorrentInfo>>? _torrentSub;
  StreamSubscription<Duration>? _posSub;
  int? _torrentId;
  bool _started = false;
  bool _landscape = true;
  bool _showControls = true;
  String _status = '正在连接种子网络…';
  String? _error;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  late final PlayerSubtitleController _subtitles;
  DateTime? _playStartedAt;

  @override
  void initState() {
    super.initState();
    OrientationPolicy.lockLandscape();
    _subtitles = PlayerSubtitleController(
      state: widget.state,
      title: widget.title,
      initial: widget.subtitle,
      options: widget.availableSubtitles,
    )..addListener(_onSubtitleChanged);
    // Default-on subtitles, same panel as the direct player.
    _subtitles.ensureDefault();
    _posSub = _player.stream.position.listen((p) {
      if (mounted) setState(() => _position = p);
    });
    _player.stream.duration.listen((d) {
      if (mounted) setState(() => _duration = d);
    });
    _player.stream.error.listen((e) {
      if (mounted && !_started) {
        setState(() => _error = '播放器错误：$e');
      }
    });
    _start();
  }

  void _onSubtitleChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _start() async {
    final magnet = widget.stream.magnetUrl;
    if (magnet == null) {
      setState(() => _error = '这条线路没有 infoHash，无法 P2P 播放');
      return;
    }
    try {
      await LibtorrentFlutter.init();
      final engine = LibtorrentFlutter.instance;
      final id = engine.addMagnet(magnet, null, true);
      _torrentId = id;
      _torrentSub = engine.torrentUpdates.listen((torrents) {
        final t = torrents[id];
        if (t == null || !mounted || _started) return;
        if (!t.hasMetadata) {
          setState(() => _status = '正在获取种子元数据…（做种 ${widget.stream.seeders ?? '?'}）');
          return;
        }
        try {
          final info = engine.startStream(
            id,
            fileIndex: widget.stream.fileIdx ?? -1,
            maxCacheBytes: 500 * 1024 * 1024,
          );
          _started = true;
          _playStartedAt = DateTime.now();
          setState(() => _status = '边下边播中');
          _player.open(Media(info.url));
        } catch (e) {
          setState(() => _error = '启动 P2P 流失败：$e');
        }
      });
      // Metadata timeout guidance.
      Future<void>.delayed(const Duration(seconds: 90), () {
        if (mounted && !_started && _error == null) {
          setState(() => _status = '元数据获取较慢：可能做种少或网络受限，可返回换一条线路或配 debrid 直链');
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'P2P 引擎启动失败：$e');
    }
  }

  void _toggleOrientation() {
    setState(() => _landscape = !_landscape);
    if (_landscape) {
      OrientationPolicy.lockLandscape();
    } else {
      OrientationPolicy.lockPortrait();
    }
  }

  String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  void dispose() {
    OrientationPolicy.lockPortrait();
    if (_playStartedAt != null) {
      widget.state.addVideoWatchSeconds(
        DateTime.now().difference(_playStartedAt!).inSeconds,
      );
    }
    _subtitles.removeListener(_onSubtitleChanged);
    _subtitles.dispose();
    _torrentSub?.cancel();
    _posSub?.cancel();
    _player.dispose();
    final id = _torrentId;
    if (id != null) {
      try {
        LibtorrentFlutter.instance.disposeTorrent(id);
      } catch (_) {}
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final subCfg = widget.state.subtitleStyle;
    final activeSubtitle = _subtitles.active;
    final cue = activeSubtitle != null
        ? SubtitleService.activeCueAt(
            activeSubtitle.cues,
            _position,
            subCfg.offsetSeconds,
          )
        : null;
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: () => setState(() => _showControls = !_showControls),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Video(controller: _controller, fit: BoxFit.contain),
            if (!_started)
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_error == null) const CircularProgressIndicator(),
                    const SizedBox(height: 14),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Text(
                        _error ?? _status,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70, height: 1.5),
                      ),
                    ),
                  ],
                ),
              ),
            if (cue != null)
              Positioned(
                left: 24,
                right: 24,
                bottom: _showControls ? 110 : 36,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      cue.text,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            if (_showControls) ...[
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(
                  padding: EdgeInsets.fromLTRB(
                    8,
                    MediaQuery.of(context).padding.top + 6,
                    12,
                    16,
                  ),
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
                              '${widget.stream.addonName} · ${widget.stream.quality} · P2P 边下边播',
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.white.withValues(alpha: 0.65),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    12,
                    16,
                    MediaQuery.of(context).padding.bottom + 12,
                  ),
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
                              value: _duration.inMilliseconds == 0
                                  ? 0
                                  : _position.inMilliseconds
                                      .clamp(0, _duration.inMilliseconds)
                                      .toDouble(),
                              min: 0,
                              max: _duration.inMilliseconds == 0
                                  ? 1
                                  : _duration.inMilliseconds.toDouble(),
                              onChanged: (v) => _player.seek(
                                Duration(milliseconds: v.round()),
                              ),
                            ),
                          ),
                          Text(_fmt(_duration), style: const TextStyle(fontSize: 11.5)),
                        ],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            iconSize: 36,
                            onPressed: () => _player.playOrPause(),
                            icon: StreamBuilder<bool>(
                              stream: _player.stream.playing,
                              builder: (context, snap) => Icon(
                                (snap.data ?? false)
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => showSubtitlePanel(
                              context,
                              state: widget.state,
                              controller: _subtitles,
                            ),
                            icon: const Icon(Icons.subtitles_rounded, size: 18),
                            label: Text(
                              _subtitles.buttonLabel,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: _toggleOrientation,
                            icon: Icon(
                              _landscape
                                  ? Icons.stay_current_portrait_rounded
                                  : Icons.stay_current_landscape_rounded,
                              size: 18,
                            ),
                            label: Text(_landscape ? '竖屏' : '横屏'),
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
