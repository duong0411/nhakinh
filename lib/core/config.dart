import 'package:shared_preferences/shared_preferences.dart';

import 'push/fcm_service.dart';

class AppConfig {
  /// Gửi kèm yêu cầu để log server biết app nào gọi. Khớp version trong pubspec.
  static const String appVersion = '1.0.10';

  /// Auth API (Cloudflare) — đăng ký / đăng nhập / quên mật khẩu
  static const String apiBase = String.fromEnvironment(
    'API_BASE',
    defaultValue: 'https://duynguyen.io.vn',
  );

  static const String pushApiBase = String.fromEnvironment(
    'PUSH_API_BASE',
    defaultValue: 'https://duynguyen.io.vn',
  );

  static const String mqttWss = String.fromEnvironment(
    'MQTT_WSS',
    defaultValue: 'wss://mqtt.duynguyen.io.vn/mqtt',
  );

  static const String _prefsChipId = 'chip_id';

  /// Khớp `#define CHIP_ID "nhakinh"` trong firmware/NhaKinh_ESP32
  static const String defaultChipId = String.fromEnvironment(
    'CHIP_ID',
    defaultValue: 'nhakinh',
  );

  static String _chipId = defaultChipId;

  static String get chipId => _chipId;

  static Future<void> loadChipId() async {
    final p = await SharedPreferences.getInstance();
    final saved = p.getString(_prefsChipId)?.trim();
    _chipId = (saved != null && saved.isNotEmpty) ? saved : defaultChipId;
  }

  static Future<void> setChipId(String id) async {
    final cleaned = id.trim();
    if (cleaned.isEmpty) {
      throw ArgumentError('Chip ID không được để trống');
    }
    _chipId = cleaned;
    final p = await SharedPreferences.getInstance();
    await p.setString(_prefsChipId, cleaned);
    if (FcmService.isSupportedPlatform) {
      await FcmService.instance.syncRegistration();
    }
  }

  // Topic khớp NhaKinh_ESP32.ino (prefix = Chip ID)
  static String get doorTopic => 'cmnd/${chipId}_door_livingroom1/POWER';
  static String get faceTopic => 'cmnd/${chipId}_face_livingroom/POWER';
  static String get cmndMode => 'cmnd/${chipId}_mode/POWER';
  static String get cmndRules => 'cmnd/${chipId}_rules/SET';
  static String get cmndRulesPower => 'cmnd/${chipId}_rules/POWER';
  static String get cmndRulesGet => 'cmnd/${chipId}_rules/GET';

  /// Relay1 quạt hút — tên topic giữ `led1` như firmware
  static String get cmndFan => 'cmnd/${chipId}_led1/POWER';

  /// Relay2 đèn — tên topic giữ `fan_livingroom` như firmware
  static String get cmndLight => 'cmnd/${chipId}_fan_livingroom/POWER';
  static String get cmndPump => 'cmnd/${chipId}_pump_garden/POWER';
  static String get cmndBuzzerLiving => 'cmnd/${chipId}_buzzer_livingroom/POWER';
  static String get cmndBuzzerBedroom => 'cmnd/${chipId}_buzzer_bedroom/POWER';

  static String get teleVitals => 'tele/${chipId}_vitals/status';
  static String get teleMode => 'tele/${chipId}_mode/status';
  static String get teleRules => 'tele/${chipId}_rules/status';
  static String get teleFan => 'tele/${chipId}_led1/status';
  static String get teleLight => 'tele/${chipId}_fan_livingroom/status';
  static String get telePump => 'tele/${chipId}_pump_garden/status';
  static String get teleBuzzerLiving => 'tele/${chipId}_buzzer_livingroom/status';
  static String get teleBuzzerBedroom => 'tele/${chipId}_buzzer_bedroom/status';
  static String get teleDoor => 'tele/${chipId}_door_livingroom1/status';
  static String get teleGas => 'tele/${chipId}_gas_livingroom/status';
  static String get teleCo2 => 'tele/${chipId}_co2_bedroom/status';
  static String get teleFlame => 'tele/${chipId}_flame_livingroom/status';
  static String get teleSoil => 'tele/${chipId}_soil_garden/status';
  static String get teleLdr => 'tele/${chipId}_ldr_livingroom/status';
  static String get teleTemp => 'tele/${chipId}_temp_livingroom/status';
  static String get teleHumi => 'tele/${chipId}_humi_living_room/status';
  static String get teleOnline => 'tele/$chipId/status';

  static const int adcMax = 1023;
}
