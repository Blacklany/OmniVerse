
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:omniverse/core/data/app_defaults.dart';
import 'package:omniverse/core/orientation_policy.dart';
import 'package:omniverse/core/models/media_models.dart';
import 'package:omniverse/core/services/app_state.dart';
import 'package:omniverse/core/services/book_source_service.dart';
import 'package:omniverse/core/services/iptv_service.dart';
import 'package:omniverse/core/services/music_download_service.dart';
import 'package:omniverse/core/services/music_plugin_service.dart';
import 'package:omniverse/core/services/novel_chart_service.dart';
import 'package:omniverse/core/services/music_source_service.dart';
import 'package:omniverse/core/services/playlist_import_service.dart';
import 'package:omniverse/core/services/stremio_service.dart';
import 'package:omniverse/core/services/subtitle_service.dart';
import 'package:omniverse/core/services/tvbox_service.dart';
import 'package:omniverse/widgets/shared_widgets.dart';
import 'package:omniverse/core/url_normalize.dart';

http.Response jsonRes(Object body, [int status = 200]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
http.Response textRes(String body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(body), status);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('defaults', () {
    test('real defaults only, Torrentio included, builtin sources present', () {
      final addons = AppDefaults.defaultStremioAddons();
      expect(addons.map((a) => a.id), containsAll([
        'com.linvo.cinemeta',
        'org.stremio.opensubtitlesv3',
        'com.stremio.torrentio.addon',
      ]));
      final torrentio = addons.firstWhere((a) => a.id.contains('torrentio'));
      expect(torrentio.manifestUrl, 'https://torrentio.strem.fun/manifest.json');
      expect(torrentio.resources, contains('stream'));
      for (final a in addons) {
        expect(a.manifestUrl, startsWith('https://'));
        expect(a.manifestUrl, isNot(contains('.local')));
      }
      final plugins = AppDefaults.defaultMusicPlugins();
      expect(plugins.map((p) => p.id),
          containsAll([AppDefaults.kuwoPluginId, AppDefaults.neteasePluginId]));
      expect(plugins.every((p) => p.isBuiltin), isTrue);
    });

    test('fresh AppState has empty shelves and zero stats', () {
      final state = AppState();
      expect(state.books, isEmpty);
      expect(state.bookSources, isEmpty);
      expect(state.iptvChannels, isEmpty);
      expect(state.iptvSources, isEmpty);
      expect(state.playlists, isEmpty);
      expect(state.tracks, isEmpty);
      expect(state.mediaCatalog, isEmpty);
      expect(state.totalMusicMinutes, 0);
      expect(state.totalVideoHours, 0);
      expect(state.totalChaptersRead, 0);
      state.dispose();
    });
  });

  group('orientation', () {
    test('portrait everywhere, landscape only for video player', () {
      expect(OrientationPolicy.portrait, [DeviceOrientation.portraitUp]);
      expect(OrientationPolicy.landscape, [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    });
  });

  group('kuwo', () {
    test('search parses abslist and keeps kwcdn cover on http', () async {
      late Uri seen;
      final svc = BuiltinMusicService(client: MockClient((req) async {
        seen = req.url;
        return jsonRes({
          'abslist': [
            {
              'MUSICRID': 'MUSIC_12345',
              'NAME': '晴天',
              'ARTIST': '周杰伦',
              'ALBUM': '叶惠美',
              'DURATION': '269',
              'web_albumpic_short': '120/55/abc.jpg',
            }
          ]
        });
      }));
      final tracks = await svc.searchKuwo('周杰伦');
      expect(seen.host, 'search.kuwo.cn');
      expect(tracks.single.id, 'kuwo:12345');
      expect(tracks.single.source, 'kuwo');
      expect(tracks.single.artworkUrl,
          'http://img1.kwcdn.kuwo.cn/star/albumcover/500/55/abc.jpg');
    });

    test('stream degrades 320 -> 128', () async {
      final urls = <String>[];
      final svc = BuiltinMusicService(client: MockClient((req) async {
        urls.add(req.url.toString());
        if (req.url.queryParameters['bitrate'] == '320') {
          return jsonRes({'code': 403, 'data': {}});
        }
        return jsonRes({'code': 200, 'data': {'url': 'https://cdn.test/a.mp3'}});
      }));
      expect(await svc.resolveKuwo('123'), 'https://cdn.test/a.mp3');
      expect(urls.length, 2);
      expect(urls.first, contains('source=kwplayer_ar_4.4.2.7_B_nuoweida_vh.apk'));
      expect(urls.first, contains('type=convert_url_with_sign'));
    });

    test('stream falls back to wapi when nmobi fails', () async {
      final svc = BuiltinMusicService(client: MockClient((req) async {
        if (req.url.host == 'wapi.kuwo.cn') {
          return jsonRes({'code': 200, 'data': {'url': 'https://cdn.test/w.mp3'}});
        }
        return jsonRes({'code': 500}, 500);
      }));
      expect(await svc.resolveKuwo('9'), 'https://cdn.test/w.mp3');
    });

    test('lyrics parse lrclist', () async {
      final svc = BuiltinMusicService(client: MockClient((req) async =>
          jsonRes({
            'data': {
              'lrclist': [
                {'time': '1.5', 'lineLyric': '第一句'},
                {'time': '4', 'lineLyric': '第二句'},
              ]
            }
          })));
      final lines = await svc.lyricsKuwo('1');
      expect(lines.length, 2);
      expect(lines.first.timestamp, const Duration(milliseconds: 1500));
    });
  });

  group('netease', () {
    test('search parses songs/artists/album', () async {
      final svc = BuiltinMusicService(client: MockClient((req) async => jsonRes({
            'code': 200,
            'result': {
              'songs': [
                {
                  'id': 42,
                  'name': '稻香',
                  'ar': [{'name': '周杰伦'}],
                  'al': {'name': '魔杰座', 'picUrl': 'https://p.test/x.jpg'},
                  'dt': 223000,
                }
              ]
            }
          })));
      final tracks = await svc.searchNetease('稻香');
      expect(tracks.single.id, 'netease:42');
      expect(tracks.single.durationSeconds, 223);
    });

    test('GDStudio success and outer-url fallback', () async {
      final ok = BuiltinMusicService(client: MockClient((req) async =>
          jsonRes({'url': 'https://cdn.test/n.mp3'})));
      expect(await ok.resolveNetease('42'), 'https://cdn.test/n.mp3');
      final down = BuiltinMusicService(
          client: MockClient((req) async => textRes('down', 521)));
      expect(await down.resolveNetease('42'),
          'https://music.163.com/song/media/outer/url?id=42.mp3');
    });

    test('lyrics merge translation', () async {
      final svc = BuiltinMusicService(client: MockClient((req) async => jsonRes({
            'code': 200,
            'lrc': {'lyric': '[00:01.00]hello\n[00:03.50]world'},
            'tlyric': {'lyric': '[00:01.00]你好'},
          })));
      final lines = await svc.lyricsNetease('1');
      expect(lines.length, 2);
      expect(lines.first.translation, '你好');
      expect(lines.last.timestamp, const Duration(milliseconds: 3500));
    });

    test('strict match rejects wrong artist, never blind first', () {
      MusicTrack t(String id, String title, String artist) => MusicTrack(
            id: id, title: title, artist: artist, album: '',
            durationSeconds: 0, paletteStart: 0, paletteEnd: 0,
          );
      final candidates = [t('a', '晴天', '翻唱歌手'), t('b', '晴天', '周杰伦')];
      expect(
          BuiltinMusicService.strictMatch(candidates, '晴天', '周杰伦')?.id, 'b');
      expect(
          BuiltinMusicService.strictMatch([candidates.first], '晴天', '周杰伦'),
          isNull);
    });
  });

  group('music plugins', () {
    test('eclipse install + search + stream', () async {
      final svc = MusicPluginService(client: MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/manifest.json')) {
          return jsonRes({
            'id': 'test.eclipse', 'name': 'Test Eclipse', 'version': '1.2',
            'description': 'd', 'resources': ['search', 'stream'],
          });
        }
        if (path.endsWith('/search')) {
          expect(req.url.queryParameters['q'], 'hello');
          return jsonRes({
            'tracks': [
              {'id': 't1', 'title': 'Song', 'artist': 'Singer', 'duration': '200'}
            ]
          });
        }
        if (path.contains('/stream/')) {
          return jsonRes({'url': 'https://cdn.test/s.mp3'});
        }
        return textRes('no', 404);
      }));
      final plugin = await svc.installFromUrl('https://plugins.test/eclipse');
      expect(plugin.format, MusicPluginFormat.eclipse);
      final tracks = await svc.searchTracks(plugin, 'hello');
      expect(tracks.single.source, 'test.eclipse');
      expect(await svc.resolveStreamUrl(plugin, tracks.single.id),
          'https://cdn.test/s.mp3');
    });

    test('eclipse root url (SpotiFLAC shape) + tolerant manifest', () async {
      final seen = <String>[];
      final svc = MusicPluginService(client: MockClient((req) async {
        seen.add(req.url.toString());
        if (req.url.path.endsWith('/manifest.json')) {
          return jsonRes({
            'id': 'spotiflac.eclipse',
            'displayName': 'ClaudiFLAC',
            'version': 3,
            'resources': {'search': true, 'stream': true},
            'settings': {
              'quality': {'type': 'select', 'default': 'flac'}
            },
          });
        }
        return textRes('no', 404);
      }));
      final plugin = await svc.installFromUrl(
        'https://spotiflac-eclipse.example.dev/?token=abc',
      );
      expect(plugin.name, 'ClaudiFLAC');
      expect(plugin.format, MusicPluginFormat.eclipse);
      expect(seen.first, contains('/manifest.json?token=abc'));
    });

    test('placeholder plugin URL rejected with clear error', () async {
      final svc = MusicPluginService(client: MockClient((_) async => textRes('{}')));
      expect(() => svc.installFromUrl('https://example.com/manifest.json'),
          throwsA(isA<FormatException>()));
      expect(() => svc.installFromUrl(''), throwsA(isA<FormatException>()));
    });

    test('spotiflac registry recognized honestly', () async {
      final svc = MusicPluginService(client: MockClient((req) async => jsonRes({
            'extensions': [
              {'id': 'ext1', 'name': 'Ext One', 'version': '1.0'}
            ]
          })));
      final plugin =
          await svc.installFromUrl('https://plugins.test/registry.json');
      expect(plugin.format, MusicPluginFormat.spotiflac);
      expect(() => svc.searchTracks(plugin, 'x'), throwsException);
    });
  });

  group('stremio', () {
    test('manifest install preserves debrid config path segment', () async {
      late Uri seen;
      final svc = StremioService(client: MockClient((req) async {
        seen = req.url;
        return jsonRes({
          'id': 'com.stremio.torrentio.addon',
          'name': 'Torrentio',
          'version': '0.0.15',
          'resources': ['stream'],
          'types': ['movie', 'series'],
          'catalogs': [],
        });
      }));
      final addon = await svc.fetchManifest(
          'https://torrentio.strem.fun/qualityfilter=cam|debrid=key123/manifest.json');
      expect(seen.path, contains('/manifest.json'));
      expect(addon.baseUrl,
          'https://torrentio.strem.fun/qualityfilter=cam|debrid=key123');
    });

    test('catalog + torrent/direct stream parsing', () async {
      final svc = StremioService(client: MockClient((req) async {
        if (req.url.path.contains('/catalog/')) {
          return jsonRes({
            'metas': [
              {
                'id': 'tt0111161', 'type': 'movie', 'name': 'The Shawshank Redemption',
                'releaseInfo': '1994', 'imdbRating': '9.3',
                'poster': 'https://p.test/s.jpg',
              }
            ]
          });
        }
        return jsonRes({
          'streams': [
            {
              'name': 'Torrentio\n1080p',
              'title': 'Movie.1080p.WEB-DL\n👤 120 💾 2.5 GB',
              'infoHash': 'abcdef0123456789abcdef0123456789abcdef01',
              'fileIdx': 0,
              'sources': ['tracker:udp://tracker.test:1337/announce', 'dht:abc'],
            },
            {
              'name': 'Debrid 1080p', 'title': 'Movie 1080p',
              'url': 'https://cdn.test/movie.mp4',
            },
          ]
        });
      }));
      const addon = StremioAddon(
        id: 'com.stremio.torrentio.addon', name: 'Torrentio', version: '1',
        manifestUrl: 'https://torrentio.strem.fun/manifest.json',
        description: '', resources: ['catalog', 'stream'],
        catalogs: [{'type': 'movie', 'id': 'top', 'name': 'Top'}],
      );
      final catalog = await svc.fetchCatalog(addon, type: 'movie', search: 'shawshank');
      expect(catalog.single.year, 1994);
      final streams = await svc.fetchStreams([addon], type: 'movie', id: 'tt0111161');
      expect(streams.length, 2);
      expect(streams.first.isDirect, isTrue); // direct first
      final torrent = streams.firstWhere((s) => s.isTorrent);
      expect(torrent.seeders, 120);
      expect(torrent.sizeLabel, '2.5 GB');
      expect(torrent.magnetUrl, startsWith('magnet:?xt=urn:btih:abcdef'));
      expect(torrent.magnetUrl, contains('tr=udp'));
    });

    test('invalid manifest throws', () async {
      final svc = StremioService(
          client: MockClient((_) async => jsonRes({'hello': 'world'})));
      expect(() => svc.fetchManifest('https://x.test/manifest.json'),
          throwsA(isA<FormatException>()));
    });
  });

  group('legado', () {
    const sourceJson = """
    [{"bookSourceName":"测试源","bookSourceUrl":"https://books.test",
      "searchUrl":"/search?q={{key}}",
      "ruleSearch":{"bookList":".item","name":"a@text","author":".author@text","bookUrl":"a@href"},
      "ruleToc":{"chapterList":".toc a","chapterName":"text","chapterUrl":"href"},
      "ruleContent":{"content":"#content@html##广告.*##"}}]
    """;
    test('import validates and rejects empty object', () {
      final svc = BookSourceService(client: MockClient((_) async => textRes('')));
      expect(svc.parseLegadoJson(sourceJson).single.bookSourceName, '测试源');
      expect(() => svc.parseLegadoJson('{}'), throwsA(isA<FormatException>()));
      expect(() => svc.parseLegadoJson(''), throwsA(isA<FormatException>()));
    });

    test('gbk decode and self-match/index selectors', () async {
      // 中文 in GBK bytes with a gbk meta declaration.
      final bytes = <int>[
        ...'<meta charset=gbk>'.codeUnits,
        214, 208, 206, 196,
      ];
      expect(BookSourceService.decodeBody(bytes), contains('中文'));
      final svc = BookSourceService(client: MockClient((req) async {
        return textRes(
            '<ul><li class="hot_4_item"><a href="/x">甲</a><a href="/book/9">斗破苍穹</a></li></ul>');
      }));
      final source = svc.parseLegadoJson(
        '[{"bookSourceName":"源","bookSourceUrl":"https://books.test",'
        '"searchUrl":"/s?q={{key}}",'
        '"ruleSearch":{"bookList":"class.hot_4_item",'
        '"name":"tag.a.1@text","bookUrl":"class.hot_4_item@tag.a.1@href"}}]',
      ).single;
      final found = await svc.searchBooks(source, '斗破');
      expect(found.single.title, '斗破苍穹');
      expect(found.single.bookUrl, 'https://books.test/book/9');
    });

    test('search -> toc -> content chain', () async {
      final svc = BookSourceService(client: MockClient((req) async {
        final path = req.url.path;
        if (path == '/search') {
          return textRes(
              '<div class="item"><a href="/book/1">斗破苍穹</a><span class="author">天蚕土豆</span></div>');
        }
        if (path == '/book/1') {
          return textRes(
              '<div class="toc"><a href="/book/1/1">第一章</a><a href="/book/1/2">第二章</a></div>');
        }
        return textRes('<div id="content">正文第一段<br>正文第二段 广告xxx</div>');
      }));
      final source = svc.parseLegadoJson(sourceJson).single;
      final found = await svc.searchBooks(source, '斗破');
      expect(found.single.title, '斗破苍穹');
      expect(found.single.chapters, isEmpty);
      final detailed = await svc.fetchBookDetail(source, found.single);
      expect(detailed.chapters.length, 2);
      final content =
          await svc.fetchChapterContent(source, detailed.chapters.first);
      expect(content, contains('正文第一段'));
      expect(content, isNot(contains('广告')));
    });
  });

  group('iptv', () {
    test('m3u parse with attrs, UA, epg header', () {
      const m3u = """
#EXTM3U x-tvg-url="https://epg.test/guide.xml"
#EXTINF:-1 tvg-id="cctv1" tvg-logo="https://logo.test/1.png" group-title="央视",CCTV-1 综合
#EXTVLCOPT:http-user-agent=MyUA/1.0
https://stream.test/cctv1.m3u8
#EXTINF:-1 group-title="News, World",News Channel
https://stream.test/news.m3u8
""";
      final channels = IptvService.parseM3u(m3u);
      expect(channels.length, 2);
      expect(channels.first.tvgId, 'cctv1');
      expect(channels.first.userAgent, 'MyUA/1.0');
      expect(channels.first.resolution, isEmpty);
      expect(channels.last.group, 'News, World');
      expect(IptvService.epgUrlFromM3u(m3u), 'https://epg.test/guide.xml');
    });

    test('xtream login + channels', () async {
      final svc = IptvService(client: MockClient((req) async {
        final action = req.url.queryParameters['action'];
        if (action == 'get_live_categories') {
          return jsonRes([{'category_id': '1', 'category_name': '央视'}]);
        }
        return jsonRes([
          {'stream_id': 7, 'name': 'CCTV-1', 'category_id': '1', 'epg_channel_id': 'cctv1'}
        ]);
      }));
      final channels = await svc.fetchXtreamCodes(
          server: 'iptv.test:8080', username: 'u', password: 'p');
      expect(channels.single.group, '央视');
      expect(channels.single.streamUrl, contains('/live/u/p/7.m3u8'));
    });

    test('xmltv parse and ping honesty', () async {
      const xml = """
<tv><programme channel="cctv1" start="20261222200000 +0800" stop="20261222210000 +0800">
<title>新闻联播</title><desc>晚间新闻</desc></programme></tv>""";
      final programs = IptvService.parseXmltv(xml);
      expect(programs['cctv1']!.single.title, '新闻联播');
      const ch = IptvChannel(
          id: 'c1', name: 'C', group: 'g', streamUrl: 'https://s.test/x.m3u8');
      final dead = IptvService(client: MockClient((_) async => textRes('no', 404)));
      expect(await dead.pingChannel(ch), -1);
      final alive = IptvService(client: MockClient((_) async => textRes('ok')));
      expect(await alive.pingChannel(ch), greaterThan(0));
    });
  });

  group('playlist import', () {
    test('text/json/m3u/csv parse, platform link errors honestly', () async {
      final svc = PlaylistImportService(
          client: MockClient((_) async => textRes('{}')));
      final text = await svc.parseInput('晴天 - 周杰伦\n稻香 - 周杰伦');
      expect(text.$3.length, 2);
      final single = await svc.parseInput('晴天 - 周杰伦');
      expect(single.$3.single.rawTitle, '晴天');
      final json = await svc.parseInput(
          '[{"title":"A","artist":"B"},{"title":"C","artist":"D"}]');
      expect(json.$3.length, 2);
      final m3u = await svc.parseInput(
          '#EXTM3U\n#EXTINF:-1,周杰伦 - 晴天\nhttps://x.test/a.mp3');
      expect(m3u.$3.single.rawTitle, '晴天');
      final csv = await svc.parseInput('title,artist\n晴天,周杰伦');
      expect(csv.$3.single.rawArtist, '周杰伦');
      expect(
        () => svc.parseInput('https://open.spotify.com/playlist/abc'),
        throwsA(isA<FormatException>()),
      );
    });

    test('matchOnline strict-matches kuwo, unmatched stays unmatched', () async {
      final music = BuiltinMusicService(client: MockClient((req) async {
        if (req.url.host == 'search.kuwo.cn') {
          return jsonRes({
            'abslist': [
              {'MUSICRID': 'MUSIC_1', 'NAME': '晴天', 'ARTIST': '周杰伦'}
            ]
          });
        }
        return jsonRes({'code': 200, 'result': {'songs': []}});
      }));
      final svc = PlaylistImportService(
          client: MockClient((_) async => textRes('{}')), musicService: music);
      final matched = await svc.matchOnline([
        const ImportedTrackCandidate(rawTitle: '晴天', rawArtist: '周杰伦'),
        const ImportedTrackCandidate(rawTitle: '不存在的歌xyz', rawArtist: '无名'),
      ]);
      expect(matched.first.matchedTrack?.source, 'kuwo');
      expect(matched.last.matchedTrack, isNull);
    });
  });

  group('subtitles', () {
    test('srt/vtt parse, empty search fabricates nothing', () async {
      const srt = '1\n00:00:01,000 --> 00:00:03,000\n你好世界\n\n'
          '2\n00:00:04,000 --> 00:00:06,000\n第二句\n';
      final cues = SubtitleService.parseSrtOrVtt(srt);
      expect(cues.length, 2);
      expect(cues.first.text, '你好世界');
      final svc = SubtitleService(
          client: MockClient((_) async => jsonRes({'subtitles': []})));
      final results = await svc.searchSubtitles(
        query: 'Movie', mediaId: 'tt0111161', mediaType: 'movie',
        providers: AppDefaults.defaultSubtitleProviders(),
      );
      expect(results, isEmpty);
    });

    test('chinese subtitles survive sorting before truncation', () async {
      // OpenSubtitles groups by language: 100 Dutch first, Chinese last.
      final subs = <Map<String, dynamic>>[
        for (var i = 0; i < 100; i++)
          {'id': 'nld$i', 'lang': 'nld', 'url': 'https://s.test/nld$i.srt'},
        {'id': 'eng1', 'lang': 'eng', 'url': 'https://s.test/eng.srt'},
        {'id': 'zho1', 'lang': 'zho', 'url': 'https://s.test/zho.srt'},
        {'id': 'zht1', 'lang': 'zht', 'url': 'https://s.test/zht.srt'},
      ];
      final svc = SubtitleService(
          client: MockClient((_) async => jsonRes({'subtitles': subs})));
      final results = await svc.searchSubtitles(
        query: 'Movie', mediaId: 'tt1', mediaType: 'movie',
        providers: AppDefaults.defaultSubtitleProviders(),
      );
      expect(results.first.language, '简体中文');
      expect(results[1].language, '繁体中文');
      expect(results.where((r) => r.language.contains('中文')).length, 2);
    });

    test('by-title chain: cinemeta match -> imdb -> chinese first', () async {
      final svc = SubtitleService(client: MockClient((req) async {
        final url = req.url.toString();
        if (url.contains('v3-cinemeta')) {
          // Real Cinemeta: Chinese query returns English-named metas.
          return jsonRes({'metas': [
            {'id': 'tt7605074', 'name': 'The Wandering Earth', 'type': 'movie', 'year': '2019'},
            {'id': 'tt13539646', 'name': 'The Wandering Earth II', 'type': 'movie', 'year': '2023'},
          ]});
        }
        if (url.contains('opensubtitles')) {
          expect(url, contains('/subtitles/movie/tt7605074.json'));
          return jsonRes({'subtitles': [
            {'id': 'n1', 'lang': 'nld', 'url': 'https://s.test/n.srt'},
            {'id': 'z1', 'lang': 'zho', 'url': 'https://s.test/z.srt'},
          ]});
        }
        return textRes('not found', 404);
      }));
      final outcome = await svc.searchOnlineByTitle(
        rawTitle: '流浪地球 · 第1集',
        providers: AppDefaults.defaultSubtitleProviders(),
      );
      expect(outcome.imdbId, 'tt7605074');
      expect(outcome.chineseCount, 1);
      expect(outcome.items.first.language, '简体中文');
      expect(SubtitleService.cleanTitleForSearch('Dune · S01E02 xxx'), 'Dune');
      expect(SubtitleService.parseEpisode('剧 第2季第3集'),
          (season: 2, episode: 3));
    });

    test('chinese title matches english-named cinemeta entry', () async {
      // Regression: 肖申克的救赎 -> The Shawshank Redemption (tt0111161),
      // OpenSubtitles has 0 Chinese / 35 English for it. The match used
      // to score 0 (Chinese vs English name) and report not found.
      final svc = SubtitleService(client: MockClient((req) async {
        final url = req.url.toString();
        if (url.contains('v3-cinemeta')) {
          return jsonRes({'metas': [
            {'id': 'tt0111161', 'name': 'The Shawshank Redemption', 'type': 'movie', 'year': '1994'},
          ]});
        }
        if (url.contains('opensubtitles')) {
          expect(url, contains('/subtitles/movie/tt0111161.json'));
          return jsonRes({'subtitles': [
            for (var i = 0; i < 35; i++)
              {'id': 'e$i', 'lang': 'eng', 'url': 'https://s.test/e$i.srt'},
            {'id': 'n1', 'lang': 'nld', 'url': 'https://s.test/n.srt'},
          ]});
        }
        return textRes('not found', 404);
      }));
      final outcome = await svc.searchOnlineByTitle(
        rawTitle: '肖申克的救赎',
        providers: AppDefaults.defaultSubtitleProviders(),
      );
      expect(outcome.imdbId, 'tt0111161');
      expect(outcome.chineseCount, 0);
      expect(outcome.items.first.language, 'English');
      expect(outcome.message, contains('没有中文字幕'));
      expect(outcome.message, contains('English 35'));
    });

    test('english tracks survive cap quota and manual imdb search', () async {
      final svc = SubtitleService(client: MockClient((req) async {
        final url = req.url.toString();
        if (url.contains('opensubtitles')) {
          return jsonRes({'subtitles': [
            for (var i = 0; i < 100; i++)
              {'id': 'z$i', 'lang': 'zho', 'url': 'https://s.test/z$i.srt'},
            for (var i = 0; i < 30; i++)
              {'id': 'e$i', 'lang': 'eng', 'url': 'https://s.test/e$i.srt'},
          ]});
        }
        return textRes('not found', 404);
      }));
      final outcome = await svc.searchOnlineByTitle(
        rawTitle: 'tt0111161',
        providers: AppDefaults.defaultSubtitleProviders(),
      );
      expect(outcome.imdbId, 'tt0111161');
      expect(
        outcome.items.where((i) => i.language == 'English').length,
        greaterThanOrEqualTo(20),
      );
    });

    test('ass parse and cue hit with offset', () {
      const ass = '[Events]\n'
          'Dialogue: 0,0:00:01.00,0:00:03.00,Default,,0,0,0,,{\\an8}你好\\NHello\n'
          'Dialogue: 0,0:00:04.00,0:00:06.00,Default,,0,0,0,,第二句\n';
      final cues = SubtitleService.parseAss(ass);
      expect(cues.length, 2);
      expect(cues.first.text, '你好');
      expect(cues.first.secondaryText, 'Hello');
      expect(
        SubtitleService.activeCueAt(
                cues, const Duration(milliseconds: 1500), 0)
            ?.text,
        '你好',
      );
      expect(
        SubtitleService.activeCueAt(
            cues, const Duration(milliseconds: 3500), 0),
        isNull,
      );
    });
  });


  group('music quality + download', () {
    test('kuwo auto chain degrades flac -> 320 with honest label', () async {
      final bitrates = <String?>[];
      final svc = BuiltinMusicService(client: MockClient((req) async {
        bitrates.add(req.url.queryParameters['bitrate']);
        if (req.url.queryParameters['bitrate'] == '2000') {
          return jsonRes({'code': 403, 'data': {}});
        }
        return jsonRes({'code': 200, 'data': {'url': 'https://cdn.test/a.mp3'}});
      }));
      final audio = await svc.resolveKuwoQuality('1');
      expect(bitrates, ['2000', '320']);
      expect(audio?.qualityLabel, '320kbps');
      expect(audio?.degraded, isTrue);
      expect(audio?.format, 'mp3');
    });

    test('netease auto chain uses actual br label', () async {
      final brs = <String?>[];
      final svc = BuiltinMusicService(client: MockClient((req) async {
        brs.add(req.url.queryParameters['br']);
        if (req.url.queryParameters['br'] == '999') {
          return textRes('down', 521);
        }
        return jsonRes(
            {'url': 'https://cdn.test/n.mp3', 'br': '320', 'size': '100'});
      }));
      final audio = await svc.resolveNeteaseQuality('42');
      expect(brs, ['999', '320']);
      expect(audio.qualityLabel, '320kbps');
      expect(audio.degraded, isTrue);
      final flac = BuiltinMusicService(client: MockClient((_) async =>
          jsonRes({'url': 'https://cdn.test/n.flac', 'br': '1394'})));
      final lossless = await flac.resolveNeteaseQuality('42');
      expect(lossless.qualityLabel, contains('无损 FLAC'));
      expect(lossless.format, 'flac');
      expect(MusicQuality.k192.degradeChain,
          [MusicQuality.k192, MusicQuality.k128]);
      expect(BuiltinMusicService.neteaseBr(MusicQuality.k192), 320);
    });

    test('download writes file, sanitizes name, persists record', () async {
      final tmp = await Directory.systemTemp.createTemp('ov_dl_test');
      addTearDown(() => tmp.delete(recursive: true));
      final payload = List<int>.filled(20000, 7);
      final svc = MusicDownloadService(
        client: MockClient((_) async => http.Response.bytes(payload, 200)),
        documentsDir: () async => tmp,
      );
      const track = MusicTrack(
        id: 'kuwo:1',
        title: '晴天/现场版',
        artist: '周杰伦',
        album: '',
        durationSeconds: 269,
        paletteStart: 0,
        paletteEnd: 0,
        source: 'kuwo',
      );
      expect(MusicDownloadService.fileNameFor(track, 'flac'),
          '晴天 现场版 - 周杰伦.flac');
      final progresses = <double?>[];
      final record = await svc.download(
        track: track,
        audio: const ResolvedAudio(
          url: 'https://cdn.test/a.flac',
          qualityLabel: '无损 FLAC',
          format: 'flac',
          degraded: false,
        ),
        onProgress: progresses.add,
      );
      expect(record.bytes, 20000);
      expect(progresses.last, 1);
      final file = await svc.fileFor(record);
      expect(await file.exists(), isTrue);
      expect(file.path, contains('OmniVerseMusic'));
      final restored = DownloadedTrack.decodeMap(
          DownloadedTrack.encodeMap({record.trackId: record}));
      expect(restored[record.trackId]?.fileName, record.fileName);
      await svc.delete(record);
      expect(await file.exists(), isFalse);
    });
  });


  group('charts', () {
    test('apple chart parse ranks and artwork', () {
      final entries = BuiltinMusicService.parseAppleChart({
        'feed': {
          'results': [
            {'name': '葡萄成熟时', 'artistName': '陈奕迅', 'artworkUrl100': 'https://i.test/a.jpg'},
            {'name': '第二首', 'artistName': '歌手B'},
          ],
        },
      });
      expect(entries.length, 2);
      expect(entries.first.rank, 1);
      expect(entries.first.title, '葡萄成熟时');
      expect(entries.first.neteaseId, isNull);
    });

    test('netease chart parse keeps track id for direct play', () {
      final entries = BuiltinMusicService.parseNeteaseChart({
        'playlist': {
          'tracks': [
            {
              'id': 2163210456,
              'name': '两 难',
              'ar': [{'name': '加木'}],
              'al': {
                'picUrl':
                    'http://p2.music.126.net/abc/109951169686160429.jpg'
              },
              'dt': 200000,
            },
          ],
        },
      });
      expect(entries.single.neteaseId, '2163210456');
      expect(
        entries.single.artworkUrl,
        'https://p2.music.126.net/abc/109951169686160429.jpg?param=200y200',
      );
      expect(entries.single.toNeteaseTrack().source, 'netease');
      expect(entries.single.durationSeconds, 200);
    });

    test('qq chart parse title singer artwork duration, no netease id', () {
      final entries = BuiltinMusicService.parseQqChart({
        'songlist': [
          {
            'data': {
              'songname': '葡萄成熟时',
              'singer': [
                {'name': '陈奕迅'}
              ],
              'albummid': '003J6fvc0bVJon',
              'interval': 277,
            },
          },
          {
            'data': {'songname': '', 'singer': []}
          },
        ],
      });
      expect(entries.length, 1);
      expect(entries.single.title, '葡萄成熟时');
      expect(entries.single.artist, '陈奕迅');
      expect(entries.single.artworkUrl, contains('003J6fvc0bVJon'));
      expect(entries.single.durationSeconds, 277);
      expect(entries.single.neteaseId, isNull);
    });

    test('kugou chart parse authors cover size placeholder duration', () {
      final entries = BuiltinMusicService.parseKugouChart({
        'data': {
          'info': [
            {
              'songname': '小熊 (依然依然)',
              'authors': [
                {'author_name': '金志文'}
              ],
              'duration': 228,
              'trans_param': {
                'union_cover':
                    'http://imge.kugou.com/stdmusic/{size}/2026/cover.jpg',
              },
            },
          ],
        },
      });
      expect(entries.single.title, '小熊 (依然依然)');
      expect(entries.single.artist, '金志文');
      expect(entries.single.artworkUrl,
          'https://imge.kugou.com/stdmusic/240/2026/cover.jpg');
      expect(entries.single.durationSeconds, 228);
      expect(entries.single.neteaseId, isNull);
    });

    test('four chart sources are all different', () {
      expect(AppState.chartNames.length, 4);
      expect(AppState.chartNames.toSet().length, 4);
      expect(AppState.chartNames, contains('QQ音乐热歌榜'));
      expect(AppState.chartNames, contains('酷狗 TOP500'));
    });
  });


  group('novel charts', () {
    test('qidian ssr json parse with author and cover', () {
      const html = '<script id="vite-plugin-ssr_pageContext" '
          'type="application/json">{"pageContext":{"pageProps":{"pageData":'
          '{"records":[{"bName":"请勿高考时渡劫","rankNum":1,"cat":"都市",'
          '"rankCnt":"6.49万月票","bid":"1049898328","bAuth":"最白的乌鸦"},'
          '{"bName":"玄鉴仙族","rankNum":2,"cat":"仙侠","rankCnt":"6.35万月票",'
          '"bid":"1035420986","bAuth":"季越人"}]}}}}</script>';
      final entries = NovelChartService.parseQidian(html);
      expect(entries.length, 2);
      expect(entries.first.title, '请勿高考时渡劫');
      expect(entries.first.author, '最白的乌鸦');
      expect(entries.first.coverUrl, contains('1049898328'));
      expect(entries.first.metric, '6.49万月票');
    });

    test('zongheng dom parse title author cover metric', () {
      const html = '<div data-id="1336976" class="zh-modules-rank-book">'
          '<p class="book-rank--title-text"><a title="无敌天命" '
          'href="//www.zongheng.com/detail/1336976">无敌天命</a></p>'
          '<div class="rank-content-default__rank-text">12822</div>'
          '<a href="//home.zongheng.com/show/userInfo/1.html">青鸾峰上</a>'
          '<img src="https://static.zongheng.com/cover.jpg" class="animation-img">'
          '</div>'
          '<div data-id="1435440" class="zh-modules-rank-book">'
          '<p class="book-rank--title-text"><a title="齐天" '
          'href="//www.zongheng.com/detail/1435440">齐天</a></p></div>';
      final entries = NovelChartService.parseZongheng(html);
      expect(entries.length, 2);
      expect(entries.first.title, '无敌天命');
      expect(entries.first.author, '青鸾峰上');
      expect(entries.first.coverUrl, contains('static.zongheng.com'));
      expect(entries.first.metric, '12822 月票');
      expect(entries[1].rank, 2);
    });
  });

  group('tvbox', () {
    const configJson = '''
    // comment line
    {"sites":[
      {"key":"cms","name":"采集站","type":1,"api":"https://cms.test/api.php/provide/vod/","searchable":1},
      {"key":"xml","name":"XML站","type":0,"api":"https://xml.test/api.php/provide/vod/"},
      {"key":"spider","name":"爬虫站","type":3,"api":"csp_X","searchable":1}
    ],
    "parses":[{"name":"解析1","type":1,"url":"https://parse.test/?url="},
              {"name":"嗅探","type":0,"url":"https://sniff.test/"}],
    "lives":[{"name":"直播","url":"https://live.test/tv.txt"}],
    "flags":["youku","qq"]}
    ''';

    test('config parse, type3 labelled unsupported, warehouse', () {
      final svc = TvboxService();
      final config = svc.parseConfig(configJson);
      expect(config.sites.length, 3);
      expect(config.supportedSites, 2);
      expect(config.sites.last.supported, isFalse);
      expect(config.sites.last.supportLabel, contains('iOS 不支持'));
      expect(config.parses.length, 2);
      expect(config.lives.single.name, '直播');
      expect(config.flags, ['youku', 'qq']);
      final wh = TvboxService.warehouseUrls(
          '{"urls":[{"name":"仓1","url":"https://a.test/1.json"}]}');
      expect(wh.single.url, 'https://a.test/1.json');
      expect(() => svc.parseConfig('{"urls":[{"name":"仓","url":"https://a.test"}]}'),
          throwsFormatException);
    });

    test('json cms categories/search/detail and play groups', () async {
      final svc = TvboxService(client: MockClient((req) async {
        final q = req.url.queryParameters;
        if (q['ac'] == 'list') {
          return textRes('{"class":[{"type_id":1,"type_name":"电影"}]}');
        }
        return textRes('{"list":[{"vod_id":9,"vod_name":"测试片","vod_pic":"https://p.test/a.jpg",'
            '"vod_play_from":"线路A\$\$\$线路B",'
            '"vod_play_url":"第1集\$https://cdn.test/1.m3u8#第2集\$https://cdn.test/2.m3u8\$\$\$正片\$https://page.test/play/9"}]}');
      }));
      final site = svc.parseConfig(configJson).sites.first;
      expect((await svc.categories(site)).single.name, '电影');
      final vods = await svc.listVods(site, keyword: '测试');
      expect(vods.single.name, '测试片');
      expect(vods.single.playGroups.length, 2);
      expect(vods.single.playGroups.first.episodes.length, 2);
      expect(vods.single.playGroups.first.episodes.first.isDirect, isTrue);
      expect(vods.single.playGroups.last.episodes.single.isDirect, isFalse);
      expect((await svc.detail(site, '9'))!.id, '9');
    });

    test('xml cms parse', () async {
      final svc = TvboxService(client: MockClient((req) async {
        if (req.url.queryParameters['ac'] == 'list') {
          return textRes('<rss><class><ty id="2">剧集</ty></class></rss>');
        }
        return textRes('<rss><list><video><id>5</id><name><![CDATA[XML片]]></name>'
            '<pic>https://p.test/x.jpg</pic><type>剧集</type>'
            '<dl><dd flag="源A"><![CDATA[第1集\$https://cdn.test/x.m3u8]]></dd></dl>'
            '</video></list></rss>');
      }));
      final site = svc.parseConfig(configJson).sites[1];
      expect((await svc.categories(site)).single.name, '剧集');
      final vods = await svc.listVods(site);
      expect(vods.single.name, 'XML片');
      expect(vods.single.playGroups.single.from, '源A');
      expect(vods.single.playGroups.single.episodes.single.url,
          'https://cdn.test/x.m3u8');
    });

    test('parse type1 resolves, type0 unsupported, lives txt', () async {
      final svc = TvboxService(client: MockClient((req) async {
        return textRes('{"url":"https://cdn.test/real.m3u8"}');
      }));
      final config = svc.parseConfig(configJson);
      expect(
        await svc.resolveParse(config.parses.first, 'https://page.test/play/9'),
        'https://cdn.test/real.m3u8',
      );
      expect(
        () => svc.resolveParse(config.parses.last, 'https://page.test/play/9'),
        throwsException,
      );
      final channels = TvboxService.parseLiveTxt(
          '央视,#genre#\nCCTV1,https://live.test/cctv1.m3u8#https://live.test/cctv1b.m3u8\n卫视,#genre#\n湖南,https://live.test/hn.m3u8');
      expect(channels.length, 3);
      expect(channels.first.group, '央视');
      expect(channels.last.group, '卫视');
    });

    test('T4 sites send ext Base64-encoded', () async {
      Uri? seen;
      final svc = TvboxService(client: MockClient((req) async {
        seen = req.url;
        return http.Response('{"class":[],"list":[]}', 200);
      }));
      final site = TvboxSite.fromJson({
        'key': 't4',
        'name': 'T4站',
        'type': 4,
        'api': 'https://example.com/api.php',
        'ext': 'https://example.com/ext.json',
      });
      await svc.categories(site);
      expect(
        seen!.queryParameters['ext'],
        base64Encode(utf8.encode('https://example.com/ext.json')),
      );
    });

    test('decodes Base64 and marker-prefixed encrypted configs', () {
      const plain =
          '{"sites":[{"key":"a","name":"A","type":1,"api":"https://example.com/api"}]}';
      final b64 = base64Encode(utf8.encode(plain));
      expect(TvboxService.decodeConfigText(b64), plain);
      expect(TvboxService.decodeConfigText('random-marker**$b64'), plain);
      final config = TvboxService().parseConfig(b64);
      expect(config.sites.single.name, 'A');
      expect(
        () => TvboxService.decodeConfigText('!!!not-a-config!!!'),
        throwsFormatException,
      );
    });

    test('spider site labels distinguish JS/Python/JAR', () {
      TvboxSite site(String api) =>
          TvboxSite(key: 'k', name: 'n', type: 3, api: api);
      expect(site('https://x.com/spider.js').supportLabel, contains('JS'));
      expect(site('https://x.com/spider.py').supportLabel, contains('Python'));
      expect(site('csp_XPath').supportLabel, contains('JAR'));
    });

    test('8SPINE module and index are recognized on import', () async {
      final svc = MusicPluginService(client: MockClient((req) async {
        if (req.url.path.endsWith('.8spine')) {
          return http.Response('8SM1.abc123', 200);
        }
        return http.Response.bytes(
          utf8.encode(
            '{"category:modules":[{"id":"a","name":"模块A","author":"x","download":"modules/a.8spine"},'
            '{"id":"b","name":"模块B","download":"modules/b.8spine"}]}',
          ),
          200,
        );
      }));
      final single = await svc.installFromUrl(
        'https://modules.test/tidals-morgk.8spine',
      );
      expect(single.format, MusicPluginFormat.spine8);
      expect(single.enabled, isTrue);
      expect(single.description, contains('已添加'));
      expect(single.description, contains('解码引擎待支持'));
      final source = await svc.installFromUrl(
        'https://modules.test/index.json',
      );
      expect(source.name, contains('2 个模块'));
      expect(source.description, contains('模块A'));
    });

    test('eclipse manifest with uppercase scheme installs', () async {
      Uri? seen;
      final svc = MusicPluginService(client: MockClient((req) async {
        seen = req.url;
        return http.Response.bytes(
          utf8.encode(
            '{"id":"com.example.tido","name":"Tido","version":"1.5.0",'
            '"resources":["search","stream","settings"],'
            '"settings":[{"key":"quality","type":"select","label":"Audio quality",'
            '"default":"HIRES","options":[{"value":"HIRES","label":"Max"}]}]}',
          ),
          200,
        );
      }));
      final plugin = await svc.installFromUrl(
        'Https://plugins.test/token123/manifest.json ',
      );
      expect(plugin.name, 'Tido');
      expect(plugin.baseUrl, 'https://plugins.test/token123');
      expect(plugin.settingsValues['quality'], 'HIRES');
      expect(seen!.scheme, 'https');
    });

    test('book source import force-enables disabled sources', () {
      final svc = BookSourceService();
      final sources = svc.parseLegadoJson(
        '[{"bookSourceName":"源A","bookSourceUrl":"https://example.com",'
        '"enabled":false,"searchUrl":"/s?q={{key}}",'
        '"ruleSearch":{"bookList":"class.cover@tag.p","name":"tag.a.0@text"}}]',
      );
      expect(sources.single.enabled, isTrue);
    });

    test('jsonpath values resolve list and fields', () {
      final data = {
        'data': [
          {'name': '斗破苍穹', 'author': '天蚕土豆'},
          {'name': '诡秘之主', 'author': '爱潜水的乌贼'},
        ],
      };
      final items = BookSourceService.jsonPathValues(data, r'$.data[*]');
      expect(items.length, 2);
      expect(
        BookSourceService.jsonPathValues(items.first, r'$.name').single,
        '斗破苍穹',
      );
    });
  });

  group('migration, delete, restore, backup', () {
    test('seed migration strips v1 seeds, keeps user content', () {
      final addons = SeedMigration.cleanAddons([
        const StremioAddon(
          id: 'com.omniverse.publicdomain', name: 'seed', version: '1',
          manifestUrl: 'https://demo.omniverse.local/manifest.json',
          description: '',
        ),
        const StremioAddon(
          id: 'user.addon', name: 'mine', version: '1',
          manifestUrl: 'https://mine.test/manifest.json', description: '',
        ),
      ]);
      expect(addons.map((a) => a.id), contains('user.addon'));
      expect(addons.map((a) => a.id), isNot(contains('com.omniverse.publicdomain')));
      expect(addons.map((a) => a.id), contains('com.stremio.torrentio.addon'));
      final plugins = SeedMigration.cleanPlugins([
        const MusicPlugin(
          id: 'com.eclipse.hifi.demo', name: 'seed', version: '1',
          url: 'https://x.local/manifest.json',
          format: MusicPluginFormat.eclipse, description: '',
        ),
      ]);
      expect(plugins.map((p) => p.id),
          containsAll([AppDefaults.kuwoPluginId, AppDefaults.neteasePluginId]));
      expect(plugins.length, 2);
    });

    test('deleted defaults stay deleted, restore brings them back', () {
      final state = AppState();
      state.removeStremioAddon('com.stremio.torrentio.addon');
      state.removeStremioAddon('com.linvo.cinemeta');
      state.removeMusicPlugin(AppDefaults.kuwoPluginId);
      expect(state.stremioAddons.any((a) => a.id.contains('torrentio')), isFalse);
      expect(state.kuwoEnabled, isFalse);
      // Migration clean with restoreDefaults=false must not resurrect them.
      final cleaned = SeedMigration.cleanAddons(state.stremioAddons,
          restoreDefaults: false);
      expect(cleaned.any((a) => a.id == 'com.linvo.cinemeta'), isFalse);
      expect(state.restoreDefaultStremioAddons(), 2);
      expect(state.restoreDefaultMusicPlugins(), 1);
      expect(state.kuwoEnabled, isTrue);
      state.dispose();
    });

    test('delete persists across re-hydrate; restore after restart works',
        () async {
      SharedPreferences.setMockInitialValues({});
      final catalogMock = MockClient((_) async => jsonRes({'metas': []}));
      final first = AppState(stremio: StremioService(client: catalogMock));
      await first.hydrate();
      first.removeStremioAddon('com.stremio.torrentio.addon');
      first.removeMusicPlugin(AppDefaults.neteasePluginId);
      first.addIptvSource(
        const IptvPlaylistSource(id: 's1', name: 'src', url: 'https://m.test/x.m3u'),
        const [
          IptvChannel(id: 'c1', name: 'C1', group: 'g', streamUrl: 'https://s.test/1')
        ],
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      first.dispose();

      final second = AppState(stremio: StremioService(client: catalogMock));
      await second.hydrate();
      expect(second.stremioAddons.any((a) => a.id.contains('torrentio')),
          isFalse);
      expect(second.neteaseEnabled, isFalse);
      expect(second.iptvChannels.length, 1);
      second.removeIptvSource('s1');
      expect(second.iptvSources, isEmpty);
      expect(second.iptvChannels, isEmpty); // channels go with the source
      expect(second.restoreDefaultStremioAddons(), 1);
      expect(second.restoreDefaultMusicPlugins(), 1);
      second.dispose();
    });

    test('book source delete persists; shelf book remains', () async {
      SharedPreferences.setMockInitialValues({});
      final catalogMock = MockClient((_) async => jsonRes({'metas': []}));
      final state = AppState(stremio: StremioService(client: catalogMock));
      await state.hydrate();
      state.addBookSources([
        const LegadoBookSource(
            bookSourceName: '源A', bookSourceUrl: 'https://books.test'),
      ]);
      state.removeBookSource('源A', 'https://books.test');
      expect(state.bookSources, isEmpty);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      state.dispose();
      final again = AppState(stremio: StremioService(client: catalogMock));
      await again.hydrate();
      expect(again.bookSources, isEmpty);
      again.dispose();
    });

    test('8SPINE root url and query-string link install', () async {
      final seen = <String>[];
      final svc = MusicPluginService(client: MockClient((req) async {
        seen.add(req.url.toString());
        if (req.url.path.endsWith('.8spine')) {
          return http.Response('8SM1.rkm8evhw', 200);
        }
        return http.Response.bytes(
          utf8.encode(
            '{"category:modules":[{"id":"tidals-morgk","name":"ASH BABY",'
            '"download":"modules/tidals-morgk.8spine"}]}',
          ),
          200,
        );
      }));
      final root = await svc.installFromUrl('https://8spine-modules.pages.dev/');
      expect(root.name, contains('1 个模块'));
      expect(seen.first, endsWith('/manifest.json'));
      final single = await svc.installFromUrl(
        'https://8spine-modules.pages.dev/modules/tidals-morgk.8spine?x=1',
      );
      expect(single.format, MusicPluginFormat.spine8);
      expect(single.enabled, isTrue);
    });

    test('chapter url options suffix and bare href rule', () async {
      // Sample from device: value was "第1章 梦醒,{'webView': true}".
      final (url, options) = BookSourceService.parseUrlOptions(
        "https://books.test/read/1,{'webView': true}",
      );
      expect(url, 'https://books.test/read/1');
      expect(options['webView'], isTrue);
      final (_, loose) =
          BookSourceService.parseUrlOptions('/read/2,{webView:true}');
      expect(loose['webView'], isTrue);
      expect(BookSourceService.isLikelyUrl("第1章 梦醒,{'webView': true}"),
          isFalse);
      expect(BookSourceService.isLikelyUrl('/read/1'), isTrue);

      final svc = BookSourceService(client: MockClient((req) async {
        if (req.url.path == '/book/1') {
          return textRes(
              '<div class="toc"><a href="/book/1/1">第1章 梦醒</a></div>');
        }
        return textRes('<div id="content">正文内容</div>');
      }));
      final source = svc.parseLegadoJson(
        '[{"bookSourceName":"源","bookSourceUrl":"https://books.test",'
        '"ruleToc":{"chapterList":"class.toc@tag.a","chapterName":"text",'
        '"chapterUrl":"href##\$##,{\'webView\': true}"},'
        '"ruleContent":{"content":"id.content@text"}}]',
      ).single;
      const book = BookItem(
        id: 'b1', title: '一枕温欢绝来生', author: 'x', category: '',
        intro: '', sourceName: '源', paletteStart: 0, paletteEnd: 0,
        bookUrl: 'https://books.test/book/1', chapters: [],
      );
      final detailed = await svc.fetchBookDetail(source, book);
      expect(detailed.chapters.single.url, 'https://books.test/book/1/1');
      final content =
          await svc.fetchChapterContent(source, detailed.chapters.single);
      expect(content, contains('正文内容'));
      // Invalid stored chapter link: human error, no FormatException.
      await expectLater(
        svc.fetchChapterContent(
          source,
          const BookChapter(
            index: 0, title: '第1章 梦醒', content: '',
            url: "第1章 梦醒,{'webView': true}",
          ),
        ),
        throwsA(predicate(
          (e) => '$e'.contains('换一个书源') && !'$e'.contains('FormatException'),
        )),
      );
    });

    test('shelf delete clears book and history', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState(
        stremio: StremioService(
          client: MockClient((_) async => jsonRes({'metas': []})),
        ),
      );
      await state.hydrate();
      const book = BookItem(
        id: 'b-del', title: '待删书', author: 'x', category: '',
        intro: '', sourceName: '源', paletteStart: 0, paletteEnd: 0,
        chapters: [BookChapter(index: 0, title: '第一章', content: '')],
        currentChapterIndex: 0,
      );
      state.addBookToShelf(book);
      state.updateBookProgress('b-del', 0);
      expect(state.books, isNotEmpty);
      state.removeBookFromShelf('b-del');
      expect(state.books.where((b) => b.id == 'b-del'), isEmpty);
      expect(state.history.where((h) => h.id == 'b-del'), isEmpty);
      state.dispose();
    });

    test('movie catalog cache round-trips for instant home page', () {
      const m = MediaTitle(
        id: 'tt1', title: '片', originalTitle: 'Movie', type: 'movie',
        year: 2024, rating: 8.5, durationLabel: '2h', genres: ['剧情'],
        description: 'd', paletteStart: 1, paletteEnd: 2, accentHex: 3,
        posterUrl: 'https://img.test/p.jpg', isSeries: false,
        sourceAddon: 'Cinemeta',
      );
      final back = MediaTitle.fromJson(m.toJson());
      expect(back.id, 'tt1');
      expect(back.posterUrl, 'https://img.test/p.jpg');
      expect(back.rating, 8.5);
    });

    test('queue advance: next, repeat modes, shuffle, end stop', () {
      int? next({
        int length = 3,
        int current = 0,
        bool shuffle = false,
        MusicRepeatMode mode = MusicRepeatMode.all,
        bool manual = false,
      }) => AppState.nextQueueIndex(
        length: length,
        current: current,
        shuffle: shuffle,
        repeatMode: mode,
        manual: manual,
        random: Random(7),
      );
      expect(next(current: 0), 1);
      expect(next(current: 2), 0); // repeat all wraps
      expect(next(current: 2, mode: MusicRepeatMode.off), isNull);
      expect(next(current: 1, mode: MusicRepeatMode.one), 1);
      expect(next(current: 2, mode: MusicRepeatMode.off, manual: true), 0);
      expect(next(length: 1, current: 0, mode: MusicRepeatMode.off), isNull);
      expect(next(length: 1, current: 0), 0);
      for (var i = 0; i < 20; i++) {
        final n = AppState.nextQueueIndex(
          length: 5, current: 2, shuffle: true,
          repeatMode: MusicRepeatMode.all, manual: false,
          random: Random(i),
        );
        expect(n, isNot(2));
        expect(n, inInclusiveRange(0, 4));
      }
    });

    test('tido manifest fixture installs, lists, persists', () async {
      const manifest = r'''
{"id":"com.yourname.tidal.hifi","name":"Tido","version":"1.5.0","description":"Direct Tidal search & streaming. Official Tidal API for metadata, hifi-api for Hi-Res FLAC + Dolby Atmos streams and full music videos.","icon":"https://play-lh.googleusercontent.com/6ugBVA_vv-I4Z_GQPE41eUx2f14pPO4HEj5UtCN72hIYBlPHMoiTM0YNTje20UAewYX9Ziivk0jSkKcaWaPJ-w","types":["track","album","artist","playlist"],"resources":["search","stream","settings","isrc","resolve","notifications"],"settings":[{"key":"quality","type":"select","label":"Audio quality","help":"\"Max\" is full Hi-Res (24-bit up to 192 kHz) with no Dolby Atmos. Pick \"Max + Atmos\" yourself below if you want Atmos mixes. Lower tiers save data on cellular.","default":"HIRES","perNetwork":true,"options":[{"value":"HIRES","label":"Max (Hi-Res 24-bit up to 192 kHz, no Atmos)"},{"value":"MAX","label":"Max + Dolby Atmos (Hi-Res 24-bit up to 192 kHz)"},{"value":"LOSSLESS","label":"Lossless 16-bit / 44.1 kHz FLAC"},{"value":"HIGH","label":"High (AAC 320 kbps)"},{"value":"LOW","label":"Low (AAC 96 kbps)"}]},{"key":"exactQuality","type":"toggle","label":"Exact quality only","help":"Off: falls back down the tiers when a track has no hi-res copy. On: skips the track instead.","default":false,"perNetwork":true},{"key":"hifiApiUrl","type":"text","label":"Custom HiFi-API URL","help":"Point this addon at your own self-hosted hifi-api instance FIRST, before the built-in fallback instances. Leave blank to use only the built-in ones.","placeholder":"https://your-hifi-api.example.com","default":""},{"key":"videosEnabled","type":"toggle","label":"Enable music videos","help":"Off: never look up or attach music videos to streams — audio-only, slightly faster to resolve, and cuts hifi-api traffic. On: attach the official music video when one exists for a track.","default":true,"perNetwork":true},{"key":"videoQuality","type":"select","label":"Video quality","help":"Resolution requested for attached music videos. Lower saves data on cellular.","default":"HIGH","perNetwork":true,"options":[{"value":"HIGH","label":"High (1080p)"},{"value":"MEDIUM","label":"Medium (720p)"},{"value":"LOW","label":"Low (480p)"}]},{"key":"hideExplicit","type":"toggle","label":"Hide explicit content","help":"On: filters out tracks and albums flagged explicit by Tidal from search, album, artist, and playlist results.","default":false,"perNetwork":false},{"key":"importsEnabled","type":"toggle","label":"Show imported music (untitled.stream)","help":"On: untitled.stream projects and audio files imported through this worker appear in search results — projects lead the playlists section. Off (default): imports are hidden from search entirely.","default":false,"perNetwork":false},{"key":"artistGridMode","type":"select","label":"Unreleased music (ArtistGrid)","help":"Off (default): Tidal results only. Alongside: unreleased trackers from artistgrid.cx are merged into search — matching artists lead the artists and playlists sections (their eras become albums on the artist page), and song-name matches from their trackers surface in tracks. ArtistGrid only: search answers from artistgrid alone — no Tidal calls at all. Everything is fetched live from artistgrid's public API; nothing is stored.","default":"off","perNetwork":false,"options":[{"value":"off","label":"Off — Tidal results only"},{"value":"alongside","label":"Show alongside Tidal results"},{"value":"only","label":"ArtistGrid only (replaces Tidal results)"}]}]}
''';
      final svc = MusicPluginService(client: MockClient((req) async {
        expect(req.url.path, endsWith('/manifest.json'));
        return http.Response.bytes(utf8.encode(manifest), 200);
      }));
      final plugin = await svc.installFromUrl(
        'https://tido.tido.tido.rickyaddons.dpdns.org/'
        'b358fb68ea7f41e3820f906ded97d029/manifest.json',
      );
      expect(plugin.name, 'Tido');
      expect(plugin.version, '1.5.0');
      expect(plugin.enabled, isTrue);
      expect(plugin.settingsSchema.length, 8);
      expect(plugin.settingsValues['quality'], 'HIRES');
      expect(plugin.settingsValues['exactQuality'], isFalse);
      expect(plugin.settingsValues['videosEnabled'], isTrue);
      expect(plugin.baseUrl, endsWith('b358fb68ea7f41e3820f906ded97d029'));
      // Persistence round-trip (settings schema + values survive).
      final back = MusicPlugin.fromJson(plugin.toJson());
      expect(back.settingsSchema.length, 8);
      expect(back.settingsValues['artistGridMode'], 'off');
      // Into the list, on top, deletable.
      SharedPreferences.setMockInitialValues({});
      final state = AppState(
        stremio: StremioService(
          client: MockClient((_) async => jsonRes({'metas': []})),
        ),
      );
      await state.hydrate();
      state.addMusicPlugin(plugin);
      expect(state.musicPlugins.first.id, plugin.id);
      state.removeMusicPlugin(plugin.id);
      expect(state.musicPlugins.any((x) => x.id == plugin.id), isFalse);
      state.dispose();
    });

    test('backup export/import round-trip', () {
      final state = AppState();
      state.addBookSources([
        const LegadoBookSource(
            bookSourceName: '源A', bookSourceUrl: 'https://books.test'),
      ]);
      state.addPlaylist(const MusicPlaylist(
        id: 'pl1', title: '我的歌单', subtitle: '', creator: 'me',
        paletteStart: 0, paletteEnd: 0, tracks: [],
      ));
      final json = state.exportBackupJson();
      final restored = AppState();
      restored.removeStremioAddon('com.linvo.cinemeta');
      final count = restored.importBackupJson(json);
      expect(count, greaterThan(0));
      expect(restored.bookSources.single.bookSourceName, '源A');
      expect(restored.playlists.single.title, '我的歌单');
      expect(
          restored.stremioAddons.any((a) => a.id == 'com.linvo.cinemeta'),
          isTrue);
      expect(() => restored.importBackupJson('{}'),
          throwsA(isA<FormatException>()));
      state.dispose();
      restored.dispose();
    });
  });

  group('history dedupe & shell bottom inset (v1.0.6)', () {
    HistoryItem song(String id, String source) => HistoryItem(
          id: id,
          section: AppSection.music,
          title: '葡萄成熟时',
          subtitle: '陈奕迅 · $source',
          progress: 0,
          paletteStart: 0,
          paletteEnd: 0,
          updatedAt: DateTime(2026, 12, 23),
        );

    test('same song from Kuwo and Netease collapses to newest', () {
      final state = AppState();
      state.recordHistory(song('netease_1', '网易云'));
      state.recordHistory(song('kuwo_9', '酷我'));
      expect(state.history.length, 1);
      expect(state.history.single.id, 'kuwo_9');
      // Stored duplicates from older versions collapse at display too.
      state.history = [song('kuwo_9', '酷我'), song('netease_1', '网易云')];
      expect(state.dedupedHistory.length, 1);
      expect(state.dedupedHistory.single.id, 'kuwo_9');
      state.dispose();
    });

    test('IDN host percent-encoded and raw normalize to punycode', () {
      expect(normalizeUrl('http://www.%E9%A5%AD%E5%A4%AA%E7%A1%AC.net/tv'),
          'http://www.xn--sss604efuw.net/tv');
      expect(normalizeUrl('http://www.饭太硬.net/tv'),
          'http://www.xn--sss604efuw.net/tv');
      expect(normalizeUrl('https://cj.lziapi.com/api.php/provide/vod/'),
          'https://cj.lziapi.com/api.php/provide/vod/');
      expect(punycodeLabel('肥猫'), 'xn--z7x900a');
      // Must not throw like raw Uri.parse did.
      expect(
          Uri.parse(normalizeUrl('http://www.%E9%A5%AD%E5%A4%AA%E7%A1%AC.net'))
              .host,
          'www.xn--sss604efuw.net');
    });

    test('JSONC config with comments/trailing commas imports tolerantly', () {
      final service = TvboxService();
      final config = service.parseConfig(r'''
      {
        // comment line with https://example.com/inside
        "sites": [
          {"key":"xh","name":"小胡","type":1,
           "api":"http://xh1.xn--yetu07f.icu/api.php/provide/vod/",},
          {"key":"bad","name":"坏站","type":1},
          /* block comment */
          {"key":"spider","name":"爬虫","type":3,"api":"csp_X"},
        ],
        "parses": [
          {"name":"嗅探","type":0,"url":"https://jx.example.com/?url="},
        ],
      }
      ''');
      expect(config.sites.length, 2);
      expect(config.supportedSites, 1);
      expect(config.skippedEntries, 1);
      expect(TvboxService.sanitizeJsonc('{\"a\":\"优\n酷\"}'), contains(r'\n'));
      expect(config.sites.first.api,
          'http://xh1.xn--yetu07f.icu/api.php/provide/vod/');
    });

    test('iptv layout defaults to vertical list, grid opt-in', () {
      final state = AppState();
      expect(state.iptvGridView, isFalse);
      state.setIptvGridView(true);
      expect(state.iptvGridView, isTrue);
      state.dispose();
    });

    test('mini player visibility drives bottom inset reservation', () {
      final state = AppState();
      expect(miniPlayerVisible(state), isFalse);
      state.currentSection = AppSection.hub;
      expect(miniPlayerVisible(state), isFalse);
      state.dispose();
    });

    test('download scan adopts old files, drops vanished, skips .part',
        () async {
      final tmp = await Directory.systemTemp.createTemp('omni_dl_test');
      addTearDown(() => tmp.delete(recursive: true));
      final music = Directory('${tmp.path}/OmniVerseMusic')
        ..createSync(recursive: true);
      File('${music.path}/葡萄成熟时 - 陈奕迅.flac')
          .writeAsBytesSync(List.filled(2048, 1));
      File('${music.path}/半首歌 - 某歌手.mp3.part')
          .writeAsBytesSync(List.filled(100, 1));
      File('${music.path}/readme.txt').writeAsStringSync('x');
      final service = MusicDownloadService(documentsDir: () async => tmp);
      final known = {
        'gone': const DownloadedTrack(
          trackId: 'gone',
          title: '已删除',
          artist: 'x',
          fileName: '已删除 - x.mp3',
          bytes: 10,
          qualityLabel: '320kbps',
          downloadedAtMs: 1,
        ),
      };
      final scanned = await service.scanDownloads(known);
      expect(scanned.length, 1);
      final adopted = scanned.values.single;
      expect(adopted.title, '葡萄成熟时');
      expect(adopted.artist, '陈奕迅');
      expect(adopted.format, 'FLAC');
      expect(adopted.bytes, 2048);
      await service.deleteAllFiles();
      expect(
        music.listSync().where((e) => e.path.endsWith('.flac')),
        isEmpty,
      );
    });

    test('movie search progressive partials + repeat served from cache',
        () async {
      var calls = 0;
      final client = MockClient((req) async {
        calls++;
        return jsonRes({
          'metas': [
            {
              'id': 'tt1375666',
              'type': req.url.path.contains('/series/')
                  ? 'series'
                  : 'movie',
              'name': 'Inception',
              'year': '2010',
            },
          ],
        });
      });
      final state = AppState(stremio: StremioService(client: client));
      final partials = <int>[];
      final outcome = await state.searchMovies(
        'Inception',
        onPartial: (p) => partials.add(p.length),
      );
      expect(outcome.results, isNotEmpty);
      expect(partials, isNotEmpty);
      final callsAfterFirst = calls;
      final again = await state.searchMovies('inception');
      expect(again.fromCache, isTrue);
      expect(calls, callsAfterFirst);
      state.dispose();
    });
  });
}
