import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omniverse/core/data/app_defaults.dart';
import 'package:omniverse/core/models/media_models.dart';
import 'package:omniverse/core/services/app_state.dart';
import 'package:omniverse/core/services/p2p_cache_service.dart';
import 'package:omniverse/core/services/subtitle_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:omniverse/core/responsive.dart';
import 'package:omniverse/core/stream_ranking.dart';
import 'package:omniverse/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

MusicTrack track(String id) => MusicTrack(
  id: id,
  title: '歌$id',
  artist: '歌手',
  album: '专辑',
  durationSeconds: 200,
  paletteStart: 0,
  paletteEnd: 0,
  source: 'kuwo',
  sourcePluginName: '酷我',
);

StremioStream stream({
  required String id,
  String quality = '1080p',
  int? seeders,
  bool direct = false,
  String addon = 'Torrentio',
}) => StremioStream(
  id: id,
  name: 'release $quality',
  title: 'movie $quality',
  url: direct ? 'https://cdn.test/$id.mkv' : null,
  quality: quality,
  addonName: addon,
  isDirect: direct,
  infoHash: direct ? null : 'hash$id',
  seeders: seeders,
);

void main() {
  responsiveTests();
  TestWidgetsFlutterBinding.ensureInitialized();

  group('backup v1.1.0', () {
    test('export is compact, real version, strips book body and EPG', () {
      final state = AppState();
      state.books = [
        const BookItem(
          id: 'b1',
          title: '书',
          author: 'a',
          category: '',
          intro: '',
          sourceName: '源',
          paletteStart: 0,
          paletteEnd: 0,
          chapters: [
            BookChapter(index: 0, title: '第一章', content: '正文正文正文'),
          ],
        ),
      ];
      state.iptvChannels = [
        IptvChannel(
          id: 'c1',
          name: '频道',
          group: 'g',
          streamUrl: 'https://s.test/1',
          epg: [
            EpgProgram(
              title: '节目',
              start: DateTime(2026),
              end: DateTime(2026, 1, 1, 1),
            ),
          ],
        ),
      ];
      final json = state.exportBackupJson();
      expect(json.contains('\n'), isFalse);
      final map = jsonDecode(json) as Map<String, dynamic>;
      expect(map['version'], '1.3.0');
      expect(json.contains('正文正文正文'), isFalse);
      expect(json.contains('节目'), isFalse);
      final full = state.exportBackupJson(
        includeBookContent: true,
        includeEpg: true,
      );
      expect(full.contains('正文正文正文'), isTrue);
      expect(full.contains('节目'), isTrue);
      state.dispose();
    });

    test('only favorites/watchlist backup restores and counts', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      final data = await state.previewBackupJson(
        jsonEncode({
          'app': 'OmniVerse',
          'version': '1.0.9',
          'likedTrackIds': ['kuwo:1', 'kuwo:2'],
          'movieWatchlist': ['tt1'],
        }),
      );
      expect(data.totalCount, 3);
      final result = await state.applyBackup(data);
      expect(result.count, 3);
      expect(state.likedTrackIds, {'kuwo:1', 'kuwo:2'});
      expect(state.movieWatchlist, {'tt1'});
      state.dispose();
    });

    test('empty arrays never clear existing data', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      state.addPlaylist(
        const MusicPlaylist(
          id: 'pl1',
          title: '我的歌单',
          subtitle: '',
          creator: 'me',
          paletteStart: 0,
          paletteEnd: 0,
          tracks: [],
        ),
      );
      final data = await state.previewBackupJson(
        jsonEncode({
          'app': 'OmniVerse',
          'version': '1.2.0',
          'playlists': [],
          'books': [],
          'likedTrackIds': ['kuwo:9'],
        }),
      );
      expect(data.skippedEmpty, containsAll(['playlists', 'books']));
      await state.applyBackup(data);
      expect(state.playlists.single.title, '我的歌单');
      state.dispose();
    });

    test('invalid backup is atomic: nothing changes', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      final before = state.stremioAddons.length;
      await expectLater(
        state.previewBackupJson(
          jsonEncode({
            'app': 'OmniVerse',
            'version': '1.2.0',
            'stremioAddons': [
              {
                'id': 'x.addon',
                'name': 'X',
                'version': '1',
                'manifestUrl': 'https://x.test/manifest.json',
                'description': '',
              },
            ],
            'playlists': 'not-a-list',
          }),
        ),
        throwsA(isA<FormatException>()),
      );
      expect(state.stremioAddons.length, before);
      expect(
        state.stremioAddons.any((a) => a.id == 'x.addon'),
        isFalse,
      );
      await expectLater(
        state.previewBackupJson('{"app":"Other","version":"1.0.0"}'),
        throwsA(isA<FormatException>()),
      );
      await expectLater(
        state.previewBackupJson(
          '{"app":"OmniVerse","version":"2.0.0","likedTrackIds":["a"]}',
        ),
        throwsA(isA<FormatException>()),
      );
      state.dispose();
    });

    test('dropped seed/local entries are counted and reported', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      final data = await state.previewBackupJson(
        jsonEncode({
          'app': 'OmniVerse',
          'version': '1.2.0',
          'iptvChannels': [
            {
              'id': 'ch_demo',
              'name': '种子频道',
              'group': 'g',
              'streamUrl': 'https://s.test/demo',
            },
            {
              'id': 'real1',
              'name': '真频道',
              'group': 'g',
              'streamUrl': 'https://s.test/1',
            },
          ],
          'bookSources': [
            {'bookSourceName': '本地源', 'bookSourceUrl': 'local://x'},
            {'bookSourceName': '真源', 'bookSourceUrl': 'https://b.test'},
          ],
        }),
      );
      expect(data.totalDropped, 2);
      expect(data.summaryLines.join(), contains('过滤丢弃'));
      await state.applyBackup(data);
      expect(state.iptvChannels.single.id, 'real1');
      expect(state.bookSources.single.bookSourceName, '真源');
      state.dispose();
    });

    test('backup restore strips former OpenSubtitles, keeps keyed shell',
        () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      final data = await state.previewBackupJson(
        jsonEncode({
          'app': 'OmniVerse',
          'version': '1.2.0',
          'subtitleProviders': [
            {
              'id': 'opensubtitles_v3',
              'name': 'OpenSubtitles v3 (Stremio)',
              'type': 'stremio',
              'endpoint': 'https://opensubtitles-v3.strem.io',
              'description': '',
              'enabled': true,
              'priority': 1,
            },
            {
              'id': 'assrt',
              'name': 'Assrt 射手网',
              'type': 'assrt',
              'endpoint': 'https://api.assrt.net/v1/sub/search',
              'description': '',
              'enabled': true,
              'requiresKey': true,
              'apiKey': 'user-token',
              'priority': 2,
            },
          ],
        }),
      );
      await state.applyBackup(data);
      // Former builtin provider gone; deleted SubDL shell not resurrected.
      expect(state.subtitleProviders.map((p) => p.id), ['assrt']);
      expect(state.subtitleProviders.single.apiKey, 'user-token');
      state.dispose();
    });

    test('former builtin plugins stripped, user plugin settings kept', () {
      final cleaned = SeedMigration.cleanPlugins([
        const MusicPlugin(
          id: 'builtin.kuwo',
          name: '酷我音乐（内置）',
          version: '1.0',
          url: 'builtin://kuwo',
          format: MusicPluginFormat.builtin,
          description: '',
          enabled: false,
          isBuiltin: true,
          settingsValues: {'quality': 'flac'},
        ),
        const MusicPlugin(
          id: 'my.plugin',
          name: 'mine',
          version: '1',
          url: 'https://mine.test/manifest.json',
          format: MusicPluginFormat.eclipse,
          description: '',
          enabled: false,
          settingsValues: {'quality': 'flac'},
        ),
      ]);
      final mine = cleaned.single;
      expect(mine.id, 'my.plugin');
      expect(mine.enabled, isFalse);
      expect(mine.settingsValues['quality'], 'flac');
    });

    test('settings, stats, history round-trip', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      state.setLightTheme(true);
      state.musicUiStyle = MusicUiStyle.tidal;
      state.readerFontSize = 21;
      state.iptvGridView = true;
      state.totalMusicMinutes = 42;
      state.recordSearchHistory(AppSection.movies, '盗梦空间');
      state.toggleLikeTrackObject(track('kuwo:1'));
      state.recordMusicHistoryTrack(track('kuwo:2'));
      final json = await state.exportBackupJsonAsync();

      final restored = AppState();
      final data = await restored.previewBackupJson(json);
      await restored.applyBackup(data);
      expect(restored.isLightTheme, isTrue);
      expect(restored.musicUiStyle, MusicUiStyle.tidal);
      expect(restored.readerFontSize, 21);
      expect(restored.iptvGridView, isTrue);
      expect(restored.totalMusicMinutes, 42);
      expect(restored.movieSearchHistory, ['盗梦空间']);
      expect(restored.likedTracks.single.id, 'kuwo:1');
      expect(restored.musicHistoryTracks.single.id, 'kuwo:2');
      state.dispose();
      restored.dispose();
    });

    test('webdav upload MKCOLs first, errors are human', () async {
      SharedPreferences.setMockInitialValues({});
      final methods = <String>[];
      final client = MockClient((req) async {
        methods.add(req.method);
        return http.Response('', req.method == 'MKCOL' ? 405 : 201);
      });
      final state = AppState(httpClient: client);
      state.updateWebDav('https://dav.test/omniverse', 'user');
      await state.uploadBackupToWebDav('pw');
      expect(methods, ['MKCOL', 'PUT']);

      final denied = AppState(
        httpClient: MockClient((_) async => http.Response('', 401)),
      );
      denied.updateWebDav('https://dav.test/omniverse', 'user');
      await expectLater(
        denied.uploadBackupToWebDav('bad'),
        throwsA(
          predicate((e) => '$e'.contains('账号或密码不对')),
        ),
      );
      expect(AppState.webDavStatusMessage(409, '上传'), contains('上级目录不存在'));
      state.dispose();
      denied.dispose();
    });
  });

  group('stream ranking & P2P gates', () {
    test('sort by seeders, direct first, recommend best 1080p', () {
      final streams = [
        stream(id: 'a', quality: '2160p REMUX', seeders: 500),
        stream(id: 'b', seeders: 30),
        stream(id: 'c', seeders: 200),
        stream(id: 'd', seeders: 5),
        stream(id: 'e', direct: true),
      ];
      final sorted = sortStreams(streams);
      expect(sorted.first.id, 'e');
      expect(recommendedStream(streams)!.id, 'c');
      expect(isLowSeeder(streams[3]), isTrue);
      expect(streamWarning(streams[3]), contains('做种仅 5'));
      expect(streamWarning(streams[0]), contains('4K/REMUX'));
      final groups = groupStreams(streams);
      expect(groups.keys, contains('Torrentio · 1080p'));
    });

    test('prebuffer gate and too-slow detection', () {
      expect(
        prebufferReady(
          downloadedBytes: 1024,
          rateBytesPerSec: 100,
          waited: const Duration(seconds: 2),
        ),
        isFalse,
      );
      expect(
        prebufferReady(
          downloadedBytes: 30 * 1024 * 1024,
          rateBytesPerSec: 0,
          waited: const Duration(seconds: 2),
        ),
        isTrue,
      );
      expect(
        prebufferReady(
          downloadedBytes: 5 * 1024 * 1024,
          rateBytesPerSec: 4 * 1024 * 1024,
          waited: const Duration(seconds: 2),
        ),
        isTrue,
      );
      expect(
        streamTooSlow(
          rateBytesPerSec: 200 * 1024,
          playingFor: const Duration(seconds: 30),
        ),
        isTrue,
      );
      expect(filePrioritiesFor(4, 2), [0, 0, 7, 0]);
      expect(filePrioritiesFor(3, -1), [4, 4, 4]);
    });

    test('magnet gets public trackers appended once', () {
      final s = StremioStream(
        id: 'x',
        name: 'n',
        title: 't',
        isDirect: false,
        infoHash: 'abc',
        sources: const ['tracker:udp://tracker.opentrackr.org:1337/announce'],
      );
      final magnet = s.magnetUrl!;
      expect(magnet, startsWith('magnet:?xt=urn:btih:abc'));
      expect('opentrackr'.allMatches(magnet).length, 2); // http + udp
      expect(magnet, contains(Uri.encodeComponent('http://tracker.opentrackr.org:1337/announce')));
      expect(magnet, contains('open.stealth.si'));
    });
  });

  group('history & favorites', () {
    test('search history dedupes, deletes, clears per section', () {
      final state = AppState();
      state.recordSearchHistory(AppSection.movies, 'A');
      state.recordSearchHistory(AppSection.movies, 'B');
      state.recordSearchHistory(AppSection.movies, 'a');
      expect(state.movieSearchHistory, ['a', 'B']);
      state.removeSearchHistory(AppSection.movies, 'B');
      expect(state.movieSearchHistory, ['a']);
      state.recordSearchHistory(AppSection.music, '歌');
      state.clearSearchHistory(AppSection.movies);
      expect(state.movieSearchHistory, isEmpty);
      expect(state.musicSearchHistory, ['歌']);
      state.dispose();
    });

    test('favorites and play history keep full tracks', () {
      final state = AppState();
      state.toggleLikeTrackObject(track('kuwo:1'));
      expect(state.likedTracks.single.title, '歌kuwo:1');
      state.toggleLikeTrackObject(track('kuwo:1'));
      expect(state.likedTracks, isEmpty);
      state.recordMusicHistoryTrack(track('kuwo:2'));
      state.recordMusicHistoryTrack(track('kuwo:2'));
      expect(state.musicHistoryTracks.length, 1);
      state.removeMusicHistoryTrack('kuwo:2');
      expect(state.musicHistoryTracks, isEmpty);
      state.dispose();
    });

    test('movie history single delete and section clear', () {
      final state = AppState();
      HistoryItem item(String id, AppSection section) => HistoryItem(
        id: id,
        section: section,
        title: id,
        subtitle: '',
        progress: 0,
        paletteStart: 0,
        paletteEnd: 0,
        updatedAt: DateTime(2026),
      );
      state.recordHistory(item('m1', AppSection.movies));
      state.recordHistory(item('m2', AppSection.movies));
      state.recordHistory(item('b1', AppSection.novels));
      state.removeHistoryItem(item('m1', AppSection.movies));
      expect(state.history.map((h) => h.id), ['b1', 'm2']);
      state.clearHistory(section: AppSection.movies);
      expect(state.history.single.id, 'b1');
      state.dispose();
    });
  });

  group('subtitle fallback & p2p cache', () {
    List<SubtitleProvider> keyedProviders() => [
          for (final p in AppDefaults.defaultSubtitleProviders())
            p.copyWith(enabled: true, apiKey: 'user-key'),
        ];

    test('providers queried concurrently, counts and skipped reported',
        () async {
      final client = MockClient((req) async {
        if (req.url.host == 'api.assrt.net') {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'sub': {
                'subs': [
                  {
                    'id': 1,
                    'native_name': 'Ray Gunn 简体',
                    'lang': {'desc': '简体中文'},
                    'subtype': 'srt',
                  },
                ],
              },
            })),
            200,
          );
        }
        return http.Response('{}', 404);
      });
      final svc = SubtitleService(client: client);
      final providers = keyedProviders();
      providers[1] = providers[1].copyWith(enabled: false, apiKey: '');
      final detailed = await svc.searchSubtitlesDetailed(
        query: 'Ray Gunn',
        mediaId: 'tt18270542',
        mediaType: 'movie',
        providers: providers,
        year: 2026,
      );
      expect(detailed.items.length, 1);
      // Assrt queried with title and title+year variants; the same
      // subtitle returned twice counts 2 pre-dedupe, merges to 1 item.
      expect(detailed.providerCounts.values.single, 2);
      // SubDL disabled/no key: skipped, not silently zero.
      expect(detailed.skippedProviders.length, 1);
      expect(detailed.errors, isEmpty);
    });

    test('empty library vs query failure wording', () async {
      final emptySvc = SubtitleService(
        client: MockClient((req) async => http.Response(
              req.url.host == 'api.assrt.net'
                  ? '{"sub":{"subs":[]}}'
                  : '{"subtitles":[]}',
              200,
            )),
      );
      final empty = await emptySvc.searchOnlineByTitle(
        rawTitle: 'tt18270542',
        providers: keyedProviders(),
      );
      expect(empty.message, contains('字幕库暂无'));
      expect(empty.message, contains('内嵌字幕'));

      final failSvc = SubtitleService(
        client: MockClient((_) async => http.Response('err', 500)),
      );
      final failed = await failSvc.searchOnlineByTitle(
        rawTitle: 'tt18270542',
        providers: keyedProviders(),
      );
      expect(failed.message, contains('查询失败/超时'));
      expect(failed.message, contains('不代表没有字幕'));
    });

    test('p2p cache size, clear, startup cleanup', () async {
      final tmp = await Directory.systemTemp.createTemp('omni_p2p_test');
      addTearDown(() => tmp.delete(recursive: true));
      final svc = P2pCacheService(tempDir: () async => tmp);
      final dir = await svc.cacheDir();
      expect(dir.path, endsWith('omniverse_p2p'));
      File('${dir.path}/movie.mkv').writeAsBytesSync(List.filled(2048, 1));
      final sub = Directory('${dir.path}/sub')..createSync();
      File('${sub.path}/part').writeAsBytesSync(List.filled(1024, 1));
      expect(await svc.sizeBytes(), 3072);
      expect(await svc.cleanupOnStartup(), 3072);
      expect(await svc.sizeBytes(), 0);
      expect(P2pCacheService.formatBytes(1536 * 1024), '1.5 MB');
    });
  });
}

