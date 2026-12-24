import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

import '../alerts/gas_alert.dart';
import '../config.dart';

class HomeVitals {
  double temp = 0;
  double humi = 0;
  int gas = 0;
  bool gasAlert = false;
  int co2 = 0;
  bool co2Alert = false;
  int soil = 0;
  bool soilDry = false;
  bool flame = false;
  bool dark = false;
  bool fanOn = false;
  bool lightOn = false;
  bool pumpOn = false;
  bool buzzerLivingOn = false;
  bool buzzerBedroomOn = false;

  /// Cảm biến gas và CO2 cần khoảng 1 phút làm nóng sau khi cấp điện.
  bool airReady = true;
  int door = 0;
  String mode = 'MANUAL';

  bool darkLightOn = true;
  int gasThreshold = 512;
  int co2Threshold = 512;
  int soilThreshold = 600;
  int doorHoldSec = 5;

  /// Đã nhận ngưỡng thật từ thiết bị, các giá trị trên không còn là mặc định.
  bool rulesLoaded = false;
  DateTime? received;

  bool get isAuto => mode == 'AUTO';
  bool get doorOpen => door > 10;

  /// DHT11 không đo được thì firmware gửi 0.
  bool get hasClimate => humi > 0;

  /// Firmware gửi số liệu mỗi 5 giây.
  bool get fresh =>
      received != null && DateTime.now().difference(received!).inSeconds < 20;
}

class HomeMqtt extends ChangeNotifier {
  MqttServerClient? _client;
  Timer? _expiry;
  String _chip = '';
  HomeVitals vitals = HomeVitals();

  bool get connected =>
      _client?.connectionStatus?.state == MqttConnectionState.connected;

  /// Đang nối máy chủ với đúng mã nhà kính hiện tại.
  bool get linked => connected && _chip == AppConfig.chipId;

  /// Thiết bị đang thật sự gửi số liệu, không chỉ là vào được máy chủ.
  bool get ready => linked && vitals.fresh;

  Future<void> connect() async {
    disconnect();
    _chip = AppConfig.chipId;
    final id = 'nhakinh_home_${Random().nextInt(1 << 30)}';
    final c = MqttServerClient.withPort(AppConfig.mqttWss, id, 443);
    _client = c;
    c.useWebSocket = true;
    c.websocketProtocols = MqttClientConstants.protocolsSingleDefault;
    c.logging(on: false);
    c.keepAlivePeriod = 30;
    c.autoReconnect = true;
    c.connectionMessage = MqttConnectMessage()
        .withClientIdentifier(id)
        .startClean();
    void offline() {
      if (_client != c) return;
      vitals.received = null;
      notifyListeners();
    }

    c.onDisconnected = offline;
    c.onAutoReconnect = offline;
    c.onAutoReconnected = () {
      if (_client == c) requestRules();
    };
    try {
      await c.connect().timeout(const Duration(seconds: 12));
      if (c != _client) {
        c.disconnect();
        return;
      }
      if (!connected) throw StateError('Offline');
      c.updates?.listen((events) {
        if (c != _client) return;
        for (final e in events) {
          final msg = e.payload as MqttPublishMessage;
          if (msg.header?.retain == true) continue;
          final text = MqttPublishPayload.bytesToStringAsString(
            msg.payload.message,
          );
          if (e.topic == AppConfig.teleOnline) {
            if (text == 'offline') offline();
            continue;
          }
          try {
            apply(e.topic, jsonDecode(text) as Map<String, dynamic>);
          } on FormatException {
            continue;
          } on TypeError {
            continue;
          }
        }
        // Thiết bị im lặng quá lâu thì màn hình phải chuyển sang mất kết nối.
        _expiry?.cancel();
        _expiry = Timer(const Duration(seconds: 21), notifyListeners);
        notifyListeners();
      });
      for (final topic in [
        AppConfig.teleVitals,
        AppConfig.teleMode,
        AppConfig.teleRules,
        AppConfig.teleFan,
        AppConfig.teleLight,
        AppConfig.telePump,
        AppConfig.teleBuzzerLiving,
        AppConfig.teleBuzzerBedroom,
        AppConfig.teleDoor,
        AppConfig.teleGas,
        AppConfig.teleCo2,
        AppConfig.teleFlame,
        AppConfig.teleSoil,
        AppConfig.teleLdr,
        AppConfig.teleTemp,
        AppConfig.teleHumi,
        AppConfig.teleOnline,
      ]) {
        c.subscribe(topic, MqttQos.atMostOnce);
      }
      requestRules();
    } catch (_) {
      if (c == _client) disconnect();
      rethrow;
    }
  }

