import '../models/media_models.dart';

/// Generic music playback types. This build ships no builtin music
/// source: search / stream / lyrics all come from plugins the user
/// adds themselves (Eclipse Addon protocol, see MusicPluginService).
///
/// User-selectable audio quality preference. Whether a tier is actually
/// available depends on the user's plugin; the label shown is always
/// the tier actually obtained.
enum MusicQuality {
  auto('auto', '自动'),
  flac('flac', '无损 FLAC'),
  k320('320k', '320k'),
  k192('192k', '192k'),
  k128('128k', '128k');

  const MusicQuality(this.id, this.label);
  final String id;
  final String label;

  static MusicQuality fromId(String? id) => MusicQuality.values.firstWhere(
    (q) => q.id == id,
    orElse: () => MusicQuality.auto,
  );

  /// Tiers to try, highest first, starting at the selected tier
  /// (auto/flac start at lossless).
  List<MusicQuality> get degradeChain => switch (this) {
    MusicQuality.auto || MusicQuality.flac => const [
      MusicQuality.flac,
      MusicQuality.k320,
      MusicQuality.k192,
      MusicQuality.k128,
    ],
    MusicQuality.k320 => const [
      MusicQuality.k320,
      MusicQuality.k192,
      MusicQuality.k128,
    ],
    MusicQuality.k192 => const [MusicQuality.k192, MusicQuality.k128],
    MusicQuality.k128 => const [MusicQuality.k128],
  };
}

/// A resolved stream URL with the quality actually obtained.
class ResolvedAudio {
  const ResolvedAudio({
    required this.url,
    required this.qualityLabel,
    required this.format,
    required this.degraded,
  });
  final String url;

  /// Honest label, e.g. '无损 FLAC', '320kbps', '插件音源'.
  final String qualityLabel;

  /// File extension of the actual audio: mp3 / flac / m4a ...
  final String format;

  /// True when a lower tier than requested had to be used.
  final bool degraded;
}

String audioFormatFromUrl(String url, {String fallback = 'mp3'}) {
  final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  for (final ext in const ['flac', 'mp3', 'm4a', 'aac', 'ogg', 'wav', 'ape']) {
    if (path.endsWith('.$ext')) return ext;
  }
  return fallback;
}

/// Parses LRC lyric text into timed lines (generic; used when a
/// user-added plugin supplies lyrics).
List<MusicLyricLine> parseLrc(String raw) {
  final lines = <MusicLyricLine>[];
  final tag = RegExp(r'\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\]');
  for (final rawLine in raw.split('\n')) {
    final matches = tag.allMatches(rawLine).toList();
    if (matches.isEmpty) continue;
    final text = rawLine.replaceAll(tag, '').trim();
    if (text.isEmpty) continue;
    for (final m in matches) {
      final min = int.parse(m.group(1)!);
      final sec = int.parse(m.group(2)!);
      var ms = 0;
      final frac = m.group(3);
      if (frac != null) {
        ms = int.parse(frac.padRight(3, '0').substring(0, 3));
      }
      lines.add(
        MusicLyricLine(
          timestamp: Duration(minutes: min, seconds: sec, milliseconds: ms),
          text: text,
        ),
      );
    }
  }
  lines.sort((a, b) => a.timestamp.compareTo(b.timestamp));
  return lines;
}

String normalizeTrackName(String s) {
  var out = s.toLowerCase();
  out = out.replaceAll(RegExp(r'\(.*?\)|（.*?）|\[.*?\]'), '');
  out = out.replaceAll(RegExp(r'feat\.?.*$'), '');
  out = out.replaceAll(RegExp(r'[\s\-_·・,，.。!！?？:：;；/\\|"\x27’‘“”]'), '');
  return out;
}

/// Strict title+artist match, used to match imported playlist entries
/// against tracks from the user's own plugins: never just take
/// result #1.
MusicTrack? strictMatch(
  List<MusicTrack> candidates,
  String title,
  String artist,
) {
  final nt = normalizeTrackName(title);
  final na = normalizeTrackName(artist);
  if (nt.isEmpty) return null;
  MusicTrack? containsMatch;
  for (final c in candidates) {
    final ct = normalizeTrackName(c.title);
    final ca = normalizeTrackName(c.artist);
    final artistOk =
        na.isEmpty ||
        ca.isEmpty ||
        ca.contains(na) ||
        na.contains(ca) ||
        na.split('/').any((a) => a.isNotEmpty && ca.contains(a));
    if (!artistOk) continue;
    if (ct == nt) return c;
    if (containsMatch == null && (ct.contains(nt) || nt.contains(ct))) {
      containsMatch = c;
    }
  }
  return containsMatch;
}
