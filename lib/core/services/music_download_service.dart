import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../models/media_models.dart';
import 'music_source_service.dart';

/// A finished download. Only the file name is persisted (the iOS
/// documents-container path can change between installs); the absolute
/// path is re-resolved against the current documents directory.
class DownloadedTrack {
  const DownloadedTrack({
    required this.trackId,
    required this.title,
    required this.artist,
    required this.fileName,
    required this.bytes,
    required this.qualityLabel,
    required this.downloadedAtMs,
  });

  final String trackId;
  final String title;
  final String artist;
  final String fileName;
  final int bytes;
  final String qualityLabel;
  final int downloadedAtMs;

  Map<String, dynamic> toJson() => {
    'trackId': trackId,
    'title': title,
    'artist': artist,
    'fileName': fileName,
    'bytes': bytes,
    'qualityLabel': qualityLabel,
    'downloadedAtMs': downloadedAtMs,
  };

  factory DownloadedTrack.fromJson(Map<String, dynamic> j) => DownloadedTrack(
    trackId: '${j['trackId'] ?? ''}',
    title: '${j['title'] ?? ''}',
    artist: '${j['artist'] ?? ''}',
    fileName: '${j['fileName'] ?? ''}',
    bytes: int.tryParse('${j['bytes'] ?? 0}') ?? 0,
    qualityLabel: '${j['qualityLabel'] ?? ''}',
    downloadedAtMs: int.tryParse('${j['downloadedAtMs'] ?? 0}') ?? 0,
  );

  static String encodeMap(Map<String, DownloadedTrack> map) =>
      jsonEncode(map.values.map((e) => e.toJson()).toList());

  static Map<String, DownloadedTrack> decodeMap(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final list = jsonDecode(raw) as List;
      final out = <String, DownloadedTrack>{};
      for (final e in list.whereType<Map>()) {
        final d = DownloadedTrack.fromJson(e.cast<String, dynamic>());
        if (d.trackId.isNotEmpty && d.fileName.isNotEmpty) {
          out[d.trackId] = d;
        }
      }
      return out;
    } catch (_) {
      return {};
    }
  }
}

enum TrackDownloadStatus { idle, downloading, done, failed }

/// Downloads resolved audio into <Documents>/OmniVerseMusic with
/// progress, writing to a .part file first so a failed download never
/// leaves a corrupt "finished" file behind.
class MusicDownloadService {
  MusicDownloadService({
    http.Client? client,
    Future<Directory> Function()? documentsDir,
  }) : _client = client ?? http.Client(),
       _documentsDir = documentsDir ?? getApplicationDocumentsDirectory;

  final http.Client _client;
  final Future<Directory> Function() _documentsDir;

  Future<Directory> musicDir() async {
    final docs = await _documentsDir();
    final dir = Directory('${docs.path}/OmniVerseMusic');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<File> fileFor(DownloadedTrack d) async =>
      File('${(await musicDir()).path}/${d.fileName}');

  /// "歌名 - 歌手.ext" with filesystem-hostile characters removed.
  static String fileNameFor(MusicTrack track, String format) {
    String clean(String s) => s
        .replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1F]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    var base = clean(track.title);
    final artist = clean(track.artist);
    if (artist.isNotEmpty) base = '$base - $artist';
    if (base.isEmpty) base = '未知歌曲';
    if (base.length > 80) base = base.substring(0, 80).trim();
    final ext = format.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    return '$base.${ext.isEmpty ? 'mp3' : ext}';
  }

  Future<DownloadedTrack> download({
    required MusicTrack track,
    required ResolvedAudio audio,
    Map<String, String>? headers,
    void Function(double? progress)? onProgress,
  }) async {
    final dir = await musicDir();
    final fileName = fileNameFor(track, audio.format);
    final target = File('${dir.path}/$fileName');
    if (await target.exists() && await target.length() > 0) {
      return DownloadedTrack(
        trackId: track.id,
        title: track.title,
        artist: track.artist,
        fileName: fileName,
        bytes: await target.length(),
        qualityLabel: audio.qualityLabel,
        downloadedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
    }
    final request = http.Request('GET', Uri.parse(audio.url));
    if (headers != null) request.headers.addAll(headers);
    final response = await _client
        .send(request)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('下载失败：HTTP ${response.statusCode}');
    }
    final total = response.contentLength ?? 0;
    final part = File('${target.path}.part');
    final sink = part.openWrite();
    var received = 0;
    try {
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(total > 0 ? received / total : null);
      }
      await sink.flush();
      await sink.close();
    } catch (e) {
      await sink.close();
      if (await part.exists()) await part.delete();
      throw Exception('下载中断：$e');
    }
    if (received == 0) {
      if (await part.exists()) await part.delete();
      throw Exception('下载失败：服务器返回了空文件');
    }
    // A tiny HTML/JSON error page is not audio.
    if (received < 10240) {
      final head = await part.openRead(0, 64).first;
      final text = String.fromCharCodes(head).trimLeft();
      if (text.startsWith('{') || text.startsWith('<')) {
        await part.delete();
        throw Exception('下载失败：音源返回的不是音频文件（可能被地区/版权拦截）');
      }
    }
    await part.rename(target.path);
    onProgress?.call(1);
    return DownloadedTrack(
      trackId: track.id,
      title: track.title,
      artist: track.artist,
      fileName: fileName,
      bytes: received,
      qualityLabel: audio.qualityLabel,
      downloadedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<void> delete(DownloadedTrack d) async {
    final f = await fileFor(d);
    if (await f.exists()) await f.delete();
  }
}
