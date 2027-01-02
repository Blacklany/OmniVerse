import 'dart:async';

import 'package:libtorrent_flutter/libtorrent_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/models/media_models.dart';
import '../../core/orientation_policy.dart';
import '../../core/services/app_state.dart';
import '../../core/services/subtitle_service.dart';
import '../../core/stream_ranking.dart';
import '../../widgets/search_history_bar.dart';
import '../../widgets/shared_widgets.dart';
import 'episode_switcher.dart';
import 'subtitle_panel.dart';
import 'video_player_screen.dart';

/// P2P playback for infoHash seed streams: libtorrent downloads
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
    this.episodeSwitcher,
  });

  final AppState state;
  final String title;
  final StremioStream stream;
  final SubtitleItem? subtitle;
  final List<SubtitleItem> availableSubtitles;

  /// In-player 选集； null / single episode = no button.
  final EpisodeSwitcher? episodeSwitcher;

  @override
  State<TorrentPlayerScreen> createState() => _TorrentPlayerScreenState();
}

class _TorrentPlayerScreenState extends State<TorrentPlayerScreen> {
  late final Player _player = Player(
    configuration: const PlayerConfiguration(
      // 128MB demuxer cache (default 32MB) rides out P2P rate dips.
      bufferSize: 128 * 1024 * 1024,
    ),
  );
  late final VideoController _controller = VideoController(_player);
  StreamSubscription<Map<int, TorrentInfo>>? _torrentSub;
  StreamSubscription<Map<int, StreamInfo>>? _streamSub;
  TorrentInfo? _info;
  double _streamBufferPct = 0;
  DateTime? _metadataAt;
  String? _streamUrl;
  bool _streamOpened = false;
  StreamSubscription<Duration>? _posSub;
  int? _torrentId;
  bool _started = false;
  bool _landscape = true;
  int _episodeIndex = 0;
  bool _switchingEpisode = false;
  VideoPictureMode _pictureMode = VideoPictureMode.fill;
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
    _episodeIndex = widget.episodeSwitcher?.currentIndex ?? 0;
    _pictureMode = widget.state.videoPictureMode;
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
    // Embedded subtitle tracks (mpv): many releases carry them, which
    // is the fallback when online libraries have nothing.
    _player.stream.tracks.listen((tracks) {
      if (!mounted) return;
      final subs = tracks.subtitle
          .where((t) => t.id != 'no' && t.id != 'auto')
          .toList();
      _subtitles.setEmbeddedTracks(
        subs
            .map(
              (t) =>
                  t.title?.isNotEmpty == true
                      ? t.title!
                      : (t.language?.isNotEmpty == true
                            ? t.language!
                            : '内嵌字幕轨 ${t.id}'),
            )
            .toList(),
        (index) {
          _player.setSubtitleTrack(subs[index]);
          _subtitles.noteEmbeddedSelected(
            subs[index].title ?? subs[index].language ?? '内嵌字幕',
          );
        },
      );
      if (subs.isNotEmpty) setState(() {});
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
      // Cap upload at 1.5MB/s: enough to stay a good peer without
      // saturating the uplink and starving download ACKs.
      try {
        engine.setUploadLimit(1536 * 1024);
      } catch (_) {}
      // Explicit cache directory (temp/omniverse_p2p) so usage can be
      // measured/cleaned in settings; disposeTorrent deletes the
      // files on exit, startup cleanup handles force-kill residue.
      final cacheDir = await widget.state.p2pCacheService.cacheDir();
      final id = engine.addMagnet(magnet, cacheDir.path, true);
      _torrentId = id;
      _streamSub = engine.streamUpdates.listen((streams) {
        if (!mounted || streams.isEmpty) return;
        final pct = streams.values.first.bufferPct.toDouble();
        if ((pct - _streamBufferPct).abs() >= 1) {
          setState(() => _streamBufferPct = pct);
        }
      });
      _torrentSub = engine.torrentUpdates.listen((torrents) {
        final t = torrents[id];
        if (t == null || !mounted) return;
        // Keep consuming updates after playback starts: rate/peers/
        // buffer drive the HUD and the too-slow warning.
        setState(() => _info = t);
        if (!t.hasMetadata) {
          if (!_started) {
            setState(
              () => _status =
                  '正在获取种子元数据…（做种 ${widget.stream.seeders ?? '?'}，'
                  '已连接 ${t.numPeers} 个 peer）',
            );
          }
          return;
        }
        _metadataAt ??= DateTime.now();
        if (_streamUrl == null) {
          try {
            // Multi-file torrent: download only the target file.
            try {
              final files = engine.getFiles(id);
              if (files.length > 1) {
                engine.setFilePriorities(
                  id,
                  filePrioritiesFor(
                    files.length,
                    widget.stream.fileIdx ?? -1,
                  ),
                );
              }
            } catch (_) {}
            final info = engine.startStream(
              id,
              fileIndex: widget.stream.fileIdx ?? -1,
              maxCacheBytes: widget.state.p2pCacheLimitMb * 1024 * 1024,
            );
            _streamUrl = info.url;
          } catch (e) {
            setState(() => _error = '启动 P2P 流失败：$e');
            return;
          }
        }
        if (!_streamOpened) {
          final waited = DateTime.now().difference(_metadataAt!);
          final ready = prebufferReady(
            downloadedBytes: t.totalDone,
            rateBytesPerSec: t.downloadRate,
            waited: waited,
          );
          if (!ready) {
            final pct = (prebufferPercent(t.totalDone) * 100).round();
            setState(
              () => _status =
                  '预缓冲中 $pct% · ${formatRate(t.downloadRate)} · '
                  'peer ${t.numPeers}（做种 ${t.numSeeds}）\n'
                  '缓冲达标后自动开播，避免边播边卡',
            );
            return;
          }
          _streamOpened = true;
          _started = true;
          _playStartedAt = DateTime.now();
          setState(() => _status = '边下边播中');
          _player.open(Media(_streamUrl!));
        }
      });
      // Peer-0 guidance: well-seeded but nobody connects usually
      // means UDP/DHT is being dropped (carrier NAT / proxy TUN).
      Future<void>.delayed(const Duration(seconds: 45), () {
        if (mounted && !_started && _error == null &&
            (_info?.numPeers ?? 0) == 0) {
          setState(
            () => _status =
                '连不上做种者（peer 0）：多半是当前网络拦截了 P2P 的 UDP/DHT，'
                '或代理 TUN 未转发。试试关代理、换 Wi-Fi/蜂窝网络，'
                '或改用 debrid 直链线路',
          );
        }
      });
      // Metadata timeout guidance.
      Future<void>.delayed(const Duration(seconds: 90), () {
        if (mounted && !_started && _error == null) {
          setState(
            () => _status =
                '元数据/预缓冲较慢：可能做种少或网络受限，可返回换做种更多的 1080p 线路或配 debrid 直链',
          );
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'P2P 引擎启动失败：$e');
    }
  }

  String get _hudStatus {
    final t = _info;
    if (t == null) return _status;
    final buffer = _streamBufferPct > 0
        ? ' · 缓冲 ${_streamBufferPct.round()}%'
        : '';
    return '${formatRate(t.downloadRate)} · peer ${t.numPeers}'
        '（做种 ${t.numSeeds}）$buffer';
  }

  bool get _tooSlow {
    final t = _info;
    if (!_started || t == null || _playStartedAt == null) return false;
    return streamTooSlow(
      rateBytesPerSec: t.downloadRate,
      playingFor: DateTime.now().difference(_playStartedAt!),
    );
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
    _streamSub?.cancel();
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

  Future<void> _switchEpisode() async {
    final switcher = widget.episodeSwitcher;
    if (switcher == null || !switcher.hasEpisodes || _switchingEpisode) {
      return;
    }
    final index = await showEpisodePanel(
      context,
      switcher: switcher,
      currentIndex: _episodeIndex,
    );
    if (index == null || !mounted) return;
    setState(() => _switchingEpisode = true);
    EpisodePlayTarget? target;
    try {
      target = await switcher.resolve(index);
    } catch (_) {
      target = null;
    }
    if (!mounted) return;
    setState(() => _switchingEpisode = false);
    if (target == null) return;
    // Torrent targets re-open a fresh P2P player; direct targets
    // hand over to the direct player. Either way the switcher
    // travels along so 选集 keeps working.
    if (!target.stream.isDirect && target.stream.isTorrent) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => TorrentPlayerScreen(
            state: widget.state,
            title: target!.title,
            stream: target.stream,
            episodeSwitcher: switcher.copyWithIndex(index),
          ),
        ),
      );
    } else {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => VideoPlayerScreen(
            state: widget.state,
            title: target!.title,
            stream: target.stream,
            availableStreams: target.availableStreams,
            httpHeaders: target.httpHeaders,
            episodeSwitcher: switcher.copyWithIndex(index),
          ),
        ),
      );
    }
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
            Video(
              controller: _controller,
              fit: _boxFitFor(_pictureMode),
            ),
            if (!_started)
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_error == null) const CircularProgressIndicator(),
                    if (_error == null && _info?.hasMetadata == true) ...[
                      const SizedBox(height: 16),
                      SizedBox(
                        width: 240,
                        child: LinearProgressIndicator(
                          value: prebufferPercent(_info!.totalDone),
                          minHeight: 5,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                    ],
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
            if (_tooSlow && _showControls)
              Positioned(
                left: 16,
                right: 16,
                bottom: 130,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xE62A2410),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.amber),
                  ),
                  child: const Text(
                    '当前源速度太慢，可能频繁卡顿。建议返回换做种更多的 1080p 线路，或配 debrid 直链播放。',
                    style: TextStyle(color: Colors.amberAccent, fontSize: 12.5),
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
                              '${widget.stream.addonName} · ${widget.stream.quality} · P2P · $_hudStatus',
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
                            child: ScrubSlider(
                              value: _duration.inMilliseconds == 0
                                  ? 0
                                  : _position.inMilliseconds
                                      .clamp(0, _duration.inMilliseconds)
                                      .toDouble(),
                              max: _duration.inMilliseconds == 0
                                  ? 1
                                  : _duration.inMilliseconds.toDouble(),
                              formatLabel: (v) =>
                                  _fmt(Duration(milliseconds: v.round())),
                              onSeek: (v) => _player.seek(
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
                          if (widget.episodeSwitcher?.hasEpisodes ??
                              false)
                            TextButton.icon(
                              onPressed: _switchEpisode,
                              icon: const Icon(
                                Icons.list_rounded,
                                size: 18,
                              ),
                              label: const Text(
                                '选集',
                                style: TextStyle(fontSize: 12),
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
                            onPressed: () {
                              setState(
                                () => _pictureMode = _pictureMode.next,
                              );
                              widget.state.setVideoPictureMode(_pictureMode);
                            },
                            icon: Icon(
                              _pictureIconFor(_pictureMode),
                              size: 18,
                            ),
                            label: Text(
                              _pictureMode.label,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          const AirPlayRouteButton(),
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

BoxFit _boxFitFor(VideoPictureMode mode) => switch (mode) {
  VideoPictureMode.contain => BoxFit.contain,
  VideoPictureMode.fill => BoxFit.cover,
  VideoPictureMode.stretch => BoxFit.fill,
};

IconData _pictureIconFor(VideoPictureMode mode) => switch (mode) {
  VideoPictureMode.contain => Icons.fit_screen_rounded,
  VideoPictureMode.fill => Icons.fullscreen_rounded,
  VideoPictureMode.stretch => Icons.aspect_ratio_rounded,
};
