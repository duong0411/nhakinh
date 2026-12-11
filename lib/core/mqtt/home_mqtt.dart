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
  int door = 0;
  String mode = 'MANUAL';

  bool darkLightOn = true;
  int gasThreshold = 512;
  int co2Threshold = 512;
  int soilThreshold = 600;
  int doorHoldSec = 5;

  bool get doorOpen => door > 10;
}

class HomeMqtt extends ChangeNotifier {
  MqttServerClient? _client;
  final vitals = HomeVitals();
  bool get connected =>
      _client?.connectionStatus?.state == MqttConnectionState.connected;

  Future<void> connect() async {
    if (connected) return;
    final id = 'nhakinh_home_${Random().nextInt(1 << 30)}';
    final client = MqttServerClient.withPort(AppConfig.mqttWss, id, 443);
    client.useWebSocket = true;
    client.secure = false;
    client.websocketProtocols = MqttClientConstants.protocolsSingleDefault;
    client.logging(on: false);
    client.keepAlivePeriod = 30;
    client.autoReconnect = true;
    client.connectionMessage =
        MqttConnectMessage().withClientIdentifier(id).startClean();
    await client.connect().timeout(const Duration(seconds: 12));
    if (client.connectionStatus?.state != MqttConnectionState.connected) {
      throw Exception('MQTT connect failed');
    }
    _client = client;
    client.updates?.listen(_onMsg);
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
      client.subscribe(topic, MqttQos.atMostOnce);
    }
    await _pub(AppConfig.cmndRulesGet, 'GET');
  }

  Future<void> reconnect() async {
    disconnect();
    await connect();
  }

  void _onMsg(List<MqttReceivedMessage<MqttMessage>>? events) {
    if (events == null) return;
    for (final e in events) {
      final rec = e.payload as MqttPublishMessage;
      final payload =
          MqttPublishPayload.bytesToStringAsString(rec.payload.message);
      _apply(e.topic, payload);
    }
    notifyListeners();
  }

  bool _isOn(dynamic v) {
    final s = '$v'.toUpperCase();
    return s == 'ON' || s == 'OPEN' || s == '1' || s == 'DRY' || s == 'DARK';
  }

  void _apply(String topic, String payload) {
    try {
      if (topic.contains('_vitals/')) {
        final j = jsonDecode(payload) as Map<String, dynamic>;
        vitals.temp = (j['temp'] as num?)?.toDouble() ?? vitals.temp;
        vitals.humi = (j['humi'] as num?)?.toDouble() ?? vitals.humi;
        vitals.gas = (j['gas'] as num?)?.toInt() ?? vitals.gas;
        vitals.gasAlert = (j['gasAlert'] ?? 0) == 1;
        vitals.co2 = (j['co2'] as num?)?.toInt() ?? vitals.co2;
        vitals.co2Alert = (j['co2Alert'] ?? 0) == 1;
        vitals.soil = (j['soil'] as num?)?.toInt() ?? vitals.soil;
        vitals.soilDry = (j['soilDry'] ?? 0) == 1;
        vitals.flame = (j['flame'] ?? 0) == 1;
        vitals.dark = (j['dark'] ?? 0) == 1;
        vitals.lightOn = '${j['light']}' == 'ON';
        vitals.fanOn = '${j['fan']}' == 'ON';
        vitals.pumpOn = '${j['pump']}' == 'ON';
        vitals.buzzerLivingOn = '${j['buzzerLiving']}' == 'ON';
        vitals.buzzerBedroomOn = '${j['buzzerBedroom']}' == 'ON';
        vitals.door = (j['door'] as num?)?.toInt() ?? vitals.door;
        vitals.mode = '${j['mode'] ?? vitals.mode}';
        unawaited(
          GasAlert.instance.handleSafety(
            flame: vitals.flame,
            gasAlert: vitals.gasAlert,
            gas: vitals.gas,
            co2Alert: vitals.co2Alert,
            co2: vitals.co2,
          ),
        );
      } else if (topic.contains('_rules/')) {
        final j = jsonDecode(payload) as Map<String, dynamic>;
        if (j.containsKey('ack') &&
            !j.containsKey('gasThreshold') &&
            !j.containsKey('co2Threshold') &&
            !j.containsKey('soilThreshold')) {
          return;
        }
        vitals.mode = '${j['mode'] ?? vitals.mode}';
        vitals.darkLightOn = (j['darkLightOn'] ?? 1) == 1;
        vitals.gasThreshold =
            (j['gasThreshold'] as num?)?.toInt() ?? vitals.gasThreshold;
        vitals.co2Threshold =
            (j['co2Threshold'] as num?)?.toInt() ?? vitals.co2Threshold;
        vitals.soilThreshold =
            (j['soilThreshold'] as num?)?.toInt() ?? vitals.soilThreshold;
        vitals.doorHoldSec =
            (j['doorHoldSec'] as num?)?.toInt() ?? vitals.doorHoldSec;
      } else if (topic.contains('_mode/')) {
        final j = jsonDecode(payload) as Map<String, dynamic>;
        vitals.mode = '${j['value'] ?? vitals.mode}';
      } else if (topic.contains('_led1/')) {
        final j = jsonDecode(payload) as Map<String, dynamic>;
        vitals.fanOn = _isOn(j['value']);
      } else if (topic.contains('_fan_livingroom/')) {
        final j = jsonDecode(payload) as Map<String, dynamic>;
        vitals.lightOn = _isOn(j['value']);
      } else if (topic.contains('_pump_garden/')) {
        final j = jsonDecode(payload) as Map<String, dynamic>;
        vitals.pumpOn = _isOn(j['value']);
      } else if (topic.contains('_buzzer_livingroom/')) {
        final j = jsonDecode(payload) as Map<String, dynamic>;
        vitals.buzzerLivingOn = _isOn(j['value']);
      } else if (topic.contains('_buzzer_bedroom/')) {
        final j = jsonDecode(payload) as Map<String, dynamic>;
        vitals.buzzerBedroomOn = _isOn(j['value']);
      } else if (topic.contains('_door_')) {
        final j = jsonDecode(payload) as Map<String, dynamic>;
        final v = j['value'];
        if (v is num) {
          vitals.door = v.toInt();
        } else if (v != null) {
          final s = '$v'.toUpperCase();
          if (s == 'ON' || s == 'OPEN') {
            vitals.door = 90;
          } else if (s == 'OFF' || s == 'CLOSE') {
            vitals.door = 0;
          } else {
            vitals.door = int.tryParse('$v') ?? vitals.door;
          }
        }
      } else if (topic.contains('_gas_')) {
        final j = jsonDecode(payload) as Map<String, dynamic>;
        vitals.gasAlert = _isOn(j['value']);
      } else if (topic.contains('_co2_')) {
        final j = jsonDecode(payload) as Map<String, dynamic>;
        vitals.co2Alert = _isOn(j['value']);
      } else if (topic.contains('_flame_')) {
        final j = jsonDecode(payload) as Map<String, dynamic>;
        vitals.flame = _isOn(j['value']);
      } else if (topic.contains('_soil_')) {
        final j = jsonDecode(payload) as Map<String, dynamic>;
        vitals.soilDry = '${j['value']}'.toUpperCase() == 'DRY';
      } else if (topic.contains('_ldr_')) {
        final j = jsonDecode(payload) as Map<String, dynamic>;
        vitals.dark = '${j['value']}'.toUpperCase() == 'DARK';
      } else if (topic.contains('_temp_')) {
        final j = jsonDecode(payload) as Map<String, dynamic>;
        vitals.temp = (j['value'] as num?)?.toDouble() ?? vitals.temp;
      } else if (topic.contains('_humi_')) {
        final j = jsonDecode(payload) as Map<String, dynamic>;
        vitals.humi = (j['value'] as num?)?.toDouble() ?? vitals.humi;
      }
    } catch (e) {
      if (kDebugMode) debugPrint('MQTT parse $topic: $e');
    }
  }

  Future<void> _pub(String topic, String payload) async {
    await connect();
    final b = MqttClientPayloadBuilder()..addUTF8String(payload);
    _client!.publishMessage(topic, MqttQos.atLeastOnce, b.payload!);
  }

  Future<void> _forceManual() async {
    if (vitals.mode == 'AUTO') {
      vitals.mode = 'MANUAL';
      await _pub(AppConfig.cmndMode, 'MANUAL');
    }
  }

  Future<void> setMode(bool auto) async {
    vitals.mode = auto ? 'AUTO' : 'MANUAL';
    notifyListeners();
    await _pub(AppConfig.cmndMode, auto ? 'AUTO' : 'MANUAL');
  }

  Future<void> setFan(bool on) async {
    await _forceManual();
    vitals.fanOn = on;
    notifyListeners();
    await _pub(AppConfig.cmndFan, on ? 'ON' : 'OFF');
  }

  Future<void> setLight(bool on) async {
    await _forceManual();
    vitals.lightOn = on;
    notifyListeners();
    await _pub(AppConfig.cmndLight, on ? 'ON' : 'OFF');
  }

  Future<void> setPump(bool on) async {
    await _forceManual();
    vitals.pumpOn = on;
    notifyListeners();
    await _pub(AppConfig.cmndPump, on ? 'ON' : 'OFF');
  }

  Future<void> setBuzzerLiving(bool on) async {
    await _forceManual();
    vitals.buzzerLivingOn = on;
    notifyListeners();
    await _pub(AppConfig.cmndBuzzerLiving, on ? 'ON' : 'OFF');
  }

  Future<void> setBuzzerBedroom(bool on) async {
    await _forceManual();
    vitals.buzzerBedroomOn = on;
    notifyListeners();
    await _pub(AppConfig.cmndBuzzerBedroom, on ? 'ON' : 'OFF');
  }

  Future<void> openDoor() async {
    vitals.door = 90;
    notifyListeners();
    await _pub(AppConfig.doorTopic, 'OPEN');
  }

  Future<void> closeDoor() async {
    vitals.door = 0;
    notifyListeners();
    await _pub(AppConfig.doorTopic, 'CLOSE');
  }

  Future<void> saveRules({
    required bool darkLightOn,
    required int gasThreshold,
    required int co2Threshold,
    required int soilThreshold,
    required int doorHoldSec,
  }) async {
    vitals.darkLightOn = darkLightOn;
    vitals.gasThreshold = gasThreshold.clamp(0, AppConfig.adcMax);
    vitals.co2Threshold = co2Threshold.clamp(0, AppConfig.adcMax);
    vitals.soilThreshold = soilThreshold.clamp(0, AppConfig.adcMax);
    vitals.doorHoldSec = doorHoldSec.clamp(1, 60);
    notifyListeners();
    // Chỉ đẩy ngưỡng khi user bấm Save — không auto-push mặc định lúc connect.
    final body = jsonEncode({
      'mode': vitals.mode,
      'darkLightOn': darkLightOn ? 1 : 0,
      'gasThreshold': vitals.gasThreshold,
      'co2Threshold': vitals.co2Threshold,
      'soilThreshold': vitals.soilThreshold,
      'doorHoldSec': vitals.doorHoldSec,
    });
    await _pub(AppConfig.cmndRules, body);
    await _pub(AppConfig.cmndRulesPower, body);
  }

  void disconnect() {
    _client?.disconnect();
    _client = null;
  }
}
