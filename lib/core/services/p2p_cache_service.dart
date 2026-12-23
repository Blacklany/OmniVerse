import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// P2P streaming cache, kept in its own subdirectory of the system
/// temp directory so it can be measured and cleaned precisely.
///
/// Verified behavior (libtorrent_flutter 1.6.5):
/// - Without an explicit save path the engine writes to the system
///   temp directory; we pass this directory explicitly instead.
/// - `maxCacheBytes` caps the sliding-window cache while streaming.
/// - `disposeTorrent` on player exit stops streams, removes the
///   torrent and deletes its files.
/// - A force-kill / crash skips dispose, leaving residue in temp;
///   iOS may purge temp eventually but not promptly, so the app
///   clears this directory on every startup (no torrent can be
///   running yet at that point).
/// This is separate from downloaded music, which lives permanently
/// in <Documents>/OmniVerseMusic and is never touched here.
class P2pCacheService {
  P2pCacheService({Future<Directory> Function()? tempDir})
    : _tempDir = tempDir ?? getTemporaryDirectory;

  final Future<Directory> Function() _tempDir;

  static const String dirName = 'omniverse_p2p';

  Future<Directory> cacheDir() async {
    final temp = await _tempDir();
    final dir = Directory('${temp.path}/$dirName');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<int> sizeBytes() async {
    final dir = await cacheDir();
    var total = 0;
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        try {
          total += await entity.length();
        } catch (_) {}
      }
    }
    return total;
  }

  /// Delete everything inside the cache directory. Returns bytes freed.
  Future<int> clear() async {
    final dir = await cacheDir();
    var freed = 0;
    await for (final entity in dir.list(followLinks: false)) {
      try {
        if (entity is File) freed += await entity.length();
        if (entity is Directory) {
          await for (final f in entity.list(
            recursive: true,
            followLinks: false,
          )) {
            if (f is File) {
              try {
                freed += await f.length();
              } catch (_) {}
            }
          }
        }
        await entity.delete(recursive: true);
      } catch (_) {}
    }
    return freed;
  }

  /// Startup residue cleanup (force-kill leftovers). Safe at launch:
  /// no torrent session exists yet.
  Future<int> cleanupOnStartup() => clear();

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}
