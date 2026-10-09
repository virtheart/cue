import 'package:flutter_test/flutter_test.dart';

import 'package:palink/utils/format.dart';

// `formatTokens` 的口径是页面与测试共用的同一份规则（见 lib/utils/format.dart 的注释）：
// 10 万起缩写、一位小数、进位、`.0` 收尾、非正数一律 0。
void main() {
  group('formatTokens', () {
    test('非正数一律 0：没有消耗这一档，负数按坏数据当 0', () {
      expect(formatTokens(0), '0');
      expect(formatTokens(-1), '0');
      expect(formatTokens(-123456), '0');
    });

    test('十万以下原样给整数、三位一逗号', () {
      expect(formatTokens(1), '1');
      expect(formatTokens(999), '999');
      expect(formatTokens(12345), '12,345');
      expect(formatTokens(99999), '99,999');
    });

    test('十万起按 K/M/B/T 缩写，一位小数、.0 收尾', () {
      expect(formatTokens(100000), '100K');
      expect(formatTokens(345600), '345.6K');
      expect(formatTokens(812000), '812K');
      expect(formatTokens(1234567), '1.2M');
      expect(formatTokens(15400000000), '15.4B');
    });

    test('进位：999,999 升一档显示 1M，不出现 1000K', () {
      expect(formatTokens(999999), '1M');
      expect(formatTokens(999999999), '1B');
    });

    test('T 是最后一档，再大也照实给数（T 之上没有字头可用）', () {
      expect(formatTokens(1000000000000), '1T');
      expect(formatTokens(2000000000000000), '2000T');
    });
  });
}
