import 'package:flutter_test/flutter_test.dart';

import 'package:palink/config/env.dart';

/// `apiBaseUrl` 的选键口径：release 走 `API_BASE_URL_RELEASE`，其余走 `API_BASE_URL`，
/// 缺键照样抛（与其余键同一口径）。抽成 [Env.apiBaseUrlFrom] 就是为了这几条能在单测里钉住——
/// `kReleaseMode` 是编译期常量，不抽出来 release 那半永远测不到。
void main() {
  test('debug/profile 档取 API_BASE_URL', () {
    final values = {
      'API_BASE_URL': 'http://192.168.31.181:9999',
      'API_BASE_URL_RELEASE': 'https://cue.virtheart.com',
    };

    expect(
      Env.apiBaseUrlFrom(values, release: false),
      'http://192.168.31.181:9999',
    );
  });

  test('release 档取 API_BASE_URL_RELEASE', () {
    final values = {
      'API_BASE_URL': 'http://192.168.31.181:9999',
      'API_BASE_URL_RELEASE': 'https://cue.virtheart.com',
    };

    expect(
      Env.apiBaseUrlFrom(values, release: true),
      'https://cue.virtheart.com',
    );
  });

  test('release 缺键抛 StateError 而不是悄悄退回本地地址', () {
    final values = {'API_BASE_URL': 'http://192.168.31.181:9999'};

    expect(
      () => Env.apiBaseUrlFrom(values, release: true),
      throwsStateError,
    );
  });

  test('空串按缺键处理', () {
    final values = {'API_BASE_URL': '', 'API_BASE_URL_RELEASE': ''};

    expect(() => Env.apiBaseUrlFrom(values, release: false), throwsStateError);
    expect(() => Env.apiBaseUrlFrom(values, release: true), throwsStateError);
  });
}