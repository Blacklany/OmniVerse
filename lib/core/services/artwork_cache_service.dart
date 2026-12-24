import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// Disk + memory cache for cover/poster artwork.
///
/// Why not Image.network: on device the Netease chart covers all fell
/// back to the placeholder even though the same URLs returned 200 in
/// desktop checks. Image.network sends the Dart user agent, cannot
/// retry a different URL variant, and a failed load can linger in the
/// image cache. Here every fetch carries a browser UA (plus the
/// Referer the source CDN expects), the response bytes are validated
/// as a real image before caching, and Netease covers walk a chain of
/// URL variants (https thumbnail -> https original -> alternate CDN
/// host -> http) until one yields valid image bytes.
///
/// Cache keys are derived from the *normalized* URL inside a versioned
/// directory (artwork_cache_v2), so covers cached under old http /
/// full-size URLs by earlier versions are never reused.
class ArtworkCacheService {
  ArtworkCacheService._();
  static final ArtworkCacheService instance = ArtworkCacheService._();

  static const String cacheDirName = 'artwork_cache_v2';
  static const Duration _ttl = Duration(days: 7);
  static const int _maxFiles = 400;
  static const int _maxBytesPerImage = 4 * 1024 * 1024;
  static const String _ua =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 '
      'Mobile/15E148 Safari/604.1';

  final http.Client _client = http.Client();
  final Map<String, Uint8List> _memory = {};
  final Map<String, Future<Uint8List?>> _inflight = {};
  Directory? _dir;
  int _writesSincePrune = 0;

  /// Ordered URL variants to try for one artwork URL. Pure + testable.
  static List<String> candidatesFor(String rawUrl) {
    final url = rawUrl.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      return const [];
    }
    final out = <String>[];
    void add(String u) {
      if (u.isNotEmpty && !out.contains(u)) out.add(u);
    }

    final uri = Uri.tryParse(url);
    final host = uri?.host ?? '';
    if (host.endsWith('.music.126.net')) {
      // Netease CDN: https + 200px thumbnail first, then the https
      // original, then the same path on a sibling CDN host, then the
      // plain-http thumbnail as a last resort (ATS allows arbitrary
      // loads in this app).
      final https = url.replaceFirst('http://', 'https://');
      final noQuery = https.split('?').first;
      add('$noQuery?param=200y200');
      final sibling = host.startsWith('p1.')
          ? 'p2.music.126.net'
          : 'p1.music.126.net';
      add('$noQuery?param=200y200'.replaceFirst(host, sibling));
      add(noQuery);
      add('${noQuery.replaceFirst('https://', 'http://')}?param=200y200');
      return out;
    }
    add(url);
    if (url.startsWith('http://')) {
      // Some CDNs (e.g. Kuwo img1.kwcdn) have no TLS at all, so the
      // original http URL stays first and https is only a fallback.
      add(url.replaceFirst('http://', 'https://'));
    }
    return out;
  }

  /// Headers a given artwork host expects. Pure + testable.
  static Map<String, String> headersFor(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    final headers = <String, String>{
      'User-Agent': _ua,
      'Accept': 'image/avif,image/webp,image/png,image/jpeg,*/*;q=0.8',
    };
    if (host.endsWith('.music.126.net')) {
      headers['Referer'] = 'https://music.163.com/';
    } else if (host.contains('kuwo.cn')) {
      headers['Referer'] = 'https://www.kuwo.cn/';
    } else if (host.contains('gtimg.cn')) {
      headers['Referer'] = 'https://y.qq.com/';
    } else if (host.contains('kugou.com')) {
      headers['Referer'] = 'https://www.kugou.com/';
    }
    return headers;
  }

