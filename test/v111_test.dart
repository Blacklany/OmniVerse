import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:omniverse/core/catalog_organizer.dart';
import 'package:omniverse/core/models/media_models.dart';
import 'package:omniverse/core/services/app_state.dart';
import 'package:omniverse/core/services/iptv_service.dart';
import 'package:omniverse/core/services/playlist_import_service.dart';

MediaTitle title(
  String id, {
  double rating = 8,
  List<String> genres = const ['Action'],
  String? poster = 'https://img.example/p.jpg',
}) => MediaTitle(
  id: id,
  title: '片 $id',
  originalTitle: '片 $id',
  type: 'movie',
  year: 2024,
  rating: rating,
  durationLabel: '2h',
  genres: genres,
  description: '',
  paletteStart: 0,
  paletteEnd: 0,
  accentHex: 0,
  posterUrl: poster,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  group('v1.1.2 version', () {
    test('app version is 1.2.0+22', () {
      expect(AppState.appVersion, '1.2.0');
      expect(AppState.appBuildNumber, 22);
    });
  });

  group('hero carousel + recommendations', () {
    test('carousel is rating-ranked with artwork, capped', () {
      final items = [
        title('a', rating: 7),
        title('b', rating: 9.5),
        title('c', rating: 8.5),
        title('d', rating: 9.9, poster: null),
      ];
      final hero = CatalogOrganizer.heroCarousel(items, limit: 2);
      expect(hero.map((m) => m.id), ['b', 'c']);
    });

    test('recommendations follow watched genres, hide without history', () {
      final catalog = [
        title('watched', genres: ['Action', 'Drama']),
        title('both', genres: ['Action', 'Drama'], rating: 7),
        title('one', genres: ['Action'], rating: 9.9),
        title('none', genres: ['Comedy'], rating: 9.9),
      ];
      expect(
        CatalogOrganizer.recommendations(catalog, const {}),
        isEmpty,
      );
      final recs = CatalogOrganizer.recommendations(catalog, {'watched'});
      expect(recs.map((m) => m.id), ['both', 'one']);
    });
  });

  group('QQ playlist import', () {
    test('extracts id from share link shapes', () {
      expect(
        PlaylistImportService.extractQqPlaylistId(
          '分享歌单 https://y.qq.com/n/ryqq/playlist/1374105607 快来听',
        ),
        '1374105607',
      );
      expect(
        PlaylistImportService.extractQqPlaylistId(
          'https://i.y.qq.com/n2/m/share/details/taoge.html?id=3602407677',
        ),
        '3602407677',
      );
      expect(PlaylistImportService.extractQqPlaylistId('没有链接'), isNull);
    });

    test('parses getcdinfo songlist, never fabricates', () {
      final body = jsonEncode({
        'code': 0,
        'cdlist': [
          {
            'dissname': '易入人心的华语民谣',
            'songlist': [
              {
                'name': '当你老了',
                'singer': [
                  {'name': '赵照'},
                ],
                'album': {'name': '当你老了'},
              },
              {'name': '', 'singer': []},
            ],
          },
        ],
      });
      final parsed = PlaylistImportService.parseQqPlaylistJson(body);
      expect(parsed, isNotNull);
      expect(parsed!.$1, '易入人心的华语民谣');
      expect(parsed.$2.length, 1);
      expect(parsed.$2.first.rawTitle, '当你老了');
      expect(parsed.$2.first.rawArtist, '赵照');
      expect(PlaylistImportService.parseQqPlaylistJson('{}'), isNull);
      expect(PlaylistImportService.parseQqPlaylistJson('not json'), isNull);
    });
  });

  group('IPTV catchup + EPG search', () {
    final prog = EpgProgram(
      title: '新闻联播',
      start: DateTime(2026, 12, 24, 19, 0),
      end: DateTime(2026, 12, 24, 19, 30),
    );

    test('M3U catchup attrs parse; absent means unsupported', () {
      final channels = IptvService.parseM3u('''
#EXTM3U
#EXTINF:-1 tvg-id="cctv1" group-title="央视" catchup="default" catchup-source="https://cdn.example/catchup?utc={utc}&dur={duration}" catchup-days="7",CCTV-1
https://cdn.example/live/cctv1.m3u8
#EXTINF:-1 tvg-id="x" group-title="其他",无回看台
https://cdn.example/live/x.m3u8
''');
      expect(channels.length, 2);
      expect(channels[0].supportsCatchup, isTrue);
      expect(channels[0].catchupDays, 7);
      expect(channels[1].supportsCatchup, isFalse);
      final url = IptvService.catchupUrl(channels[0], prog);
      expect(url, contains('dur=1800'));
      expect(url, contains('utc='));
      expect(IptvService.catchupUrl(channels[1], prog), isNull);
    });

    test('xtream timeshift URL shape', () {
      final ch = IptvChannel(
        id: 'xt_9',
        name: '台',
        group: 'g',
        streamUrl: 'http://srv.example:8080/live/user/pass/9.m3u8',
        catchupSource: 'xtream',
        catchupDays: 3,
      );
      expect(
        IptvService.catchupUrl(ch, prog),
        'http://srv.example:8080/timeshift/user/pass/30/'
        '2026-12-24:19-00/9.m3u8',
      );
    });

    test('EPG search matches programme titles, now first', () {
      final now = DateTime(2026, 12, 24, 19, 15);
      final ch = IptvChannel(
        id: 'c1',
        name: 'CCTV-1',
        group: '央视',
        streamUrl: 'https://cdn.example/live.m3u8',
        epg: [
          prog,
          EpgProgram(
            title: '新闻直播间',
            start: DateTime(2026, 12, 24, 21, 0),
            end: DateTime(2026, 12, 24, 22, 0),
          ),
          EpgProgram(
            title: '天气预报',
            start: DateTime(2026, 12, 24, 18, 0),
            end: DateTime(2026, 12, 24, 18, 30),
          ),
        ],
      );
      final hits = IptvService.searchEpg([ch], '新闻', now: now);
      expect(hits.map((h) => h.program.title), ['新闻联播', '新闻直播间']);
      expect(IptvService.searchEpg([ch], '不存在', now: now), isEmpty);
    });
  });

  group('theme mode + skip prefs + shelf groups', () {
    test('system mode follows fed brightness; pinned modes ignore it', () {
      final state = AppState();
      state.setThemeMode(AppThemeMode.system);
      state.setSystemBrightness(true);
      expect(state.isLightTheme, isTrue);
      state.setSystemBrightness(false);
      expect(state.isLightTheme, isFalse);
      state.setThemeMode(AppThemeMode.light);
      state.setSystemBrightness(false);
      expect(state.isLightTheme, isTrue);
      state.dispose();
    });

    test('skip prefs round-trip through backup', () async {
      final state = AppState();
      state.setSkipPref('series-1', intro: 90, outro: 60);
      state.setVideoSpeed(1.5);
      state.setThemeMode(AppThemeMode.system);
      final json = state.exportBackupJson();
      final map = jsonDecode(json) as Map<String, dynamic>;
      expect(map['version'], '1.2.0');
      expect(map['themeMode'], 'system');
      expect(map['videoSpeed'], 1.5);
      expect(map['skipPrefs'], {
        'series-1': [90, 60],
      });

      final restored = AppState();
      final data = await restored.previewBackupJson(json);
      await restored.applyBackup(data);
      expect(restored.skipPrefFor('series-1').intro, 90);
      expect(restored.skipPrefFor('series-1').outro, 60);
      expect(restored.videoSpeed, 1.5);
      expect(restored.themeMode, AppThemeMode.system);
      state.dispose();
      restored.dispose();
    });

    test('book shelf group defaults, moves and persists in json', () {
      final book = BookItem(
        id: 'b1',
        title: '书',
        author: '作者',
        category: '玄幻',
        intro: '',
        sourceName: '源',
        paletteStart: 0,
        paletteEnd: 0,
        chapters: const [],
      );
      expect(book.shelfGroup, BookItem.defaultShelfGroup);
      final moved = book.copyWith(shelfGroup: '在追');
      expect(BookItem.fromJson(moved.toJson()).shelfGroup, '在追');
      // Old backups without the field land in 未分组.
      final old = book.toJson()..remove('shelfGroup');
      expect(BookItem.fromJson(old).shelfGroup, BookItem.defaultShelfGroup);

      final state = AppState();
      state.books = [book];
      state.setBookShelfGroup('b1', '在追');
      expect(state.books.first.shelfGroup, '在追');
      expect(state.shelfGroups, ['在追']);
      state.dispose();
    });

    test('reader themes appended without reordering old indices', () {
      expect(ReaderThemeMode.values[0], ReaderThemeMode.paper);
      expect(ReaderThemeMode.values[4], ReaderThemeMode.midnight);
      expect(ReaderThemeMode.values.length, 8);
    });
  });
}