MediaTitle movieItem(int i) => MediaTitle(
  id: 'tt$i',
  title: '片$i',
  originalTitle: 'Movie $i',
  type: 'movie',
  year: 2024,
  rating: 8,
  durationLabel: '120分钟',
  genres: const ['剧情'],
  description: '',
  paletteStart: 0xFF111111,
  paletteEnd: 0xFF222222,
  accentHex: 0xFFE50914,
);

void responsiveTests() {
  test('poster/card columns scale with width (phone vs iPad)', () {
    expect(posterColumns(390), 3);
    expect(posterColumns(820), 5); // iPad portrait
    expect(posterColumns(1180), 8); // iPad landscape
    expect(cardColumns(390), 2);
    expect(cardColumns(820), 3);
    expect(cardColumns(1180), 4);
    // Poster width stays capped on iPad (padding 32 + spacing).
    expect((820 - 32 - 10 * 4) / 5, lessThanOrEqualTo(170));
    expect((1180 - 32 - 10 * 7) / 8, lessThanOrEqualTo(170));
  });

  for (final (size, cols) in [
    (const Size(820, 1180), 5),
    (const Size(1180, 820), 6),
    (const Size(390, 844), 3),
  ]) {
    testWidgets('movie poster grid uses $cols columns at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final state = AppState();
      state.mediaCatalog = [for (var i = 0; i < 16; i++) movieItem(i)];
      await tester.pumpWidget(OmniVerseApp(state: state));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.scrollUntilVisible(find.byType(SliverGrid), 300,
          scrollable: find.byType(Scrollable).first);
      await tester.pump(const Duration(milliseconds: 100));
      final grid = tester.widget<SliverGrid>(find.byType(SliverGrid).first);
      final delegate =
          grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      expect(delegate.crossAxisCount, cols);
      // v1.3.0 cinema wall: overlay title/rating, denser grid under large first row.
      expect(delegate.childAspectRatio, 0.66);
      state.dispose();
    });
  }
}
