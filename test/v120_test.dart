import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:omniverse/core/catalog_organizer.dart';
import 'package:omniverse/core/models/media_models.dart';
import 'package:omniverse/core/services/app_state.dart';
import 'package:omniverse/core/services/js_spider_prelude.dart';
import 'package:omniverse/core/services/js_spider_service.dart';
import 'package:omniverse/core/services/tvbox_service.dart';

TvboxSite site({
  int type = 3,
  String api = './FTY/drpy2.min.js',
  String ext = './FTY/兔小贝.js',
  String baseUrl = 'https://cfg.test/tvbox.json',
}) => TvboxSite(
  key: 'js1',
  name: '兔小贝',
  type: type,
  api: api,
  ext: ext,
  baseUrl: baseUrl,
);

void main() {
  group('v1.1.2 version', () {
    test('app version is 1.1.2+17', () {
      expect(AppState.appVersion, '1.1.2');
      expect(AppState.appBuildNumber, 17);
    });
  });

  group('JS spider site recognition', () {
    test('type3 drpy engine api is a supported JS site', () {
      final s = site();
      expect(s.isJsSpider, isTrue);
      expect(s.supported, isTrue);
      expect(s.supportLabel, contains('JS'));
    });

    test('type3 rule-file api is a JS site', () {
      expect(site(api: 'https://x.test/js/利奥影视.js').isJsSpider, isTrue);
    });

    test('csp_ JAR and .py stay unsupported', () {
      final jar = site(api: 'csp_Douban', ext: '');
      expect(jar.isJsSpider, isFalse);
      expect(jar.supported, isFalse);
      expect(jar.supportLabel, contains('JAR'));
      final py = site(api: './py/xx.py');
      expect(py.isPythonSpider, isTrue);
      expect(py.supported, isFalse);
      expect(py.supportLabel, contains('Python'));
    });

    test('CMS types unchanged', () {
      expect(site(type: 1, api: 'https://x.test/api.php').supported, isTrue);
      expect(site(type: 1, api: 'https://x.test/api.php').isJsSpider, isFalse);
    });

    test('config counts split CMS / JS / unsupported', () {
      final config = TvboxConfig(
        id: 'c',
        name: 'c',
        sites: [
          site(),
          site(type: 1, api: 'https://x.test/api.php'),
          site(api: 'csp_X', ext: ''),
        ],
      );
      expect(config.jsSites, 1);
      expect(config.cmsSites, 1);
      expect(config.supportedSites, 2);
    });

    test('parseConfig stamps config url as site baseUrl', () {
      final svc = TvboxService();
      final config = svc.parseConfig(
        jsonEncode({
          'sites': [
            {
              'key': 'a',
              'name': '虎牙',
              'type': 3,
              'api': './FTY/drpy2.min.js',
              'ext': './FTY/虎牙.js',
            },
          ],
        }),
        url: 'https://cfg.test/tvbox.json',
      );
      expect(config.sites.single.baseUrl, 'https://cfg.test/tvbox.json');
      expect(config.sites.single.isJsSpider, isTrue);
    });
  });

  group('relative URL resolution', () {
    test('resolves ./FTY against config url', () {
      expect(
        JsSpiderService.resolveRelative(
          './FTY/drpy2.min.js',
          'https://cfg.test/dir/tvbox.json',
        ),
        'https://cfg.test/dir/FTY/drpy2.min.js',
      );
    });

    test('assets:// maps next to the engine', () {
      expect(
        JsSpiderService.resolveSpec(
          'assets://js/lib/cheerio.min.js',
          'https://cfg.test/FTY/drpy2.min.js',
        ),
        'https://cfg.test/FTY/cheerio.min.js',
      );
    });

    test('absolute urls pass through', () {
      expect(
        JsSpiderService.resolveRelative('https://a.test/x.js', 'https://b/'),
        'https://a.test/x.js',
      );
    });
  });

  group('module transform', () {
    test('named import with Chinese identifier', () {
      final m = JsSpiderService.transformModule(
        'import { cheerio, 模板 } from "./drpy-core-lite.min.js";\n'
        'function init(ext) { return 模板; }',
      );
      expect(m.imports.single.spec, './drpy-core-lite.min.js');
      expect(m.imports.single.bindings.map((b) => b.local), ['cheerio', '模板']);
      expect(m.code, isNot(contains('import')));
    });

    test('side-effect and default imports without spaces', () {
      final m = JsSpiderService.transformModule(
        'import cheerio from"assets://js/lib/cheerio.min.js";'
        'import"./crypto-js.js";import"./pako.min.js";'
        'import 模板 from"./模板.js";import{gbkTool}from"./gbk.js";'
        'const x = 1;',
      );
      expect(m.imports.map((i) => i.spec), [
        'assets://js/lib/cheerio.min.js',
        './crypto-js.js',
        './pako.min.js',
        './模板.js',
        './gbk.js',
      ]);
      expect(m.code, contains('const x = 1'));
    });

    test('export list / default / declaration', () {
      final m = JsSpiderService.transformModule(
        'var y = {}; var i = {};\n'
        'export{y as cheerio,i as 模板};',
      );
      expect(m.exports.map((e) => e.exported), ['cheerio', '模板']);
      final d = JsSpiderService.transformModule(
        'function init() {}\nexport default{init:init};',
      );
      expect(d.code, contains('__exports.default = {init:init}'));
      final f = JsSpiderService.transformModule(
        'export function gbkTool() { return 1; }',
      );
      expect(f.exports.single.exported, 'gbkTool');
      expect(f.code, contains('function gbkTool'));
    });

    test('import/export words inside strings are untouched', () {
      const src =
          'var s = "parseImport: expected import";'
          'var t = "export {x}";function init() {}';
      final m = JsSpiderService.transformModule(src);
      expect(m.imports, isEmpty);
      expect(m.code, contains('expected import'));
    });
  });

  group('host prelude', () {
    test('provides the drpy host API surface', () {
      for (final name in [
        'G.req',
        'G.pdfa',
        'G.pdfh',
        'G.pd',
        'G.local',
        'G.md5',
        'G.base64Encode',
        'G.base64Decode',
        'G.aesEncode',
        'G.desEncode',
        'G.joinUrl',
        'G.urljoin',
        'G.getProxyUrl',
        'G.log',
        '__hostReq',
      ]) {
        expect(jsSpiderPrelude, contains(name), reason: name);
      }
    });

    test('no filesystem access in prelude', () {
      expect(jsSpiderPrelude, isNot(contains('require(')));
      expect(jsSpiderPrelude, isNot(contains('FileReader')));
    });
  });

  group('result parsing (mock rule output)', () {
    test('vod list from drpy search JSON', () {
      final vods = JsSpiderService.vodListFromResult({
        'list': [
          {
            'vod_id': '/play/2384@@小星星@@https://img.test/a.png',
            'vod_name': '小星星',
            'vod_pic': 'https://img.test/a.png',
            'vod_remarks': '02:45',
          },
          {'vod_id': '', 'vod_name': 'bad'},
        ],
      }, site());
      expect(vods.single.name, '小星星');
      expect(vods.single.siteName, '兔小贝');
    });

    test('detail play groups parse separators', () {
      final vod = JsSpiderService.vodFromJson({
        'vod_id': '1',
        'vod_name': '片',
        'vod_play_from': '线路A\$\$\$线路B',
        'vod_play_url': '第1集\$https://x.test/1.m3u8#第2集\$https://x.test/2.m3u8\$\$\$正片\$https://y.test/play/1',
      }, site());
      expect(vod.playGroups.length, 2);
      expect(vod.playGroups.first.episodes.length, 2);
      expect(vod.playGroups.first.episodes.first.isDirect, isTrue);
    });

    test('play result: direct, parse=1, header json string', () {
      final direct = JsSpiderService.playFromResult({
        'parse': 0,
        'url': 'https://cdn.test/a.flv?wsSecret=x',
        'header': '{"user-agent":"Mozilla/5.0"}',
      });
      expect(direct.isDirect, isTrue);
      expect(direct.headers['user-agent'], 'Mozilla/5.0');

      final sniff = JsSpiderService.playFromResult({
        'parse': 1,
        'url': 'https://m.huya.com/123',
      });
      expect(sniff.isDirect, isFalse);
      expect(sniff.parse, 1);

      // parse=1 but the lazy already produced a direct mp4.
      final lazyDirect = JsSpiderService.playFromResult({
        'parse': 1,
        'url': 'https://cdn.test/a.mp4',
      });
      expect(lazyDirect.isDirect, isTrue);
    });

    test('play result without url throws human error', () {
      expect(
        () => JsSpiderService.playFromResult({'parse': 1, 'url': ''}),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('engine + rule fetch (mock http)', () {
    test('builds bundle and calls runner with prelude+engine+rule', () async {
      final fetched = <String>[];
      final client = MockClient((req) async {
        fetched.add(req.url.toString());
        final path = req.url.path;
        if (path.endsWith('drpy2.min.js')) {
          return http.Response.bytes(
            utf8.encode('import { cheerio, 模板 } from "./drpy-core-lite.min.js";\n'
            'function init(ext) {}\n'
            'function home() { return JSON.stringify({class: []}); }\n'
            'function homeVod() {}\n'
            'export default {init: init, home: home, homeVod: homeVod};'),
            200,
          );
        }
        if (path.endsWith('drpy-core-lite.min.js')) {
          return http.Response.bytes(
            utf8.encode('var y = {}; var i = {}; export{y as cheerio,i as 模板};'),
            200,
          );
        }
        if (path.endsWith('.js')) {
          return http.Response.bytes(
            utf8.encode("var rule = {title:'x',一级:'json:list'};"),
            200,
          );
        }
        return http.Response('nf', 404);
      });
      String? script;
      final svc = JsSpiderService(
        client: client,
        cacheDir: await Directory.systemTemp.createTemp('js_spider_test'),
        runner: (s, timeout) async {
          script = s;
          return jsonEncode({
            'ok': true,
            'result': jsonEncode({
              'class': [
                {'type_id': '2', 'type_name': '儿歌'},
              ],
            }),
          });
        },
      );
      final cats = await svc.categories(site());
      expect(cats.single.name, '儿歌');
      expect(fetched.any((u) => u.contains('drpy-core-lite')), isTrue);
      expect(script, contains('__hostReq'));
      expect(script, contains('var rule'));
      expect(script, contains('__engine'));
      expect(script, isNot(contains('import {')));
    });

    test('relative api without config url errors in human words', () async {
      final svc = JsSpiderService(
        client: MockClient((_) async => http.Response('', 404)),
        runner: (s, t) async => '{}',
      );
      await expectLater(
        svc.categories(site(baseUrl: '')),
        throwsA(
          predicate(
            (e) => '$e'.contains('相对路径') && '$e'.contains('重新导入'),
          ),
        ),
      );
    });

    test('engine error envelope becomes human exception', () async {
      final client = MockClient((req) async {
        if (req.url.path.endsWith('drpy2.min.js')) {
          return http.Response.bytes(
            utf8.encode(
              'function init(ext) {} function homeVod() {} '
              'export default {init: init};',
            ),
            200,
          );
        }
        return http.Response.bytes(
          utf8.encode("var rule = {一级:'x'};"),
          200,
        );
      });
      final svc = JsSpiderService(
        client: client,
        cacheDir: await Directory.systemTemp.createTemp('js_spider_test2'),
        runner: (s, t) async =>
            jsonEncode({'ok': false, 'error': 'Cannot read properties'}),
      );
      await expectLater(
        svc.categories(site()),
        throwsA(predicate((e) => '$e'.contains('执行失败'))),
      );
    });
  });

  group('catalog organizer', () {
    MediaTitle title({
      String id = 'tt1234567',
      String type = 'movie',
      double rating = 0,
      String source = 'Cinemeta',
      String? poster,
      String description = '',
      List<String> genres = const [],
      int year = 2024,
    }) => MediaTitle(
      id: id,
      title: '片$id',
      originalTitle: '',
      type: type,
      year: year,
      rating: rating,
      durationLabel: '',
      genres: genres,
      description: description,
      paletteStart: 0,
      paletteEnd: 0,
      accentHex: 0,
      posterUrl: poster,
      isSeries: type == 'series',
      sourceAddon: source,
    );

    test('dedupe by IMDb id keeps richer copy and unions genres', () {
      final poor = title(genres: ['Drama']);
      final rich = title(
        id: 'tt1234567:1',
        source: 'Other',
        poster: 'https://img.test/p.jpg',
        description: '简介',
        genres: ['Action'],
        rating: 8.5,
      );
      final out = CatalogOrganizer.dedupe([poor, rich]);
      expect(out.length, 1);
      expect(out.single.posterUrl, 'https://img.test/p.jpg');
      expect(out.single.rating, 8.5);
      expect(out.single.genres, containsAll(['Action', 'Drama']));
    });

    test('dedupe preserves order and separates movie/series rows', () {
      final items = CatalogOrganizer.dedupe([
        title(id: 'tt0000001'),
        title(id: 'tt0000002', type: 'series'),
        title(id: 'tt0000003'),
      ]);
      expect(CatalogOrganizer.byType(items, 'movie').length, 2);
      expect(CatalogOrganizer.byType(items, 'series').length, 1);
    });

    test('topRated ranks by rating, drops unrated', () {
      final items = [
        title(id: 'tt0000001', rating: 7),
        title(id: 'tt0000002'),
        title(id: 'tt0000003', rating: 9.1),
      ];
      final top = CatalogOrganizer.topRated(items);
      expect(top.map((m) => m.id), ['tt0000003', 'tt0000001']);
    });

    test('genre tags by frequency with Chinese labels', () {
      final items = [
        title(id: 'tt0000001', genres: ['Action', 'Drama']),
        title(id: 'tt0000002', genres: ['Action']),
      ];
      expect(CatalogOrganizer.genreTags(items).first, 'Action');
      expect(CatalogOrganizer.genreLabel('Action'), '动作');
      expect(CatalogOrganizer.genreLabel('未知'), '未知');
    });

    test('source groups need enough items', () {
      final items = [
        for (var i = 0; i < 7; i++) title(id: 'tt100000$i', source: 'A'),
        title(id: 'tt2000001', source: 'B'),
      ];
      final groups = CatalogOrganizer.bySource(items);
      expect(groups.single.source, 'A');
      expect(CatalogOrganizer.sources(items), ['A', 'B']);
    });

    test('hero pick prefers rated title with artwork', () {
      final items = [
        title(id: 'tt0000001', rating: 9.9),
        title(id: 'tt0000002', rating: 8, poster: 'https://img.test/x.jpg'),
      ];
      expect(CatalogOrganizer.heroPick(items)!.id, 'tt0000002');
    });
  });
}
