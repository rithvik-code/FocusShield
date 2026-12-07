import 'package:flutter_test/flutter_test.dart';
import 'package:focusshield/data/db.dart';
import 'package:focusshield/data/models.dart';
import 'package:focusshield/services/hosts_matcher.dart';

void main() {
  late HostsMatcher matcher;

  setUp(() {
    // Constructing the matcher does not touch sqflite; only load() does.
    matcher = HostsMatcher(db: AppDatabase.instance)
      ..setBlockedHosts(['doubleclick.net', '*.ads.example', 'Tracker.IO']);
  });

  test('blocks exact host and subdomains, case-insensitively', () {
    expect(matcher.shouldBlock('doubleclick.net'), isTrue);
    expect(matcher.shouldBlock('cdn.doubleclick.net'), isTrue);
    expect(matcher.shouldBlock('DOUBLECLICK.NET'), isTrue);
    expect(matcher.shouldBlock('tracker.io'), isTrue);
  });

  test('does not block lookalike domains', () {
    expect(matcher.shouldBlock('notdoubleclick.net'), isFalse);
    expect(matcher.shouldBlock('example.com'), isFalse);
  });

  test('wildcard pattern matches the apex and its subdomains', () {
    expect(matcher.shouldBlock('ads.example'), isTrue);
    expect(matcher.shouldBlock('img.ads.example'), isTrue);
    expect(matcher.shouldBlock('cdn.ads.example'), isTrue);
    expect(matcher.shouldBlock('other.example'), isFalse);
  });

  test('tolerates trailing dot and surrounding whitespace', () {
    expect(matcher.shouldBlock('  doubleclick.net. '), isTrue);
  });

  test('allow rule overrides the base list', () {
    matcher.setRules([
      CustomRule(host: 'cdn.doubleclick.net', allow: true, createdAt: DateTime(2026)),
    ]);
    expect(matcher.shouldBlock('cdn.doubleclick.net'), isFalse);
    expect(matcher.shouldBlock('doubleclick.net'), isTrue);
  });

  test('custom block rule applies to hosts outside the base list', () {
    matcher.setRules([
      CustomRule(host: 'distraction.test', allow: false, createdAt: DateTime(2026)),
    ]);
    expect(matcher.shouldBlock('distraction.test'), isTrue);
    expect(matcher.shouldBlock('sub.distraction.test'), isTrue);
  });

  test('empty host is never blocked', () {
    expect(matcher.shouldBlock('   '), isFalse);
  });
}
