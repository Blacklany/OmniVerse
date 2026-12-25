import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omniverse/core/services/app_state.dart';
import 'package:omniverse/core/services/catpaw_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('CatPaw address derivation', () {
    test('md5 address derives script and config in same directory', () {
      final urls = CatpawService.deriveUrls(
        'https://example.com/catpaw/index.js.md5',
      );
      expect(urls.md5Url, 'https://example.com/catpaw/index.js.md5');
      expect(urls.scriptUrl, 'https://example.com/catpaw/index.js');
      expect(urls.configUrl, 'https://example.com/catpaw/index.config.js');
      expect(urls.inputWasMd5, isTrue);
    });

    test('index.js address derives sibling md5 and config', () {
      final urls = CatpawService.deriveUrls(
        'https://cdn.test/a/b/index.js',
      );
      expect(urls.md5Url, 'https://cdn.test/a/b/index.js.md5');
      expect(urls.scriptUrl, 'https://cdn.test/a/b/index.js');
      expect(urls.configUrl, 'https://cdn.test/a/b/index.config.js');
      expect(urls.inputWasMd5, isFalse);
    });

    test('directory and bare host addresses resolve inside', () {
      final dir = CatpawService.deriveUrls('https://example.com/catpaw/');
      expect(dir.scriptUrl, 'https://example.com/catpaw/index.js');
      expect(dir.md5Url, 'https://example.com/catpaw/index.js.md5');
      final host = CatpawService.deriveUrls('https://example.com');
      expect(host.scriptUrl, 'https://example.com/index.js');
    });

    test('config address and non-http input are rejected', () {
      expect(
        () => CatpawService.deriveUrls(
          'https://example.com/catpaw/index.config.js',
        ),
        throwsA(isA<CatpawException>()),
      );
      expect(
        () => CatpawService.deriveUrls('index.js.md5'),
        throwsA(isA<CatpawException>()),
      );
      expect(
        () => CatpawService.deriveUrls('  '),
        throwsA(isA<CatpawException>()),
      );
    });

    test('source id is stable and name comes from host/directory', () {
      const md5Url = 'https://example.com/catpaw/index.js.md5';
      expect(
        CatpawService.sourceIdFor(md5Url),
        CatpawService.sourceIdFor(md5Url),
      );
      expect(CatpawService.deriveName(md5Url), 'example.com/catpaw');
      expect(
        CatpawService.deriveName('https://example.com/index.js.md5'),
        'example.com',
      );
      expect(CatpawService.extractMd5('ABCDEF0123456789ABCDEF0123456789\n'),
          'abcdef0123456789abcdef0123456789');
      expect(CatpawService.extractMd5('not a hash'), isNull);
    });

    test('source JSON round-trips', () {
      final source = CatpawSource(
        id: 'abc123',
        name: '测试源',
        md5Url: 'https://example.com/catpaw/index.js.md5',
        addedAt: DateTime(2026, 12, 25, 12, 30),
      );
      final restored = CatpawSource.fromJson(source.toJson());
      expect(restored.id, source.id);
      expect(restored.name, source.name);
      expect(restored.md5Url, source.md5Url);
      expect(restored.addedAt, source.addedAt);
    });
  });

  group('CatPaw config parsing', () {
    test('sites keep type 3 only, dedupe keys, read indexs', () {
      final sites = CatpawService.parseConfigSites({
        'video': {
          'sites': [
            {
              'key': 'pan',
              'name': '豆瓣|首页',
              'type': 3,
              'api': '/spider/pan/3',
              'indexs': 1,
            },
            {'key': 'vod', 'name': '影视站', 'type': 3, 'api': '/spider/vod/3'},
            {'key': 'pan', 'name': '重复', 'type': 3, 'api': '/spider/pan2/3'},
            {'key': 'live', 'name': '直播', 'type': 1, 'api': '/live'},
            {'key': '', 'name': '无 key', 'type': 3, 'api': '/x'},
          ],
        },
      });
      expect(sites.map((s) => s.key), ['pan', 'vod']);
      // indexs: 1 = discovery site: tap jumps to aggregate
      // search; it is not itself an aggregate candidate.
      expect(sites.first.isIndex, isTrue);
      expect(sites.first.searchable, isFalse);
      expect(sites.last.isIndex, isFalse);
      expect(sites.last.searchable, isTrue);
      expect(sites.first.api, '/spider/pan/3');
    });

    test('non-CatPaw payloads throw so the port probe skips them', () {
      expect(
        () => CatpawService.parseConfigSites({'hello': 'world'}),
        throwsFormatException,
      );
      expect(
        () => CatpawService.parseConfigSites('nope'),
        throwsFormatException,
      );
      expect(
        CatpawService.parseConfigSites({
          'video': {'sites': []},
        }),
        isEmpty,
      );
    });
  });

  group('CatPaw vod / play parsing', () {
    test('vod_play_from/url split into lines and episodes', () {
      final groups = CatpawService.parsePlayGroups(
        r'线路一$$$网盘',
        r'第1集$id-1#第2集$id-2$$$正片$push://https://pan.test/s/abc',
      );
      expect(groups, hasLength(2));
      expect(groups[0].from, '线路一');
      expect(groups[0].episodes.map((e) => e.name), ['第1集', '第2集']);
      expect(groups[0].episodes.map((e) => e.id), ['id-1', 'id-2']);
      expect(groups[1].from, '网盘');
      // push:// ids pass through untouched for /play.
      expect(groups[1].episodes.single.id, 'push://https://pan.test/s/abc');
      expect(groups[1].episodes.single.isPush, isTrue);
    });

    test('missing line names and bare episode ids are tolerated', () {
      final groups = CatpawService.parsePlayGroups('', r'only-id$$$第1集$x');
      expect(groups.map((g) => g.from), ['线路1', '线路2']);
      expect(groups[0].episodes.single.name, '播放');
      expect(groups[0].episodes.single.id, 'only-id');
      expect(CatpawService.parsePlayGroups('a', ''), isEmpty);
    });

    test('vod fields, relative pic and push id name fallback', () {
      final vod = CatpawService.parseVod(
        {
          'vod_id': 'push://https://pan.test/s/share-name',
          'vod_name': '',
          'vod_pic': '/pic/1.jpg',
          'vod_remarks': '更新至第8集',
          'vod_play_from': '网盘',
          'vod_play_url': r'正片$file-1',
        },
        siteKey: 'pan',
        siteName: '网盘搜索',
        baseUrl: 'http://127.0.0.1:9988',
      );
      expect(vod.isPush, isTrue);
      expect(vod.name, 'share-name');
      expect(vod.pic, 'http://127.0.0.1:9988/pic/1.jpg');
      expect(vod.siteKey, 'pan');
      expect(vod.playGroups.single.episodes.single.id, 'file-1');
    });

    test('play url array pairs quality names with addresses', () {
      final options = CatpawService.parsePlayOptions([
        '1080P',
        'http://127.0.0.1:9988/proxy/a.m3u8',
        '720P',
        'http://127.0.0.1:9988/proxy/b.m3u8',
      ]);
      expect(options.map((o) => o.name), ['1080P', '720P']);
      expect(options.map((o) => o.url), [
        'http://127.0.0.1:9988/proxy/a.m3u8',
        'http://127.0.0.1:9988/proxy/b.m3u8',
      ]);
      expect(options.first.isHls, isTrue);
    });

    test('play url string, bare url list and odd tail', () {
      expect(
        CatpawService.parsePlayOptions('https://cdn.test/v.mp4').single.url,
        'https://cdn.test/v.mp4',
      );
      final bare = CatpawService.parsePlayOptions([
        'https://cdn.test/a.mp4',
        'https://cdn.test/b.mp4',
      ]);
      expect(bare.map((o) => o.name), ['画质1', '画质2']);
      final odd = CatpawService.parsePlayOptions([
        '高清',
        'https://cdn.test/a.mp4',
        '孤儿画质名',
      ]);
      expect(odd, hasLength(1));
      expect(CatpawService.parsePlayOptions(''), isEmpty);
      expect(CatpawService.parsePlayOptions(null), isEmpty);
    });

    test('play result merges headers, resolves proxy path, reads toast', () {
      final result = CatpawService.parsePlay(
        {
          'url': ['原画', '/proxy/stream.m3u8'],
          'header': {'User-Agent': 'CatPaw', 'Referer': 'https://pan.test/'},
          'parse': 0,
          'action': {'action': 'toast', 'message': '已切换到原画'},
        },
        baseUrl: 'http://127.0.0.1:9990',
      );
      expect(result.options.single.url, 'http://127.0.0.1:9990/proxy/stream.m3u8');
      expect(result.headers['User-Agent'], 'CatPaw');
      expect(result.headers['Referer'], 'https://pan.test/');
      expect(result.toast, '已切换到原画');
      expect(result.parse, 0);
    });

    test('toast extraction covers action shapes', () {
      expect(
        CatpawService.extractToast({
          'action': 'toast',
          'message': '需要填 Cookie',
        }),
        '需要填 Cookie',
      );
      expect(
        CatpawService.extractToast({'action': 'toast:已完成'}),
        '已完成',
      );
      expect(CatpawService.extractToast({'toast': '提示'}), '提示');
      expect(CatpawService.extractToast({'list': []}), isNull);
    });

    test('home categories/filters and category page parse', () {
      final home = CatpawService.parseHome({
        'class': [
          {'type_id': '1', 'type_name': '电影', 'type_flag': 0},
          {'type_id': 2, 'type_name': '剧集'},
        ],
        'filters': {
          '1': [
            {
              'key': 'area',
              'name': '地区',
              'value': [
                {'n': '全部', 'v': ''},
                {'n': '大陆', 'v': 'cn'},
              ],
            },
          ],
        },
        'list': [
          {'vod_id': 'v1', 'vod_name': '推荐片'},
        ],
      });
      expect(home.categories.map((c) => c.name), ['电影', '剧集']);
      expect(home.categories.last.id, '2');
      expect(home.filters['1']!.single.options.last.value, 'cn');
      expect(home.list.single.name, '推荐片');

      final page = CatpawService.parsePage(
        {
          'list': [
            {'vod_id': 'v2', 'vod_name': '分类片'},
          ],
          'page': 2,
          'pagecount': 5,
          'total': 99,
          'filter': [
            {
              'key': 'year',
              'name': '年份',
              'value': [
                {'n': '2026', 'v': '2026'},
              ],
            },
          ],
        },
        fallbackPage: 1,
      );
      expect(page.page, 2);
      expect(page.pageCount, 5);
      expect(page.hasMore, isTrue);
      expect(page.filters.single.key, 'year');
    });
  });

  group('CatPaw import + start (mock http)', () {
    late Directory docs;

    setUp(() async {
      docs = await Directory.systemTemp.createTemp('catpaw_test_');
    });

    tearDown(() async {
      if (await docs.exists()) await docs.delete(recursive: true);
    });

    Future<http.Response> Function(http.Request) bundleHandler(
      String script, {
      String? md5Override,
    }) {
      return (req) async {
        final path = req.url.path;
        if (path.endsWith('index.js.md5')) {
          return http.Response(
            md5Override ?? md5.convert(utf8.encode(script)).toString(),
            200,
          );
        }
        if (path.endsWith('index.config.js')) {
          return http.Response('module.exports = {};', 200);
        }
        if (path.endsWith('index.js')) {
          return http.Response.bytes(utf8.encode(script), 200);
        }
        return http.Response('', 404);
      };
    }

    MockClient bundleClient(String script, {String? md5Override}) =>
        MockClient(bundleHandler(script, md5Override: md5Override));

    test('import downloads, verifies md5 and writes bundle files', () async {
      const script = 'console.log("catpaw");';
      final service = CatpawService(
        client: bundleClient(script),
        documentsDir: () async => docs,
      );
      final source = await service.importInput(
        'https://example.com/catpaw/index.js.md5',
      );
      expect(source.name, 'example.com/catpaw');
      expect(source.md5Url, 'https://example.com/catpaw/index.js.md5');
      final dir = Directory('${docs.path}/catpaw/${source.id}');
      expect(
        await File('${dir.path}/index.js').readAsString(),
        script,
      );
      expect(await File('${dir.path}/index.config.js').exists(), isTrue);
    });

    test('md5 mismatch rejects the import and writes nothing', () async {
      final service = CatpawService(
        client: bundleClient(
          'console.log("x");',
          md5Override: '00000000000000000000000000000000',
        ),
        documentsDir: () async => docs,
      );
      await expectLater(
        service.importInput('https://example.com/catpaw/index.js.md5'),
        throwsA(
          isA<CatpawException>().having(
            (e) => e.message,
            'message',
            contains('MD5 校验不通过'),
          ),
        ),
      );
      expect(await Directory('${docs.path}/catpaw').exists(), isFalse);
    });

    test('ensureStarted starts once; another source needs restart', () async {
      const script = 'console.log("catpaw");';
      final started = <String>[];
      final client = MockClient((req) async {
        if (req.url.host == '127.0.0.1' && req.url.path == '/config') {
          if (req.url.port != CatpawService.firstPort) {
            return http.Response('', 404);
          }
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'video': {
                'sites': [
                  {
                    'key': 'pan',
                    'name': '网盘搜索',
                    'type': 3,
                    'api': '/spider/pan/3',
                    'indexs': 1,
                  },
                ],
              },
            })),
            200,
          );
        }
        // Bundle download / update check.
        return bundleHandler(script)(req);
      });
      final service = CatpawService(
        client: client,
        documentsDir: () async => docs,
        nativeStarter: (scriptPath, workDir) async {
          started.add(scriptPath);
        },
        startTimeout: const Duration(seconds: 8),
      );
      final source = await service.importInput(
        'https://example.com/catpaw/index.js.md5',
      );
      final session = await service.ensureStarted(source);
      expect(session.port, CatpawService.firstPort);
      expect(session.sites.single.key, 'pan');
      expect(session.configCenterUrl, 'http://127.0.0.1:9988/website/');
      expect(started, hasLength(1));
      expect(started.single, endsWith('/catpaw/${source.id}/index.js'));

      // Same source again: live session, no second native start.
      final again = await service.ensureStarted(source);
      expect(identical(again, session), isTrue);
      expect(started, hasLength(1));
      expect(service.needsRestartFor(source), isFalse);

      // Different source: selection is saved by AppState, but Node
      // cannot restart in-process.
      final other = CatpawSource(
        id: 'other-source',
        name: '另一个源',
        md5Url: 'https://other.test/index.js.md5',
        addedAt: DateTime(2026),
      );
      expect(service.needsRestartFor(other), isTrue);
      await expectLater(
        service.ensureStarted(other),
        throwsA(
          isA<CatpawException>().having(
            (e) => e.needsRestart,
            'needsRestart',
            isTrue,
          ),
        ),
      );
      expect(started, hasLength(1));
    });
  });

  group('CatPaw AppState persistence + backup', () {
    test('sources and active selection survive backup round-trip', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      final source = CatpawSource(
        id: 'abc123',
        name: '测试源',
        md5Url: 'https://example.com/catpaw/index.js.md5',
        addedAt: DateTime(2026, 12, 25),
      );
      state.addCatpawSource(source);
      expect(state.activeCatpawSource?.id, 'abc123');

      final json = state.exportBackupJson();
      final map = jsonDecode(json) as Map<String, dynamic>;
      expect(map['version'], '1.2.0');
      expect(map['activeCatpawSourceId'], 'abc123');
      expect((map['catpawSources'] as List).single['name'], '测试源');

      final restored = AppState();
      // Minimal backup: applying a full export would also restore
      // Stremio addons and kick off a catalog network load.
      final data = await restored.previewBackupJson(
        jsonEncode({
          'app': 'OmniVerse',
          'version': '1.2.0',
          'catpawSources': [source.toJson()],
          'activeCatpawSourceId': 'abc123',
        }),
      );
      expect(data.catpawSources?.single.id, 'abc123');
      await restored.applyBackup(data);
      expect(restored.catpawSources.single.md5Url, source.md5Url);
      expect(restored.activeCatpawSourceId, 'abc123');

      restored.setMovieEcosystem('catpaw');
      expect(restored.movieEcosystem, 'catpaw');
      state.dispose();
      restored.dispose();
    });
  });

  group('CatPaw config centre path probe', () {
    CatpawSession session() =>
        CatpawSession(sourceId: 's', port: 9988, sites: const []);

    test('current bundle: /website/ wins, root 404 skipped', () async {
      final service = CatpawService(
        client: MockClient((req) async {
          if (req.url.path == '/website/') {
            return http.Response(
              '<!doctype html><html></html>',
              200,
              headers: {'content-type': 'text/html'},
            );
          }
          return http.Response('{"message":"Route not found"}', 404);
        }),
      );
      final s = session();
      expect(
        await service.resolveConfigCenterUrl(s),
        'http://127.0.0.1:9988/website/',
      );
      // Cached on the session.
      expect(s.configCenterUrl, 'http://127.0.0.1:9988/website/');
    });

    test('older bundle: falls back to root page', () async {
      final service = CatpawService(
        client: MockClient((req) async {
          if (req.url.path == '/') {
            return http.Response(
              '<html></html>',
              200,
              headers: {'content-type': 'text/html; charset=utf-8'},
            );
          }
          return http.Response('not found', 404);
        }),
      );
      expect(
        await service.resolveConfigCenterUrl(session()),
        'http://127.0.0.1:9988/',
      );
    });
  });
}
