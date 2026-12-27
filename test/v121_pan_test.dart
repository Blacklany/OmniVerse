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
    test('human errors never leak raw HTTP/socket wording', () {
      expect(
        CatpawService.humanError(status: 500, detail: 'socket hang up'),
        contains('连接中断'),
      );
      expect(CatpawService.humanError(status: 403), contains('拒绝访问'));
      expect(
        CatpawService.humanError(status: 500, detail: '剩余空间不足，无法转存'),
        '剩余空间不足，无法转存',
      );
    });
    test('net-disk filenames clean to a title + quality', () {
      final (t, q) = CatpawService.cleanVodTitle(
        '某部电影.2024.2160p.WEB-DL.x265.HDR.中字.mkv',
      );
      expect(t, '某部电影 2024');
      expect(q, '2160p');
      expect(CatpawService.cleanVodTitle('普通片名').$1, '普通片名');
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