  /// Magic-byte check so an HTML error page / JSON body served with
  /// HTTP 200 is never cached or handed to the image decoder.
  static bool isImageBytes(List<int> b) {
    if (b.length < 12) return false;
    // JPEG
    if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return true;
    // PNG
    if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) {
      return true;
    }
    // GIF
    if (b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46) return true;
    // WebP: RIFF....WEBP
    if (b[0] == 0x52 &&
        b[1] == 0x49 &&
        b[2] == 0x46 &&
        b[3] == 0x46 &&
        b[8] == 0x57 &&
        b[9] == 0x45 &&
        b[10] == 0x42 &&
        b[11] == 0x50) {
      return true;
    }
    // AVIF / HEIC family: ....ftyp<brand>
    if (b[4] == 0x66 && b[5] == 0x74 && b[6] == 0x79 && b[7] == 0x70) {
      return true;
    }
    return false;
  }

  /// Stable cache file name for a normalized URL (FNV-1a 64-bit over
  /// the primary candidate, so http/https/param spellings of the same
  /// Netease cover share one entry).
  static String cacheKeyFor(String rawUrl) {
    final candidates = candidatesFor(rawUrl);
    final key = candidates.isEmpty ? rawUrl.trim() : candidates.first;
    var hash = 0xcbf29ce484222325;
    for (final unit in key.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }
    return '${hash.toUnsigned(64).toRadixString(16).padLeft(16, '0')}_${key.length}.img';
  }

  Future<Directory?> _cacheDir() async {
    if (_dir != null) return _dir;
    try {
      final base = await getApplicationCacheDirectory();
      final dir = Directory('${base.path}/$cacheDirName');
      if (!await dir.exists()) await dir.create(recursive: true);
      _dir = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  /// Bytes for [url], from memory, disk, or network (walking the
  /// candidate chain). Null only when every variant failed; failures
  /// are not cached, so the next build retries.
  Future<Uint8List?> load(String url) {
    final key = cacheKeyFor(url);
    final hit = _memory[key];
    if (hit != null) return Future.value(hit);
    return _inflight.putIfAbsent(key, () async {
      try {
        final bytes = await _loadUncached(url, key);
        if (bytes != null) _memory[key] = bytes;
        return bytes;
      } finally {
        _inflight.remove(key);
      }
    });
  }

  Future<Uint8List?> _loadUncached(String url, String key) async {
    final dir = await _cacheDir();
    File? file;
    if (dir != null) {
      file = File('${dir.path}/$key');
      try {
        if (await file.exists()) {
          final stat = await file.stat();
          if (DateTime.now().difference(stat.modified) < _ttl) {
            final bytes = await file.readAsBytes();
            if (isImageBytes(bytes)) return bytes;
          }
          await file.delete().catchError((_) => file!);
        }
      } catch (_) {}
    }
    for (final candidate in candidatesFor(url)) {
      try {
        final res = await _client
            .get(Uri.parse(candidate), headers: headersFor(candidate))
            .timeout(const Duration(seconds: 8));
        if (res.statusCode != 200) continue;
        final bytes = res.bodyBytes;
        if (bytes.length > _maxBytesPerImage || !isImageBytes(bytes)) {
          continue;
        }
        if (file != null) {
          unawaited(_writeAtomically(file, bytes));
        }
        return bytes;
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  Future<void> _writeAtomically(File file, Uint8List bytes) async {
    try {
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(file.path);
      if (++_writesSincePrune >= 40) {
        _writesSincePrune = 0;
        await _prune();
      }
    } catch (_) {}
  }

  Future<void> _prune() async {
    final dir = _dir;
    if (dir == null) return;
    try {
      final files = await dir
          .list()
          .where((e) => e is File && e.path.endsWith('.img'))
          .cast<File>()
          .toList();
      if (files.length <= _maxFiles) return;
      final stats = <(File, DateTime)>[];
      for (final f in files) {
        stats.add((f, (await f.stat()).modified));
      }
      stats.sort((a, b) => a.$2.compareTo(b.$2));
      for (final (f, _) in stats.take(files.length - _maxFiles)) {
        await f.delete().catchError((_) => f);
      }
    } catch (_) {}
  }
}
