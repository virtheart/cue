import 'package:flutter_test/flutter_test.dart';

import 'package:palink/l10n/app_localizations_en.dart';
import 'package:palink/l10n/app_localizations_zh.dart';
import 'package:palink/network/http.dart';
import 'package:palink/utils/labels.dart';

void main() {
  test('本地失败按当前语言取句子', () {
    const failure = Failure.local(FailureKind.offline);

    expect(describeFailure(failure, AppLocalizationsZh()), '设备当前无网络，请检查网络连接');
    expect(
      describeFailure(failure, AppLocalizationsEn()),
      'No network connection. Check your network and try again.',
    );
  });

  test('后端失败优先用 Result.msg，空了才兜底', () {
    expect(
      describeFailure(Failure.backend(400, '用户名或密码错误'), AppLocalizationsEn()),
      '用户名或密码错误',
    );
    expect(
      describeFailure(Failure.backend(500, ''), AppLocalizationsEn()),
      'Server error. Please try again later.',
    );
  });
}
