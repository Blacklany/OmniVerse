import 'package:flutter_test/flutter_test.dart';
import 'package:omniverse/core/data/seed_data.dart';
import 'package:omniverse/core/models/media_models.dart';
import 'package:omniverse/core/services/book_source_service.dart';
import 'package:omniverse/core/services/iptv_service.dart';
import 'package:omniverse/core/services/playlist_import_service.dart';
import 'package:omniverse/core/services/subtitle_service.dart';

void main() {
  group('SubtitleService SRT/VTT parser', () {
    test('parses bilingual SRT cues and locates active cue with offset', () {
      const srt = '''
1
00:00:01,000 --> 00:00:05,000
你好，星幕影院
Hello, OmniVerse

2
00:00:06,000 --> 00:00:10,000
第二句中文字幕
''';
      final cues = SubtitleService.parseSrtOrVtt(srt);
      expect(cues.length, 2);
      expect(cues.first.text, '你好，星幕影院');
      expect(cues.first.secondaryText, 'Hello, OmniVerse');

      final active = SubtitleService.activeCueAt(
        cues,
        const Duration(seconds: 2),
        0,
      );
      expect(active?.text, '你好，星幕影院');
    });
  });

  group('IptvService M3U parser', () {
    test('parses EXTINF attributes and stream URLs', () {
      const m3u = '''
#EXTM3U
#EXTINF:-1 tvg-id="demo1" tvg-logo="https://example.com/logo.png" group-title="4K测试",4K Demo TV
https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8
''';
      final channels = IptvService.parseM3u(m3u);
      expect(channels.length, 1);
      expect(channels.first.name, '4K Demo TV');
      expect(channels.first.group, '4K测试');
      expect(channels.first.tvgId, 'demo1');
      expect(channels.first.resolution, '4K');
    });
  });

  group('BookSourceService Legado parser', () {
    test('parses Legado JSON template and purifies content', () {
      final svc = BookSourceService();
      final sources = svc.parseLegadoJson(SeedData.sampleLegadoJsonTemplate);
      expect(sources.length, 1);
      expect(sources.first.bookSourceName, contains('示例书源'));
      final clean = BookSourceService.purifyContent(
        '正文内容\n广告请勿点击',
        r'##广告.*##',
      );
      expect(clean, '正文内容');
    });
  });

  group('PlaylistImportService platform detection & matching', () {
    final svc = PlaylistImportService();

    test('detects all 10 major domestic and global platforms', () {
      expect(svc.detectPlatform('https://y.qq.com/n/ryqq/playlist/123'),
          PlaylistImportPlatform.qqMusic);
      expect(svc.detectPlatform('https://music.163.com/#/playlist?id=123'),
          PlaylistImportPlatform.netease);
      expect(svc.detectPlatform('https://tidal.com/browse/playlist/abc'),
          PlaylistImportPlatform.tidal);
      expect(svc.detectPlatform('https://open.spotify.com/playlist/xyz'),
          PlaylistImportPlatform.spotify);
      expect(svc.detectPlatform('https://www.kuwo.cn/playlist_detail/1'),
          PlaylistImportPlatform.kuwo);
      expect(svc.detectPlatform('https://www.kugou.com/yy/special/single/1.html'),
          PlaylistImportPlatform.kugou);
      expect(svc.detectPlatform('https://music.apple.com/cn/playlist/abc'),
          PlaylistImportPlatform.appleMusic);
      expect(svc.detectPlatform('https://music.youtube.com/playlist?list=PL1'),
          PlaylistImportPlatform.youtubeMusic);
      expect(svc.detectPlatform('https://bodian.kuwo.cn/share/123'),
          PlaylistImportPlatform.bodian);
      expect(svc.detectPlatform('https://music.douyin.com/qishui/share/1'),
          PlaylistImportPlatform.qishui);
    });

    test('matches plain text track list against catalog', () async {
      final (_, _, items) = await svc.parseInput(
        '星海漫游 (Neon Drift) - 林屿\nVelvet Horizon - Aria Chen',
      );
      final matched = svc.matchTracks(items, SeedData.defaultTracks());
      expect(matched.length, 2);
      expect(matched.first.matchedTrack, isNotNull);
      expect(matched.first.confidence, greaterThanOrEqualTo(0.8));
    });
  });
}
