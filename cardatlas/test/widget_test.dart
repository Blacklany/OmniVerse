import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final j = jsonDecode(File('assets/data.json').readAsStringSync()) as Map;
  final channels = (j['channels'] as List).cast<Map>();
  final regionCodes = (j['regions'] as List).map((r) => (r as Map)['code']).toSet();

  Map byName(String part) =>
      channels.firstWhere((c) => (c['name'] as String).contains(part));

  test('data.json structure', () {
    expect(channels.length, greaterThan(100));
    expect((j['regions'] as List).length, greaterThan(30));
    expect(j['date'], '2026-12-24');
  });

  test('region codes valid, ids and name+url unique', () {
    final ids = <String>{};
    final nameUrl = <String>{};
    for (final c in channels) {
      expect(ids.add(c['id'] as String), isTrue, reason: 'dup id ${c['id']}');
      expect(nameUrl.add('${c['name']}|${c['url']}'), isTrue,
          reason: 'dup entry ${c['name']}');
      for (final r in (c['regions'] as List)) {
        expect(regionCodes.contains(r), isTrue, reason: '${c['name']} bad region $r');
      }
    }
  });

  test('kind rules: sellers have regions, non-sellers labelled', () {
    for (final c in channels) {
      final kind = c['kind'] ?? 'seller';
      if (kind == 'seller') {
        expect((c['regions'] as List).isNotEmpty, isTrue,
            reason: 'seller ${c['name']} has no region');
      }
      if (kind == 'comparison' || kind == 'unverified' || kind == 'b2b') {
        expect(c['regions'], isEmpty,
            reason: '$kind ${c['name']} must not appear on region pages');
      }
    }
  });

  test('known misassignments stay fixed', () {
    expect(byName('Pockyt')['regions'], ['US']); // 美区卡,支付宝适配≠中区
    expect(byName('GG.deals')['kind'], 'comparison');
    expect(byName('Allkeyshop')['kind'], 'comparison');
    expect(byName('GiftCardGranny')['kind'], 'comparison');
    expect(byName('Apple 日本官网')['regions'], ['JP']);
    expect(byName('DITO')['regions'], ['PH']);
    expect(byName('UniPin')['regions'], ['US']); // 菲站卖美区卡
    expect(byName('Pick n Pay')['regions'], ['ZA']);
    expect(channels.firstWhere((c) => c['name'] == 'Eneba')['regions'], containsAll(['GLOBAL', 'CN']));
    // Gamivo/Difmark 中区卡复核未见页面证据,不得挂 CN
    expect((byName('Gamivo')['regions'] as List).contains('CN'), isFalse);
    expect((byName('Difmark')['regions'] as List).contains('CN'), isFalse);
    // 中区须有 A 档官方渠道
    final cnA = channels.where((c) =>
        (c['regions'] as List).contains('CN') && c['tier'] == 'A').length;
    expect(cnA, greaterThanOrEqualTo(2));
  });

  test('regionDenominations currency matches region', () {
    const currency = {
      'US': [r'$', 'USD'], 'CA': ['CAD', r'$'], 'GB': ['£'], 'CN': ['¥'],
      'JP': ['¥'], 'HK': ['HK\$'], 'AU': ['A\$'], 'TR': ['TL', 'TRY'],
      'SA': ['SAR'], 'PL': ['PLN'], 'SE': ['SEK'], 'IN': ['₹'],
      'ID': ['IDR'], 'TW': ['NT\$'],
      'DE': ['€'], 'FR': ['€'], 'NL': ['€'], 'ES': ['€'], 'IT': ['€'],
    };
    for (final c in channels) {
      final rd = (c['regionDenominations'] as Map?) ?? {};
      rd.forEach((region, denom) {
        expect((c['regions'] as List).contains(region), isTrue,
            reason: '${c['name']} denom for non-region $region');
        final tokens = currency[region];
        if (tokens != null && !(denom as String).contains('以站内为准')) {
          expect(tokens.any(denom.contains), isTrue,
              reason: '${c['name']} $region denom "$denom" currency mismatch');
        }
      });
    }
  });

  test('urls clean: no referral params, no article/review domains', () {
    const banned = ['trustpilot', 'uptogo', 'baliman', 'canaltech', 'liezhe',
      'aisubdeal', 'freepoints', 'boxdepandora'];
    for (final c in channels) {
      final url = (c['url'] as String?) ?? '';
      for (final b in banned) {
        expect(url.contains(b), isFalse, reason: '${c['name']} url $url');
      }
      expect(RegExp(r'[?&/](ref=|utm_|aff|invite|partner=|tag=)').hasMatch(url),
          isFalse, reason: '${c['name']} referral param in $url');
    }
  });

  test('no seller claims GLOBAL without multi-region evidence entries', () {
    final global = channels
        .where((c) => (c['regions'] as List).contains('GLOBAL'))
        .map((c) => c['name'])
        .toList();
    // 仅真跨区平台: Eneba / Kinguin
    expect(global.length, lessThanOrEqualTo(2), reason: 'GLOBAL: $global');
  });
}
