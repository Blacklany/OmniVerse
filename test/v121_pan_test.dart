import 'package:flutter_test/flutter_test.dart';
import 'package:omniverse/core/services/catpaw_service.dart';

void main() {
  group('net-disk play detection (transfer guard)', () {
    test('pan flags are net-disk', () {
      for (final flag in ['夸克原画', '阿里原画', 'UC', '115原画', '123', '天翼', '百度']) {
        expect(
          CatpawService.isNetDiskPlay(flag: flag, id: 'file123'),
          isTrue,
          reason: flag,
        );
      }
    });
    test('push ids and share hosts are net-disk', () {
      expect(
        CatpawService.isNetDiskPlay(flag: '线路1', id: 'push://https://pan.quark.cn/s/x'),
        isTrue,
      );
      expect(
        CatpawService.isNetDiskPlay(flag: '线路1', id: 'https://www.alipan.com/s/x'),
        isTrue,
      );
    });
    test('direct lines are not net-disk', () {
      expect(
        CatpawService.isNetDiskPlay(
          flag: '线路1',
          id: 'https://cdn.example.com/a.m3u8',
          siteName: '某站',
        ),
        isFalse,
      );
    });
  });
}
