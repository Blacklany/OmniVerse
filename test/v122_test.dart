import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:omniverse/core/models/media_models.dart';
import 'package:omniverse/core/services/app_state.dart';
import 'package:omniverse/core/services/artwork_cache_service.dart';
import 'package:omniverse/core/services/music_source_service.dart';
import 'package:omniverse/core/services/stremio_service.dart';

MediaTitle title(String id) => MediaTitle(
  id: id,
  title: '片 $id',
  originalTitle: '片 $id',
  type: 'movie',
  year: 2024,
  rating: 8,
  durationLabel: '2h',
  genres: const ['Action'],
  description: '',
  paletteStart: 0,
  paletteEnd: 0,
  accentHex: 0,
);

MusicTrack track(String id) => MusicTrack(
  id: id,
  title: '歌 $id',
  artist: '歌手',
  album: '',
  durationSeconds: 200,
  paletteStart: 0,
  paletteEnd: 0,
  artworkUrl: 'https://p2.music.126.net/a/b.jpg?param=200y200',
  codec: 'MP3',
  sampleRate: 44100,
  bitDepth: 16,
  bitrateLabel: '320kbps',
  sourcePluginName: '网易云',
  source: 'netease',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  group('v1.1.2 version', () {
    test('app version is 1.1.3+19', () {
      expect(AppState.appVersion, '1.1.3');
      expect(AppState.appBuildNumber, 19);
    });
  });

  group('artwork candidates', () {
    test('netease http picUrl walks https thumb, sibling host, original, http', () {
      final c = ArtworkCacheService.candidatesFor(
        'http://p2.music.126.net/abc/123.jpg',
      );
      expect(c, [
        'https://p2.music.126.net/abc/123.jpg?param=200y200',
        'https://p1.music.126.net/abc/123.jpg?param=200y200',
        'https://p2.music.126.net/abc/123.jpg',
        'http://p2.music.126.net/abc/123.jpg?param=200y200',
      ]);
    });

    test('existing query is normalized, never double-?', () {
      final c = ArtworkCacheService.candidatesFor(
        'https://p2.music.126.net/abc/123.jpg?param=200y200',
      );
      expect(c.first, 'https://p2.music.126.net/abc/123.jpg?param=200y200');
      expect(c.any((u) => u.contains('??')), isFalse);
    });

    test('non-netease http keeps original first, https fallback', () {
      expect(
        ArtworkCacheService.candidatesFor('http://img1.kwcdn.kuwo.cn/a.jpg'),
        [
          'http://img1.kwcdn.kuwo.cn/a.jpg',
          'https://img1.kwcdn.kuwo.cn/a.jpg',
        ],
      );
      expect(ArtworkCacheService.candidatesFor(''), isEmpty);
      expect(ArtworkCacheService.candidatesFor('not-a-url'), isEmpty);
    });

    test('headers carry browser UA and source Referer', () {
      final h = ArtworkCacheService.headersFor(
        'https://p2.music.126.net/abc/123.jpg?param=200y200',
      );
      expect(h['User-Agent'], contains('Mozilla'));
      expect(h['Referer'], 'https://music.163.com/');
    });

    test('cache key unifies http/https/param spellings of same cover', () {
      final a = ArtworkCacheService.cacheKeyFor(
        'http://p2.music.126.net/abc/123.jpg',
      );
      final b = ArtworkCacheService.cacheKeyFor(
        'https://p2.music.126.net/abc/123.jpg?param=200y200',
      );
      expect(a, b);
      expect(
        a,
        isNot(
          ArtworkCacheService.cacheKeyFor(
            'http://p2.music.126.net/abc/999.jpg',
          ),
        ),
      );
    });

    test('image byte sniffing accepts png-disguised-as-jpg, rejects html', () {
      // Netease serves PNG bytes at .jpg URLs (verified live).
      expect(
        ArtworkCacheService.isImageBytes([
          0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0,
        ]),
        isTrue,
      );
      expect(
        ArtworkCacheService.isImageBytes([
          0xFF, 0xD8, 0xFF, 0xE0, 0, 0, 0, 0, 0, 0, 0, 0,
        ]),
        isTrue,
      );
      expect(
        ArtworkCacheService.isImageBytes('<html>error</html>'.codeUnits),
        isFalse,
      );
      expect(ArtworkCacheService.isImageBytes(const [1, 2, 3]), isFalse);
    });
  });

  group('netease chart cover fallback', () {
    test('missing picUrl falls back to meting pic by song id', () {
      final entries = BuiltinMusicService.parseNeteaseChart({
        'playlist': {
          'tracks': [
            {
              'id': 12345,
              'name': '无封面歌',
              'ar': [
                {'name': '歌手'},
              ],
              'al': {'name': '专辑'},
              'dt': 200000,
            },
          ],
        },
      });
      expect(entries.single.artworkUrl, contains('type=pic&id=12345'));
    });
  });

  group('similar recommendations filter', () {
    test('drops self and duplicates, caps at 12', () {
      final items = [title('tt1'), title('tt1'), for (var i = 2; i < 20; i++) title('tt$i')];
      final out = StremioService.filterSimilar(items, title('tt1'));
      expect(out.length, 12);
      expect(out.any((t) => t.id == 'tt1'), isFalse);
    });
  });

  group('batch management + lyric scale', () {
    test('batch remove favorites and history', () {
      final state = AppState();
      state.likedTracks = [track('a'), track('b'), track('c')];
      state.likedTrackIds.addAll(['a', 'b', 'c']);
      state.removeLikedTracks({'a', 'c'});
      expect(state.likedTracks.map((t) => t.id), ['b']);
      expect(state.likedTrackIds, {'b'});

      state.musicHistoryTracks = [track('x'), track('y')];
      state.removeMusicHistoryTracks({'x'});
      expect(state.musicHistoryTracks.map((t) => t.id), ['y']);
      state.dispose();
    });

    test('lyric font scale clamps to 0.8-1.5', () {
      final state = AppState();
      state.setLyricFontScale(3);
      expect(state.lyricFontScale, 1.5);
      state.setLyricFontScale(0.1);
      expect(state.lyricFontScale, 0.8);
      state.dispose();
    });
  });
}
