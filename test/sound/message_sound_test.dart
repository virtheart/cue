import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:palink/sound/message_sound.dart';

// 音源这一层的"配置有没有落地"：这类错是静默失效——代码照样编译、界面照样跑，
// 直到耳朵该被叫的那一天才发现包里根本没有这个文件。

void main() {
  test('提示音音源在盘上、且它所在目录已在 pubspec 声明', () {
    final sound = MessageSound();
    final directory = sound.assetPath.split('/').first;

    expect(
      File('assets/${sound.assetPath}').existsSync(),
      isTrue,
      reason: 'assets/${sound.assetPath} 不在了：代码里的音源路径与文件对不上',
    );
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('- assets/$directory/'),
      reason: 'pubspec 没声明 assets/$directory/：打包里没有这个音源，运行时才炸',
    );
  });
}
