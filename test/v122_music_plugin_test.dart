import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:omniverse/core/models/media_models.dart';
import 'package:omniverse/core/services/app_state.dart';
import 'package:omniverse/core/services/music_plugin_service.dart';

MusicPlugin scriptPlugin(String id, String name, {String script = ''}) =>
    MusicPlugin(
      id: id,
      name: name,
      version: '1.0',
      url: '',
      format: MusicPluginFormat.script,
      description: '',
      settingsValues: {MusicPluginService.scriptKey: script},
    );

MusicTrack trackFrom(String source, String pluginName) => MusicTrack(
  id: '$source:12345',
  title: '歌',
  artist: '歌手',
  album: '',
  durationSeconds: 200,
  paletteStart: 0,
  paletteEnd: 0,
  sourcePluginName: pluginName,
  source: source,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  group('script plugins do not evict each other', () {
    test('adding netease keeps kuwo (both url empty)', () {
      final state = AppState();
      state.addMusicPlugin(scriptPlugin('script_kuwo', '酷我音乐'));
      state.addMusicPlugin(scriptPlugin('script_netease', '网易云音乐'));
      expect(
        state.musicPlugins.map((p) => p.id),
        containsAll(['script_kuwo', 'script_netease']),
      );
      expect(state.musicPlugins.length, 2);
      state.dispose();
    });

    test('same id replaces, same non-empty url replaces', () {
      final state = AppState();
      state.addMusicPlugin(scriptPlugin('script_kuwo', '酷我音乐'));
      state.addMusicPlugin(scriptPlugin('script_kuwo', '酷我音乐 v2'));
      expect(state.musicPlugins.length, 1);
      expect(state.musicPlugins.single.name, '酷我音乐 v2');

      const eclipse = MusicPlugin(
        id: 'eclipse_a',
        name: 'A',
        version: '1',
        url: 'https://a.test/manifest.json',
        format: MusicPluginFormat.eclipse,
        description: '',
      );
      const eclipseSameUrl = MusicPlugin(
        id: 'eclipse_b',
        name: 'B',
        version: '1',
        url: 'https://a.test/manifest.json',
        format: MusicPluginFormat.eclipse,
        description: '',
      );
      state.addMusicPlugin(eclipse);
      state.addMusicPlugin(eclipseSameUrl);
      expect(
        state.musicPlugins.where((p) => p.url.isNotEmpty).single.id,
        'eclipse_b',
      );
      // The script plugin survived the eclipse adds too.
      expect(state.musicPlugins.length, 2);
      state.dispose();
    });
  });

  group('resolve quality ladder', () {
    test('starts at 320k (not bare 320) and retries lower tiers', () {
      expect(MusicPluginService.scriptResolveQualities.first, '320k');
      expect(
        MusicPluginService.scriptResolveQualities,
        containsAll(['320k', '192k', '128k']),
      );
      expect(MusicPluginService.scriptResolveQualities, isNot(contains('320')));
    });
  });

  group('resolve timeout budget', () {
    test('per-attempt 6s, total 15s, then no more retries', () {
      expect(
        MusicPluginService.resolveAttemptBudget(Duration.zero),
        const Duration(seconds: 6),
      );
      expect(
        MusicPluginService.resolveAttemptBudget(const Duration(seconds: 6)),
        const Duration(seconds: 6),
      );
      // Last tier only gets what is left of the total budget.
      expect(
        MusicPluginService.resolveAttemptBudget(const Duration(seconds: 12)),
        const Duration(seconds: 3),
      );
      expect(
        MusicPluginService.resolveAttemptBudget(const Duration(seconds: 15)),
        Duration.zero,
      );
      expect(
        MusicPluginService.resolveAttemptBudget(const Duration(seconds: 99)),
        Duration.zero,
      );
      // Three hung tiers can never exceed the total budget.
      expect(
        MusicPluginService.scriptResolveTotalTimeout.inSeconds,
        lessThan(
          MusicPluginService.scriptResolveAttemptTimeout.inSeconds *
              MusicPluginService.scriptResolveQualities.length,
        ),
      );
    });
  });

  group('netease outer-link fallback', () {
    test('netease plugin + numeric id yields outer url', () {
      final plugin = scriptPlugin(
        'script_netease',
        '网易云音乐',
        script: 'fetch https://music.163.com/api via gdstudio',
      );
      expect(
        MusicPluginService.neteaseOuterUrl(plugin, '12345'),
        'https://music.163.com/song/media/outer/url?id=12345.mp3',
      );
    });

    test('script body alone identifies netease; kuwo never falls back', () {
      final unnamed = scriptPlugin(
        'script_x',
        '我的插件',
        script: 'var u = "https://music.163.com/song";',
      );
      expect(
        MusicPluginService.neteaseOuterUrl(unnamed, '999'),
        contains('id=999.mp3'),
      );
      final kuwo = scriptPlugin(
        'script_kuwo',
        '酷我音乐',
        script: 'https://www.kuwo.cn/api',
      );
      expect(MusicPluginService.neteaseOuterUrl(kuwo, '12345'), isNull);
    });

    test('non-numeric id never fabricates a link', () {
      final plugin = scriptPlugin('script_netease', '网易云音乐');
      expect(MusicPluginService.neteaseOuterUrl(plugin, 'abc'), isNull);
      expect(MusicPluginService.neteaseOuterUrl(plugin, ''), isNull);
      expect(MusicPluginService.neteaseOuterUrl(plugin, '12a3'), isNull);
    });
  });

  group('stream headers', () {
    test('netease CDN gets UA + music.163.com referer', () {
      final h = MusicPluginService.streamHeadersFor(
        'https://m801.music.126.net/abc/song.mp3',
      );
      expect(h['User-Agent'], contains('Mozilla'));
      expect(h['Referer'], 'https://music.163.com/');
    });

    test('kuwo CDN gets UA + kuwo.cn referer', () {
      for (final url in [
        'http://nmobi.kuwo.cn/abc/song.mp3',
        'https://sycdn.kuwo.cn/abc/song.mp3',
      ]) {
        final h = MusicPluginService.streamHeadersFor(url);
        expect(h['User-Agent'], contains('Mozilla'), reason: url);
        expect(h['Referer'], 'https://www.kuwo.cn/', reason: url);
      }
    });

    test('outer-link host and source hint both resolve referer', () {
      expect(
        MusicPluginService.streamHeadersFor(
          'https://music.163.com/song/media/outer/url?id=1.mp3',
        )['Referer'],
        'https://music.163.com/',
      );
      expect(
        MusicPluginService.streamHeadersFor(
          'https://cdn.example-cdn.net/song.mp3',
          sourceHint: 'script_kuwo 酷我音乐',
        )['Referer'],
        'https://www.kuwo.cn/',
      );
    });

    test('unknown host still gets UA, no guessed referer', () {
      final h = MusicPluginService.streamHeadersFor(
        'https://cdn.example-cdn.net/song.mp3',
      );
      expect(h['User-Agent'], contains('Mozilla'));
      expect(h.containsKey('Referer'), isFalse);
    });
  });

  group('resolve failure wording', () {
    test('installed plugin + null resolve says plugin failed', () {
      final state = AppState();
      state.addMusicPlugin(scriptPlugin('script_kuwo', '酷我音乐'));
      final msg = state.resolveFailureMessage(
        trackFrom('script_kuwo', '酷我音乐'),
      );
      expect(msg, contains('插件「酷我音乐」取链失败'));
      expect(msg, isNot(contains('还没有可用音源')));
      state.dispose();
    });

    test('missing plugin keeps the no-source wording', () {
      final state = AppState();
      final msg = state.resolveFailureMessage(
        trackFrom('script_gone', '已删插件'),
      );
      expect(msg, contains('已不在插件列表'));
      state.dispose();
    });

    test('humanize keeps plugin resolve failure verbatim', () {
      expect(
        AppState.humanizePlaybackError(
          Exception('网易云音乐 取链失败：HTTP 403'),
        ),
        '网易云音乐 取链失败：HTTP 403',
      );
      expect(
        AppState.humanizePlaybackError(
          Exception('插件「酷我音乐」取链超时：音源接口无响应'),
        ),
        '插件「酷我音乐」取链超时：音源接口无响应',
      );
    });
  });
}
