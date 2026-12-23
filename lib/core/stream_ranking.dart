import 'models/media_models.dart';

/// Pure helpers for ordering / grouping Stremio playback streams and for
/// P2P pre-buffer decisions. Kept side-effect free so they are unit
/// tested without a torrent engine or a player.

bool isHeavyStream(StremioStream s) {
  final text = '${s.quality} ${s.name} ${s.title}'.toUpperCase();
  return text.contains('2160') ||
      text.contains('4K') ||
      text.contains('REMUX') ||
      text.contains('UHD');
}

bool is1080Stream(StremioStream s) {
  final text = '${s.quality} ${s.name} ${s.title}';
  return text.contains('1080');
}

/// Human warning for a stream, or null when nothing needs flagging.
/// Low-seeder torrents and 4K/REMUX files are the two cases that most
/// often stall P2P playback on a phone.
String? streamWarning(StremioStream s) {
  final parts = <String>[];
  if (s.isTorrent && s.seeders != null && s.seeders! < 10) {
    parts.add('做种仅 ${s.seeders}，可能很慢或播不动');
  }
  if (isHeavyStream(s)) {
    parts.add('4K/REMUX 体积大，P2P 需要更高带宽，建议优先 1080p');
  }
  return parts.isEmpty ? null : parts.join('；');
}

bool isLowSeeder(StremioStream s) =>
    s.isTorrent && s.seeders != null && s.seeders! < 10;

/// Sort: direct (debrid) links first, then torrents by seeder count
/// descending (unknown seeders last), lighter files before heavy ones
/// within the same seeder band.
List<StremioStream> sortStreams(List<StremioStream> input) {
  final list = List<StremioStream>.of(input);
  list.sort((a, b) {
    if (a.isDirect != b.isDirect) return a.isDirect ? -1 : 1;
    final sa = a.seeders ?? -1;
    final sb = b.seeders ?? -1;
    if (sa != sb) return sb.compareTo(sa);
    final ha = isHeavyStream(a) ? 1 : 0;
    final hb = isHeavyStream(b) ? 1 : 0;
    if (ha != hb) return ha.compareTo(hb);
    return a.name.compareTo(b.name);
  });
  return list;
}

/// Default recommendation: the most-seeded 1080p torrent; falling back
/// to any direct link, then the best-sorted stream overall.
StremioStream? recommendedStream(List<StremioStream> input) {
  if (input.isEmpty) return null;
  final sorted = sortStreams(input);
  final torrents1080 = sorted
      .where((s) => s.isTorrent && is1080Stream(s) && !isHeavyStream(s))
      .toList();
  if (torrents1080.isNotEmpty) return torrents1080.first;
  final direct = sorted.where((s) => s.isDirect).toList();
  if (direct.isNotEmpty) return direct.first;
  return sorted.first;
}

/// Group streams for the collapsible line picker: by addon/source,
/// then quality. Groups keep the sorted order inside.
Map<String, List<StremioStream>> groupStreams(List<StremioStream> input) {
  final groups = <String, List<StremioStream>>{};
  for (final s in sortStreams(input)) {
    final key = '${s.addonName} · ${s.quality}';
    groups.putIfAbsent(key, () => []).add(s);
  }
  return groups;
}

/// Pre-buffer gate for P2P playback. [downloadedBytes] is the torrent's
/// totalDone, [rateBytesPerSec] the current download rate.
/// Ready when enough head bytes are in, or when the rate is high
/// enough that playback will not starve, or after [waited] exceeds the
/// cap (never block forever on a slow swarm).
bool prebufferReady({
  required int downloadedBytes,
  required int rateBytesPerSec,
  required Duration waited,
  int targetBytes = 24 * 1024 * 1024,
  int fastRateBytesPerSec = 3 * 1024 * 1024,
  Duration maxWait = const Duration(seconds: 45),
}) {
  if (downloadedBytes >= targetBytes) return true;
  if (downloadedBytes >= 4 * 1024 * 1024 &&
      rateBytesPerSec >= fastRateBytesPerSec) {
    return true;
  }
  if (waited >= maxWait && downloadedBytes > 0) return true;
  return false;
}

double prebufferPercent(
  int downloadedBytes, {
  int targetBytes = 24 * 1024 * 1024,
}) => targetBytes <= 0
    ? 1
    : (downloadedBytes / targetBytes).clamp(0.0, 1.0);

/// True when playback is likely to starve: sustained rate below what a
/// 1080p stream needs (~800KB/s) after the initial grace period.
bool streamTooSlow({
  required int rateBytesPerSec,
  required Duration playingFor,
}) =>
    playingFor > const Duration(seconds: 20) &&
    rateBytesPerSec > 0 &&
    rateBytesPerSec < 800 * 1024;

/// File priorities for a multi-file torrent: only the target file
/// downloads (7), everything else is skipped (0). A negative/unknown
/// target keeps the engine default (all files at normal priority).
List<int> filePrioritiesFor(int fileCount, int targetIndex) {
  if (fileCount <= 0) return const [];
  if (targetIndex < 0 || targetIndex >= fileCount) {
    return List<int>.filled(fileCount, 4);
  }
  return List<int>.generate(fileCount, (i) => i == targetIndex ? 7 : 0);
}

String formatRate(int bytesPerSec) {
  if (bytesPerSec <= 0) return '0 KB/s';
  if (bytesPerSec < 1024 * 1024) {
    return '${(bytesPerSec / 1024).toStringAsFixed(0)} KB/s';
  }
  return '${(bytesPerSec / (1024 * 1024)).toStringAsFixed(1)} MB/s';
}
