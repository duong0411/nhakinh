import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../config.dart';

/// Cảnh báo gas trên điện thoại (thông báo hệ thống + rung + âm báo).
class GasAlert {
  GasAlert._();
  static final GasAlert instance = GasAlert._();

  static const _channelId = 'nhakinh_alert';
  static const _channelName = 'Cảnh báo nhà kính';
  static const _notifId = 91001;
  static const _cooldown = Duration(seconds: 45);

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);

  /// Init nhẹ — **không** xin quyền trên iOS (tránh treo splash / dialog).
  Future<void> init() async {
    if (_ready) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    // iOS: tắt request* khi initialize — xin sau bằng requestPermission().
    const ios = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    await _plugin.initialize(
      settings: const InitializationSettings(android: android, iOS: ios),
    );
    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: 'Báo khi phát hiện lửa, gas hoặc CO2',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
      ),
    );
    _ready = true;
  }

  Future<void> requestPermission() async {
    try {
      await init();
      await _plugin
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.requestNotificationsPermission();
      await _plugin
          .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    } catch (e) {
      if (kDebugMode) debugPrint('GasAlert permission: $e');
    }
  }

  String? _episodeKey;

  /// FCM data-only vẫn gọi đường gas cũ.
  Future<void> handleVitals({
    required bool gasAlert,
  }) {
    return handleSafety(
      flame: false,
      gasAlert: gasAlert,
      co2Alert: false,
    );
  }

  /// Lửa ưu tiên cao nhất, rồi gas, rồi CO2. Một nhịp báo cho mỗi tổ hợp.
  Future<void> handleSafety({
    required bool flame,
    required bool gasAlert,
    required bool co2Alert,
  }) async {
    if (!flame && !gasAlert && !co2Alert) {
      _episodeKey = null;
      return;
    }
    final key = '${flame ? 1 : 0}${gasAlert ? 1 : 0}${co2Alert ? 1 : 0}';
    final now = DateTime.now();
    if (_episodeKey == key && now.difference(_lastNotify) < _cooldown) return;
    _episodeKey = key;
    _lastNotify = now;

    final chip = AppConfig.chipId;
    final String title;
    final String body;
    if (flame) {
      title = 'Cảnh báo cháy — $chip';
      body = 'Phát hiện lửa trong nhà kính. Hãy kiểm tra ngay!';
    } else if (gasAlert) {
      title = 'Cảnh báo gas — $chip';
      body = 'Phát hiện khí gas. Khóa nguồn gas và mở cửa cho thoáng.';
    } else {
      title = 'CO₂ cao — $chip';
      body = 'Nồng độ CO₂ đang cao. Hãy mở cửa cho thoáng khí.';
    }
    try {
      await SystemSound.play(SystemSoundType.alert);
      await HapticFeedback.heavyImpact();
    } catch (_) {}
    await showPush(title: title, body: body);
  }

  /// Hiện thông báo từ MQTT / FCM data-only.
  Future<void> showPush({
    required String title,
    required String body,
  }) async {
    try {
      await init();
      await _plugin.show(
        id: _notifId,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            _channelId,
            _channelName,
            channelDescription: 'Báo khi phát hiện lửa, gas hoặc CO2',
            importance: Importance.max,
            priority: Priority.high,
            category: AndroidNotificationCategory.alarm,
            playSound: true,
            enableVibration: true,
            fullScreenIntent: true,
            visibility: NotificationVisibility.public,
            ticker: 'Cảnh báo nhà kính',
          ),
          iOS: const DarwinNotificationDetails(
            presentAlert: true,
            presentBadge: true,
            presentSound: true,
            interruptionLevel: InterruptionLevel.timeSensitive,
          ),
        ),
        payload: 'nhakinh_alert',
      );
    } catch (e) {
      if (kDebugMode) {
        debugPrint('GasAlert notify failed: $e');
      }
    }
  }
}
