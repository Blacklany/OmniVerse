import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:omniverse/core/services/webox_prelude.dart';
import 'package:omniverse/core/services/webox_service.dart';

void main() {
  group('WeBox v1.1.3', () {
    test('encrypted scripts are detected and rejected', () async {
      expect(WeboxService.isEncrypted('WBXJS1.abc'), isTrue);
      expect(WeboxService.isEncrypted('  WBXJS1.abc'), isTrue);
      expect(WeboxService.isEncrypted('WeBox.define({})'), isFalse);
      final service = WeboxService();
      await expectLater(
        service.importInput('WBXJS1.abc'),
        throwsA(
          isA<WeboxException>().having(
            (e) => e.message,
            'message',
            contains('无法解密'),
          ),
        ),
      );
      await expectLater(
        service.importInput('https://example.com/mino.webox.enc'),
        throwsA(isA<WeboxException>()),
      );
    });

    test('prelude exposes define/ctx/dollar surface', () {
      for (final token in [
        'WeBox',
        '__omniWeboxRun',
        'WBX_ERROR:',
        'parents',
        'closest',
        'aesDecrypt',
        'throwIfAborted',
        'compute',
      ]) {
        expect(weboxPrelude, contains(token), reason: token);
      }
    });

    test('field showWhen visibility', () {
      const field = WeboxField(
        key: 'site',
        label: '站点',
        showWhenKey: 'mode',
        showWhenEquals: 'custom',
      );
      expect(field.visibleFor({'mode': 'custom'}), isTrue);
      expect(field.visibleFor({'mode': 'blog'}), isFalse);
      const oneOf = WeboxField(
        key: 'genre',
        label: '类型',
        showWhenKey: 'category',
        showWhenOneOf: ['1', '6'],
      );
      expect(oneOf.visibleFor({'category': '6'}), isTrue);
      expect(oneOf.visibleFor({'category': '34'}), isFalse);
    });

    test('source JSON roundtrip keeps settings and fields', () {
      const source = WeboxSource(
        id: 'dev.webox.native.tvfans',
        name: 'Destiny TV',
        script: 'WeBox.define({})',
        version: '1.0.0',
        requires: ['html', 'crypto'],
        settingsFields: [
          WeboxField(
            key: 'site',
            label: '网站地址',
            type: 'url',
            defaultValue: 'https://www.tvfans.top/',
          ),
        ],
        settings: {'cookie': 'secret-value'},
        generation: 3,
      );
      final restored = WeboxSource.fromJson(
        jsonDecode(jsonEncode(source.toJson())) as Map<String, dynamic>,
      );
      expect(restored.id, source.id);
      expect(restored.settings['cookie'], 'secret-value');
      expect(restored.generation, 3);
      expect(
        restored.effectiveSettings['site'],
        'https://www.tvfans.top/',
      );
      expect(restored.needsCompute, isFalse);
    });

    test('inspect parses define metadata via runner', () async {
      final service = WeboxService(
        runner: (script, timeout) async => jsonEncode({
          'ok': true,
          'value': {
            'api': '1.1',
            'id': 'user.4kvm',
            'name': '4k影视',
            'version': '1.0.0',
            'icon': '',
            'requires': ['html', 'compute'],
            'cache': {'list': 120, 'detail': 60, 'filters': 3600},
            'settings': {
              'fields': [
                {
                  'key': 'quality',
                  'label': '优先清晰度',
                  'type': 'select',
                  'default': '1080',
                  'options': [
                    {'label': '1080p', 'value': '1080'},
                  ],
                },
              ],
            },
            'methods': ['filters', 'list', 'search', 'detail', 'play'],
          },
        }),
      );
      final source = await service.inspect('WeBox.define({})');
      expect(source.name, '4k影视');
      expect(source.needsCompute, isTrue);
      expect(source.settingsFields.single.key, 'quality');
      expect(source.effectiveSettings['quality'], '1080');
    });

    test('structured ctx.fail error maps to user message', () async {
      final service = WeboxService(
        runner: (script, timeout) async => jsonEncode({
          'ok': false,
          'error': {
            'code': 'AUTH_REQUIRED',
            'message': '站点要求访问验证',
            'details': {
              'fields': ['cookie'],
              'httpStatus': 403,
            },
          },
        }),
      );
      const source = WeboxSource(id: 'x', name: 'X', script: 'WeBox.define({})');
      await expectLater(
        service.list(source),
        throwsA(
          isA<WeboxException>()
              .having((e) => e.code, 'code', 'AUTH_REQUIRED')
              .having((e) => e.fields, 'fields', ['cookie'])
              .having((e) => e.userMessage, 'msg', contains('Cookie')),
        ),
      );
    });
  });
}
