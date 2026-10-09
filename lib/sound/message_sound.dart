import 'dart:async';

import 'package:audioplayers/audioplayers.dart';

/// 新消息提示音：一条 0.9 秒的音效，走 Android 的 SoundPool（低延迟通道）。
///
/// 该不该响由调用方判（`providers/realtime_providers.dart` 的桥），这里只管响得干净：
/// - **不抢音频焦点**：audioplayers 的默认上下文是 `usageType.media` + `audioFocus.gain`，
///   那会把用户正在放的音乐掐掉；这里显式换成"即时通讯通知"档 + 不要焦点。
///   iOS 侧用 `ambient` 类别——它天然与他人音频混音，且跟随静音拨片（App 内提示音的预期）。
/// - **低延迟模式不发完成事件**（SoundPool 拿不到 duration/position），播放器得自己收摊：
///   每次取用后按时长 stop 一次，归还对象池；否则这条流永远挂在"播放中"，下次取到的是
///   一个已结束的旧流，响不起来。
/// - **连发不糊**：Agent 一次回复常连发多条，冷却窗口内只响第一声——与横幅"新事件直接
///   替换当前项、不排队"是同一节奏。
class MessageSound {
  MessageSound({
    this.assetPath = 'music/sound-messages-odnoklassniki.mp3',
    this.soundDuration = const Duration(milliseconds: 900),
    this.cooldown = const Duration(milliseconds: 1000),
  });

  /// 相对 `assets/` 的音源路径（pubspec 里声明的是 `assets/music/`）。
  final String assetPath;
  final Duration soundDuration;
  final Duration cooldown;

  /// 对象池的创建任务：首次播放时才建（建池会读资产并落临时文件，启动期不必抢这一手），
  /// 之后所有播放复用同一份已载好的 SoundPool 声音。
  Future<AudioPool>? _pool;

  DateTime? _lastPlayedAt;

  /// 响一声；落在冷却窗口里则什么都不做。
  Future<void> play() async {
    final now = DateTime.now();
    final last = _lastPlayedAt;
    if (last != null && now.difference(last) < cooldown) {
      return;
    }
    _lastPlayedAt = now;

    final pool = await (_pool ??= _create());
    final stop = await pool.start();
    Timer(soundDuration, stop);
  }

  Future<AudioPool> _create() => AudioPool.create(
    source: AssetSource(assetPath),
    minPlayers: 1,
    maxPlayers: 2,
    playerMode: PlayerMode.lowLatency,
    audioContext: AudioContext(
      android: const AudioContextAndroid(
        contentType: AndroidContentType.sonification,
        usageType: AndroidUsageType.notificationCommunicationInstant,
        audioFocus: AndroidAudioFocus.none,
      ),
      iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),
    ),
  );

  Future<void> dispose() async {
    final pending = _pool;
    _pool = null;
    if (pending == null) {
      return;
    }
    await (await pending).dispose();
  }
}