  @visibleForTesting
  void apply(String topic, Map<String, dynamic> j) {
    final v = vitals;
    final value = j['value'];
    final on = '$value'.toUpperCase() == 'ON';
    if (topic == AppConfig.teleVitals) {
      _applyVitals(j);
    } else if (topic == AppConfig.teleRules) {
      // Bản tin {"ack":1} chỉ báo đã nhận, không kèm ngưỡng.
      if (!j.containsKey('gasThreshold')) return;
      v.mode = '${j['mode'] ?? v.mode}';
      v.darkLightOn = (j['darkLightOn'] ?? 1) == 1;
      v.gasThreshold = (j['gasThreshold'] as num?)?.toInt() ?? v.gasThreshold;
      v.co2Threshold = (j['co2Threshold'] as num?)?.toInt() ?? v.co2Threshold;
      v.soilThreshold =
          (j['soilThreshold'] as num?)?.toInt() ?? v.soilThreshold;
      v.doorHoldSec = (j['doorHoldSec'] as num?)?.toInt() ?? v.doorHoldSec;
      v.rulesLoaded = true;
    } else if (topic == AppConfig.teleMode) {
      v.mode = '${value ?? v.mode}';
    } else if (topic == AppConfig.teleFan) {
      v.fanOn = on;
    } else if (topic == AppConfig.teleLight) {
      v.lightOn = on;
    } else if (topic == AppConfig.telePump) {
      v.pumpOn = on;
    } else if (topic == AppConfig.teleBuzzerLiving) {
      v.buzzerLivingOn = on;
    } else if (topic == AppConfig.teleBuzzerBedroom) {
      v.buzzerBedroomOn = on;
    } else if (topic == AppConfig.teleDoor) {
      v.door = (value as num?)?.toInt() ?? v.door;
    } else if (topic == AppConfig.teleGas) {
      v.gasAlert = on;
    } else if (topic == AppConfig.teleCo2) {
      v.co2Alert = on;
    } else if (topic == AppConfig.teleFlame) {
      v.flame = on;
    } else if (topic == AppConfig.teleSoil) {
      v.soilDry = value == 'DRY';
    } else if (topic == AppConfig.teleLdr) {
      v.dark = value == 'DARK';
    } else if (topic == AppConfig.teleTemp) {
      v.temp = (value as num?)?.toDouble() ?? v.temp;
    } else if (topic == AppConfig.teleHumi) {
      v.humi = (value as num?)?.toDouble() ?? v.humi;
    }
  }

  void _applyVitals(Map<String, dynamic> j) {
    final v = vitals;
    v.temp = (j['temp'] as num?)?.toDouble() ?? v.temp;
    v.humi = (j['humi'] as num?)?.toDouble() ?? v.humi;
    v.gas = (j['gas'] as num?)?.toInt() ?? v.gas;
    v.gasAlert = j['gasAlert'] == 1;
    v.co2 = (j['co2'] as num?)?.toInt() ?? v.co2;
    v.co2Alert = j['co2Alert'] == 1;
    v.airReady = (j['mqReady'] ?? 1) == 1;
    v.soil = (j['soil'] as num?)?.toInt() ?? v.soil;
    v.soilDry = j['soilDry'] == 1;
    v.flame = j['flame'] == 1;
    v.dark = j['dark'] == 1;
    v.lightOn = j['light'] == 'ON';
    v.fanOn = j['fan'] == 'ON';
    v.pumpOn = j['pump'] == 'ON';
    v.buzzerLivingOn = j['buzzerLiving'] == 'ON';
    v.buzzerBedroomOn = j['buzzerBedroom'] == 'ON';
    v.door = (j['door'] as num?)?.toInt() ?? v.door;
    v.mode = '${j['mode'] ?? v.mode}';
    v.received = DateTime.now();
    unawaited(
      GasAlert.instance.handleSafety(
        flame: v.flame,
        gasAlert: v.gasAlert,
        co2Alert: v.co2Alert,
      ),
    );
  }

  /// Chỉ gửi khi thiết bị đang trả lời. Trạng thái trên màn hình đổi theo
  /// báo cáo của thiết bị, không đoán trước.
  bool send(String topic, String payload) {
    if (!ready) return false;
    _publish(topic, payload);
    return true;
  }

  void _publish(String topic, String payload) {
    final b = MqttClientPayloadBuilder()..addUTF8String(payload);
    _client!.publishMessage(topic, MqttQos.atLeastOnce, b.payload!);
  }

  void requestRules() {
    if (linked) {
      _publish(AppConfig.cmndRulesGet, 'GET');
    }
  }

  bool saveRules({
    required bool darkLightOn,
    required int gasThreshold,
    required int co2Threshold,
    required int soilThreshold,
    required int doorHoldSec,
  }) => send(
    AppConfig.cmndRules,
    jsonEncode({
      'darkLightOn': darkLightOn ? 1 : 0,
      'gasThreshold': gasThreshold.clamp(0, AppConfig.adcMax),
      'co2Threshold': co2Threshold.clamp(0, AppConfig.adcMax),
      'soilThreshold': soilThreshold.clamp(0, AppConfig.adcMax),
      'doorHoldSec': doorHoldSec.clamp(1, 60),
    }),
  );

  void disconnect() {
    final old = _client;
    _client = null;
    _expiry?.cancel();
    vitals = HomeVitals();
    old?.disconnect();
  }

  @override
  void dispose() {
    disconnect();
    super.dispose();
  }
}
