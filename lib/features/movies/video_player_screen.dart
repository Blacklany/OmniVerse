import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart' as mkv;
import 'package:video_player/video_player.dart';
import '../../core/models/media_models.dart';
import '../../core/orientation_policy.dart';
import '../../core/services/app_state.dart';
import '../../core/services/subtitle_service.dart';
import '../../core/theme/app_themes.dart';
import '../../widgets/search_history_bar.dart';
import '../../widgets/shared_widgets.dart';
import 'episode_switcher.dart';
import 'subtitle_panel.dart';
import 'torrent_player_screen.dart';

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
    this.seriesKey,
    this.episodeSwitcher,
  });

  final AppState state;
  final String title;
  final StremioStream stream;
  final List<StremioStream> availableStreams;
  final SubtitleItem? subtitle;
  final List<SubtitleItem> availableSubtitles;
  final int accentHex;
  final Map<String, String> httpHeaders;

  /// Series identity for per-series skip intro/outro memory;
  /// null for movies / live channels (no skip UI then).
  final String? seriesKey;

  /// In-player 选集； null / single episode = no button.
  final EpisodeSwitcher? episodeSwitcher;

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  VideoPlayerController? _controller;
  // mpv fallback: AVPlayer refuses servers without Range support /
  // Content-Length (CoreMediaErrorDomain -12939) and MKV/x265.
  mk.Player? _mpv;
  mkv.VideoController? _mpvController;
  bool _usingMpv = false;
  final List<StreamSubscription<dynamic>> _mpvSubs = [];
  bool _videoReady = false;
  bool _showControls = true;
  bool _locked = false;
  bool _isPlaying = true;
  double _speed = 1.0;

  // Gesture state (v1.1.1): horizontal seek, left/right vertical
  // brightness/volume, long-press 2x, double-tap +-10s.
  static const _controlsChannel = MethodChannel(
    'omniverse/player_controls',
  );
  double _brightness = 0.5;
  double _volume = 0.5;
  String? _gestureLabel;
  IconData? _gestureIcon;
  Timer? _gestureLabelTimer;
  Offset? _doubleTapPos;
  Offset _panStart = Offset.zero;
  double _panStartValue = 0;
  String? _panMode; // seek | brightness | volume
  Duration? _seekPreview;
  double? _speedBeforeLongPress;
  bool _introSkipped = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  late StremioStream _activeStream;
  late String _title;
  late List<StremioStream> _availableStreams;
  late Map<String, String> _httpHeaders;
  int _episodeIndex = 0;
  bool _switchingEpisode = false;
  late final PlayerSubtitleController _subtitles;
  String? _error;
  String? _lastAvError;
  String? _lastMpvError;
  bool _buffering = false;
  bool _landscape = true;
  VideoPictureMode _pictureMode = VideoPictureMode.fill;
  int _generation = 0;
  DateTime? _playStartedAt;
  int _watchedSeconds = 0;

  @override
  void initState() {
    super.initState();
    _activeStream = widget.stream;
    _title = widget.title;
    _availableStreams = widget.availableStreams;
    _httpHeaders = widget.httpHeaders;
    _episodeIndex = widget.episodeSwitcher?.currentIndex ?? 0;
    _speed = widget.state.videoSpeed;
    _pictureMode = widget.state.videoPictureMode;
    _loadSystemLevels();
    _subtitles = PlayerSubtitleController(
      state: widget.state,
      title: widget.title,
      initial: widget.subtitle,
      options: widget.availableSubtitles,
    )..addListener(_onSubtitleChanged);
    OrientationPolicy.lockLandscape();
    _initStream(_activeStream);
    // Default-on subtitles for every entry (Stremio / TVBox / IPTV):
    // known track first, otherwise online search by title.
    _subtitles.ensureDefault();
  }

  void _onSubtitleChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadSystemLevels() async {
    try {
      final b = await _controlsChannel.invokeMethod<double>(
        'getBrightness',
      );
      final v = await _controlsChannel.invokeMethod<double>('getVolume');
      if (!mounted) return;
      setState(() {
        if (b != null) _brightness = b.clamp(0.0, 1.0);
        if (v != null) _volume = v.clamp(0.0, 1.0);
      });
    } catch (_) {
      // Non-iOS / channel missing: gestures still show, values are
      // best-effort only.
    }
  }

  void _applySpeed(double speed, {bool persist = false}) {
    setState(() => _speed = speed);
    _controller?.setPlaybackSpeed(speed);
    _mpv?.setRate(speed);
    if (persist) widget.state.setVideoSpeed(speed);
  }

  void _showGesture(String label, IconData icon, {bool sticky = false}) {
    _gestureLabelTimer?.cancel();
    setState(() {
      _gestureLabel = label;
      _gestureIcon = icon;
    });
    if (!sticky) {
      _gestureLabelTimer = Timer(const Duration(milliseconds: 700), () {
        if (mounted) setState(() => _gestureLabel = null);
      });
    }
  }

  void _maybeSkipIntro() {
    if (_introSkipped) return;
    final intro = widget.state.skipPrefFor(widget.seriesKey).intro;
    if (intro <= 0) return;
    _introSkipped = true;
    if (_position.inSeconds < intro) {
      _seek(Duration(seconds: intro));
      _showGesture('已跳过片头 ${intro}s', Icons.skip_next_rounded);
    }
  }

  void _onDoubleTap() {
    if (_locked) return;
    final pos = _doubleTapPos;
    final width = MediaQuery.sizeOf(context).width;
    if (pos == null) return;
    if (pos.dx < width * 0.4) {
      _seek(_position - const Duration(seconds: 10));
      _showGesture('-10s', Icons.replay_10_rounded);
    } else if (pos.dx > width * 0.6) {
      _seek(_position + const Duration(seconds: 10));
      _showGesture('+10s', Icons.forward_10_rounded);
    } else {
      _togglePlay();
    }
  }

  void _onPanStart(DragStartDetails d) {
    _panStart = d.localPosition;
    _panMode = null;
    _seekPreview = null;
  }

  void _onPanUpdate(DragUpdateDetails d) {
    if (_locked) return;
    final size = MediaQuery.sizeOf(context);
    final dx = d.localPosition.dx - _panStart.dx;
    final dy = d.localPosition.dy - _panStart.dy;
    if (_panMode == null) {
      if (dx.abs() < 14 && dy.abs() < 14) return;
      if (dx.abs() >= dy.abs()) {
        _panMode = 'seek';
      } else {
        _panMode = _panStart.dx < size.width / 2
            ? 'brightness'
            : 'volume';
        _panStartValue = _panMode == 'brightness' ? _brightness : _volume;
      }
    }
    switch (_panMode) {
      case 'seek':
        if (_duration <= Duration.zero) return;
        final deltaSec =
            dx / size.width * _duration.inSeconds * 0.6;
        final target = _position + Duration(seconds: deltaSec.round());
        _seekPreview = target < Duration.zero
            ? Duration.zero
            : (target > _duration ? _duration : target);
        final sign = deltaSec >= 0 ? '+' : '';
        _showGesture(
          '$sign${deltaSec.round()}s · ${_fmt(_seekPreview!)}',
          deltaSec >= 0
              ? Icons.fast_forward_rounded
              : Icons.fast_rewind_rounded,
          sticky: true,
        );
      case 'brightness':
      case 'volume':
        final value = (_panStartValue - dy / size.height).clamp(0.0, 1.0);
        final isBrightness = _panMode == 'brightness';
        final current = isBrightness ? _brightness : _volume;
        if ((value - current).abs() < 0.01) return;
        if (isBrightness) {
          _brightness = value;
          _controlsChannel
              .invokeMethod<void>('setBrightness', {'value': value})
              .catchError((_) {});
        } else {
          _volume = value;
          _controlsChannel
              .invokeMethod<void>('setVolume', {'value': value})
              .catchError((_) {});
        }
        _showGesture(
          '${isBrightness ? '亮度' : '音量'} ${(value * 100).round()}%',
          isBrightness
              ? Icons.brightness_6_rounded
              : (value == 0
                    ? Icons.volume_off_rounded
                    : Icons.volume_up_rounded),
          sticky: true,
        );
    }
  }

  void _onPanEnd(DragEndDetails d) {
    if (_panMode == 'seek' && _seekPreview != null) {
      _seek(_seekPreview!);
    }
    _panMode = null;
    _seekPreview = null;
    _gestureLabelTimer?.cancel();
    _gestureLabelTimer = Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _gestureLabel = null);
    });
  }

  void _showSkipSettings() {
    final key = widget.seriesKey;
    if (key == null) return;
    var pref = widget.state.skipPrefFor(key);
    var intro = pref.intro.toDouble();
    var outro = pref.outro.toDouble();
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '跳过片头 / 片尾（按剧保存）',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                Text(
                  '片头会在每集开始时自动跳过；片尾在剩余时长内出现「跳过片尾」按钮。设为 0 表示关闭。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    color: AppPalette.textSecondary,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const SizedBox(width: 64, child: Text('片头')),
                    Expanded(
                      child: Slider(
                        min: 0,
                        max: 300,
                        divisions: 60,
                        value: intro,
                        onChanged: (v) => setSheet(() => intro = v),
                      ),
                    ),
                    SizedBox(
                      width: 52,
                      child: Text(
                        intro == 0 ? '关闭' : '${intro.round()}s',
                        textAlign: TextAlign.right,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const SizedBox(width: 64, child: Text('片尾')),
                    Expanded(
                      child: Slider(
                        min: 0,
                        max: 300,
                        divisions: 60,
                        value: outro,
                        onChanged: (v) => setSheet(() => outro = v),
                      ),
                    ),
                    SizedBox(
                      width: 52,
                      child: Text(
                        outro == 0 ? '关闭' : '${outro.round()}s',
                        textAlign: TextAlign.right,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('取消'),
                    ),
                    FilledButton(
                      onPressed: () {
                        widget.state.setSkipPref(
                          key,
                          intro: intro.round(),
                          outro: outro.round(),
                        );
                        _introSkipped = false;
                        Navigator.pop(ctx);
                        _maybeSkipIntro();
                      },
                      child: const Text('保存'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Headers actually sent to both players: caller headers win, but
  /// many CMS/CDN lines 403 without a UA or Referer, so fill defaults
  /// (Referer = stream origin) when the caller did not provide them.
  Map<String, String> _effectiveHeaders(String url) {
    final out = <String, String>{};
    var hasUa = false;
    var hasReferer = false;
    _httpHeaders.forEach((k, v) {
      final lk = k.toLowerCase();
      // Range must be generated by the player itself (seek/buffer);
      // a stale Range or gzip Accept-Encoding from the source breaks
      // seeking and stalls the local proxy. Never forward them.
      if (lk == 'range' || lk == 'accept-encoding') return;
      out[k] = v;
      final lower = k.toLowerCase();
      if (lower == 'user-agent') hasUa = true;
      if (lower == 'referer' || lower == 'referrer') hasReferer = true;
    });
    if (!hasUa) {
      out['User-Agent'] =
          'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) '
          'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 '
          'Mobile/15E148 Safari/604.1';
    }
    if (!hasReferer) {
      final uri = Uri.tryParse(url);
      // No synthetic Referer for the local CatPaw proxy: it would be
      // forwarded to the pan CDN and can 403 / slow the stream.
      final local = uri != null &&
          (uri.host == '127.0.0.1' || uri.host == 'localhost');
      if (uri != null && uri.host.isNotEmpty && !local) {
        out['Referer'] = '${uri.scheme}://${uri.host}/';
      }
    }
    return out;
  }

  /// Classify a playback failure by its real cause instead of blaming
  /// Range support for everything.
  String _classifyPlaybackError() {
    final all = '${_lastAvError ?? ''} ${_lastMpvError ?? ''}'.toLowerCase();
    if (all.contains('403') || all.contains('401') ||
        all.contains('forbidden') || all.contains('unauthorized')) {
      return '这条线路被服务器拒绝（403 防盗链/需要登录态），'
          '换播放器也播不了，请换一条线路（右下角画质按钮）';
    }
    if (all.contains('404') || all.contains('not found') ||
        all.contains('410')) {
      return '这条线路的地址已失效（404），请换一条线路（右下角画质按钮）';
    }
    if (all.contains('timed out') || all.contains('timeout') ||
        all.contains('network') || all.contains('connection')) {
      return '网络连接失败或超时，换播放器也没连上。'
          '请检查网络/代理后重试，或换一条线路';
    }
    if (all.contains('-12939') || all.contains('byte range') ||
        all.contains('content length')) {
      return '这条线路的服务器不支持断点播放，换播放器也没播起来。'
          '请换一条线路（右下角画质按钮）';
    }
    if (all.contains('audio-only') ||
        all.contains('codec') ||
        all.contains('dolby') ||
        all.contains('hevc') ||
        all.contains('av1')) {
      return '该片编码暂不支持（可能是杜比视界/10bit/AV1），已尝试换播放器/软解仍无画面，请换一条线路';
    }
    if (all.contains('certificate') || all.contains('ssl') ||
        all.contains('tls')) {
      return '这条线路的证书有问题，换播放器也没播起来，请换一条线路';
    }
    return '这条线路播放失败，换播放器也没播起来，请换一条线路（右下角画质按钮）';
  }

  Future<void> _initStream(StremioStream stream) async {
    final generation = ++_generation;
    final old = _controller;
    _controller = null;
    _usingMpv = false;
    old?.removeListener(_onVideoTick);
    await old?.dispose();
    await _disposeMpv();
    if (!mounted) return;
    _introSkipped = false;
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
    // Local-proxy streams (CatPaw 127.0.0.1): AVPlayer stalls on the
    // proxy's chunked/no-Range responses and burns its 20s timeout
    // while double-fetching through the proxy. mpv first there.
    final uri = Uri.tryParse(url);
    if (uri != null && (uri.host == '127.0.0.1' || uri.host == 'localhost')) {
      final ok = await _initMpv(stream, generation);
      if (!ok && mounted && generation == _generation) {
        setState(() {
          _videoReady = false;
          _isPlaying = false;
          _error = _classifyPlaybackError();
        });
      }
      return;
    }
    try {
      final ctrl = VideoPlayerController.networkUrl(
        Uri.parse(url),
        httpHeaders: _effectiveHeaders(url),
      );
      _controller = ctrl;
      await ctrl.initialize().timeout(const Duration(seconds: 20));
      if (!mounted || generation != _generation) {
        await ctrl.dispose();
        return;
      }
      // Audio-only under AVPlayer (HEVC/Dolby Vision/AV1 it cannot
      // decode): duration present but no video size. Hand to mpv
      // instead of playing sound over a black screen.
      if (ctrl.value.duration > Duration.zero &&
          ctrl.value.size.width == 0) {
        _lastAvError = 'audio-only: no video track decoded';
        await ctrl.dispose();
        if (_controller == ctrl) _controller = null;
        final ok = await _initMpv(stream, generation);
        if (!ok && mounted && generation == _generation) {
          setState(() {
            _videoReady = false;
            _isPlaying = false;
            _error = _classifyPlaybackError();
          });
        }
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
      _maybeSkipIntro();
    } catch (e) {
      _lastAvError = '$e';
      if (!mounted || generation != _generation) return;
      // AVPlayer cannot handle no-Range/no-Content-Length servers
      // (-12939) or MKV/x265: retry once with mpv before giving up.
      final ok = await _initMpv(stream, generation);
      if (!ok && mounted && generation == _generation) {
        setState(() {
          _videoReady = false;
          _isPlaying = false;
          _error = _classifyPlaybackError();
        });
      }
    }
  }


  Future<void> _disposeMpv() async {
    for (final sub in _mpvSubs) {
      await sub.cancel();
    }
    _mpvSubs.clear();
    final mpv = _mpv;
    _mpv = null;
    _mpvController = null;
    await mpv?.dispose();
  }

  Future<bool> _initMpv(
    StremioStream stream,
    int generation, {
    bool softDecode = false,
  }) async {
    final url = stream.url;
    if (url == null || !url.startsWith('http')) return false;
    try {
      await _disposeMpv();
      final player = mk.Player(
        configuration: const mk.PlayerConfiguration(
          bufferSize: 128 * 1024 * 1024,
        ),
      );
      _mpv = player;
      _mpvController = mkv.VideoController(player);
      var opened = false;
      final ready = Completer<bool>();
      void markReady() {
        if (opened || !mounted || generation != _generation) return;
        opened = true;
        if (!ready.isCompleted) ready.complete(true);
        setState(() {
          _usingMpv = true;
          _videoReady = true;
          _isPlaying = true;
          _error = null;
        });
        _maybeSkipIntro();
        _playStartedAt ??= DateTime.now();
        // Stall watchdog: duration known but position stuck at 0
        // and/or no video dimensions = decoder stall (Dolby Vision
        // profile 5 / 10-bit HEVC via VideoToolbox) or audio-only.
        // The old check required position > 0 first, so a stream
        // stuck at 00:00 never triggered the soft-decode retry.
        // Buffering gets extra time (big MKV through the local
        // proxy); a non-buffering stall retries soft, then errors
        // with a clear switch-line prompt instead of black screen.
        Future<void>.delayed(Duration.zero, () async {
          for (final wait in const [6, 8, 10]) {
            await Future<void>.delayed(Duration(seconds: wait));
            if (!mounted ||
                generation != _generation ||
                !_usingMpv ||
                !identical(_mpv, player)) {
              return;
            }
            final vp = player.state.videoParams;
            final hasVideo = (vp.dw ?? 0) > 0 || (vp.w ?? 0) > 0;
            if (hasVideo && _position > Duration.zero) return;
            if (_buffering && wait != 10) continue;
            break;
          }
          if (!mounted || generation != _generation || !_usingMpv) return;
          final vp = player.state.videoParams;
          final hasVideo = (vp.dw ?? 0) > 0 || (vp.w ?? 0) > 0;
          if (hasVideo && _position > Duration.zero) return;
          if (softDecode) {
            setState(() {
              _isPlaying = false;
              _error = '这条线路无法播放（可能是杜比视界 DV/4K HDR 编码，'
                  '硬解和软解都没出画面），请换一条非 DV 的线路'
                  '（右下角画质按钮，优先 1080p/HDR10）';
            });
            return;
          }
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('该片编码（可能是杜比视界/10bit）硬解无画面，已切换软解重试'),
              duration: Duration(seconds: 4),
            ),
          );
          final pos = _position;
          final ok = await _initMpv(stream, generation, softDecode: true);
          if (ok && pos > Duration.zero) {
            await _mpv?.seek(pos);
          } else if (!ok && mounted && generation == _generation) {
            setState(() {
              _error = '这条线路无法播放（可能是杜比视界 DV 编码），'
                  '软解也没出画面，请换一条非 DV 的线路（右下角画质按钮）';
            });
          }
        });
      }
      _mpvSubs.add(
        player.stream.duration.listen((d) {
          if (!mounted || generation != _generation) return;
          if (d > Duration.zero) {
            setState(() => _duration = d);
            markReady();
          }
        }),
      );
      _mpvSubs.add(
        player.stream.position.listen((pos) {
          // Live / no-duration streams never report duration; a moving
          // position also proves playback started.
          if (pos > Duration.zero) markReady();
          if (mounted && _usingMpv) setState(() => _position = pos);
        }),
      );
      _mpvSubs.add(
        player.stream.playing.listen((playing) {
          if (playing) markReady();
          if (mounted && _usingMpv) setState(() => _isPlaying = playing);
        }),
      );
      _mpvSubs.add(
        player.stream.buffering.listen((b) {
          if (mounted && _usingMpv) setState(() => _buffering = b);
        }),
      );
      _mpvSubs.add(
        player.stream.error.listen((err) {
          // mpv emits non-fatal errors too; record for classification
          // but let the ready/timeout race decide success.
          _lastMpvError = '$err';
        }),
      );
      // Plain-http and self-signed CDN lines: don't let TLS checks or
      // short network timeouts kill the fallback.
      try {
        final platform = player.platform;
        if (platform is mk.NativePlayer) {
          await platform.setProperty('tls-verify', 'no');
          await platform.setProperty('network-timeout', '20');
          await platform.setProperty(
            'demuxer-lavf-o',
            'reconnect=1,reconnect_streamed=1,reconnect_delay_max=5',
          );
          // Deep forward cache so pan/proxy throughput dips do not
          // stall playback; pause only when the cache truly empties.
          await platform.setProperty('cache', 'yes');
          // Never pause-to-fill: with a big MKV behind the local
          // proxy that parks position at 00:00 on a black screen.
          await platform.setProperty('cache-pause', 'no');
          await platform.setProperty('cache-pause-initial', 'no');
          await platform.setProperty('cache-secs', '120');
          await platform.setProperty('demuxer-readahead-secs', '60');
          await platform.setProperty('demuxer-max-bytes', '268435456');
          await platform.setProperty('demuxer-max-back-bytes', '67108864');
          // Hardware decode via VideoToolbox; the soft retry turns
          // it off for codecs VT mishandles (Dolby Vision profile 5,
          // 10-bit HEVC variants, AV1 on older chips) which
          // otherwise play audio over a black/green picture.
          // HDR/DV/4K titles: videotoolbox-copy hands frames back
          // for tone mapping; direct VT surfaces bypass it and DV
          // profile 5 can come out black. Do NOT force vo=gpu:
          // the legacy VO has no DV reshaping/tone mapping, and
          // media_kit owns the render VO on iOS.
          final hdrLike = stream.isHdr ||
              RegExp(r'(dolby|\bdv\b|hdr|2160p|4k)', caseSensitive: false)
                  .hasMatch('${stream.title} ${stream.name} ${stream.quality}');
          await platform.setProperty(
            'hwdec',
            softDecode
                ? 'no'
                : (hdrLike ? 'videotoolbox-copy' : 'videotoolbox'),
          );
          await platform.setProperty('tone-mapping', 'bt.2446a');
          await platform.setProperty('hdr-compute-peak', 'no');
          await platform.setProperty('target-colorspace-hint', 'no');
        }
      } catch (_) {}
      await player.open(
        mk.Media(url, httpHeaders: _effectiveHeaders(url)),
      );
      await player.setRate(_speed);
      return await ready.future.timeout(
        const Duration(seconds: 25),
        onTimeout: () => opened,
      );
    } catch (e) {
      _lastMpvError = '$e';
      return false;
    }
  }

  void _onVideoTick() {
    if (!mounted || _controller == null) return;
    final val = _controller!.value;
    if (val.hasError && _error == null && !_usingMpv) {
      _lastAvError = val.errorDescription;
      _initMpv(_activeStream, _generation).then((ok) {
        if (!ok && mounted) {
          setState(() => _error = _classifyPlaybackError());
        }
      });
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
    _gestureLabelTimer?.cancel();
    OrientationPolicy.lockPortrait();
    if (_playStartedAt != null) {
      _watchedSeconds += DateTime.now().difference(_playStartedAt!).inSeconds;
    }
    widget.state.addVideoWatchSeconds(_watchedSeconds);
    _subtitles.removeListener(_onSubtitleChanged);
    _subtitles.dispose();
    _controller?.removeListener(_onVideoTick);
    _controller?.dispose();
    _disposeMpv();
    super.dispose();
  }

  void _togglePlay() {
    if (_usingMpv) {
      _mpv?.playOrPause();
      return;
    }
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
    if (_usingMpv) {
      _mpv?.seek(clamped);
    } else if (_controller != null && _videoReady) {
      _controller!.seekTo(clamped);
    }
  }

  void _showSubtitleSettings() {
    showSubtitlePanel(context, state: widget.state, controller: _subtitles);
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
    _showGesture('正在加载 ${switcher.labels[index]}', Icons.list_rounded,
        sticky: true);
    EpisodePlayTarget? target;
    try {
      target = await switcher.resolve(index);
    } catch (_) {
      target = null;
    }
    if (!mounted) return;
    setState(() {
      _switchingEpisode = false;
      _gestureLabel = null;
    });
    if (target == null) return;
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
      return;
    }
    setState(() {
      _episodeIndex = index;
      _title = target!.title;
      _activeStream = target.stream;
      _availableStreams = target.availableStreams;
      _httpHeaders = target.httpHeaders;
    });
    _subtitles.resetForEpisode(target.title);
    _initStream(target.stream);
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
    final activeSubtitle = _subtitles.active;
    final activeCue = activeSubtitle != null
        ? SubtitleService.activeCueAt(
            activeSubtitle.cues,
            _position,
            subCfg.offsetSeconds,
          )
        : null;
    final totalMs = _duration.inMilliseconds.clamp(1, 99999999);
    final posMs = _position.inMilliseconds.clamp(0, totalMs);

    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _showControls = !_showControls),
        onDoubleTapDown: (d) => _doubleTapPos = d.localPosition,
        onDoubleTap: _onDoubleTap,
        onLongPressStart: (_) {
          if (_locked || !_isPlaying) return;
          _speedBeforeLongPress = _speed;
          _applySpeed(2.0);
          _showGesture('2.0x 快进中', Icons.fast_forward_rounded, sticky: true);
        },
        onLongPressEnd: (_) {
          final restore = _speedBeforeLongPress;
          _speedBeforeLongPress = null;
          if (restore != null) _applySpeed(restore);
          setState(() => _gestureLabel = null);
        },
        onPanStart: _onPanStart,
        onPanUpdate: _onPanUpdate,
        onPanEnd: _onPanEnd,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Video Surface
            if (_videoReady && _usingMpv && _mpvController != null)
              mkv.Video(
                controller: _mpvController!,
                fit: _boxFitFor(_pictureMode),
              )
            else if (_videoReady && _controller != null)
              // 适应 contain / 填充 cover-crop / 拉伸 fill-stretch.
              // Choice persisted in AppState.videoPictureMode.
              SizedBox.expand(
                child: FittedBox(
                  fit: _boxFitFor(_pictureMode),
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

            if (_gestureLabel != null)
              Center(
                child: FrostedCard(
                  radius: 14,
                  strong: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_gestureIcon != null) ...[
                        Icon(_gestureIcon, color: Colors.white, size: 20),
                        const SizedBox(width: 8),
                      ],
                      Text(
                        _gestureLabel!,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            // Skip intro/outro affordances (per-series memory).
            if (widget.seriesKey != null && _videoReady && !_locked)
              Builder(
                builder: (context) {
                  final pref = widget.state.skipPrefFor(widget.seriesKey);
                  final showIntro =
                      pref.intro > 0 &&
                      _position.inSeconds < pref.intro;
                  final remaining =
                      _duration.inSeconds - _position.inSeconds;
                  final showOutro =
                      pref.outro > 0 &&
                      _duration > Duration.zero &&
                      remaining <= pref.outro &&
                      remaining > 0;
                  if (!showIntro && !showOutro) {
                    return const SizedBox.shrink();
                  }
                  return Positioned(
                    right: 16,
                    bottom: _showControls ? 132 : 36,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.black,
                      ),
                      onPressed: () {
                        if (showIntro) {
                          _introSkipped = true;
                          _seek(Duration(seconds: pref.intro));
                        } else {
                          _seek(
                            _duration - const Duration(seconds: 1),
                          );
                        }
                      },
                      icon: const Icon(Icons.skip_next_rounded, size: 18),
                      label: Text(showIntro ? '跳过片头' : '跳过片尾'),
                    ),
                  );
                },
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
                              _title,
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
                      // Buffering state merged into the play/pause
                      // button (v1.2.2): a spinner ring around it,
                      // no separate center spinner over the video.
                      Stack(
                        alignment: Alignment.center,
                        children: [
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
                          if (_buffering && _videoReady)
                            const IgnorePointer(
                              child: SizedBox(
                                width: 72,
                                height: 72,
                                child: CircularProgressIndicator(
                                  strokeWidth: 3,
                                  color: Colors.white70,
                                ),
                              ),
                            ),
                        ],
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
                            child: ScrubSlider(
                              activeColor: AppPalette.netflixRed,
                              value: posMs.toDouble(),
                              max: totalMs.toDouble(),
                              formatLabel: (v) =>
                                  _fmt(Duration(milliseconds: v.round())),
                              onSeek: (v) =>
                                  _seek(Duration(milliseconds: v.round())),
                            ),
                          ),
                          Text(_fmt(_duration), style: const TextStyle(fontSize: 11.5)),
                        ],
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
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
                            onPressed: _showSubtitleSettings,
                            icon: const Icon(Icons.subtitles_rounded, size: 18),
                            label: Text(
                              _subtitles.buttonLabel,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () {
                              const speeds = [0.75, 1.0, 1.25, 1.5, 2.0];
                              final idx = speeds.indexOf(_speed);
                              final next = speeds[
                                  (idx < 0 ? 1 : idx + 1) % speeds.length];
                              _applySpeed(next, persist: true);
                            },
                            icon: const Icon(Icons.speed_rounded, size: 18),
                            label: Text('${_speed}x', style: const TextStyle(fontSize: 12)),
                          ),
                          TextButton.icon(
                            onPressed: () {
                              setState(
                                () => _pictureMode = _pictureMode.next,
                              );
                              widget.state.setVideoPictureMode(_pictureMode);
                              _showGesture(
                                _pictureMode == VideoPictureMode.fill
                                    ? '填充裁切'
                                    : _pictureMode.label,
                                _pictureIconFor(_pictureMode),
                              );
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
                          if (widget.seriesKey != null)
                            TextButton.icon(
                              onPressed: _showSkipSettings,
                              icon: const Icon(
                                Icons.skip_next_rounded,
                                size: 18,
                              ),
                              label: const Text(
                                '片头片尾',
                                style: TextStyle(fontSize: 12),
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
                            label: Text(
                              _landscape ? '竖屏' : '横屏',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                          if (_availableStreams.length > 1)
                            TextButton.icon(
                              onPressed: () {
                                final idx = _availableStreams.indexWhere(
                                  (s) => s.id == _activeStream.id,
                                );
                                final next = _availableStreams[
                                    (idx + 1) % _availableStreams.length];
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
