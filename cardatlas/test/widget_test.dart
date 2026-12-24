import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('data.json structure', () {
    final j = jsonDecode(File('assets/data.json').readAsStringSync()) as Map;
    expect((j['channels'] as List).length, greaterThan(100));
    expect((j['regions'] as List).length, greaterThan(30));
    expect(j['date'], '2026-12-24');
  });
}
