import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import '../config.dart';

/// Đã gửi lệnh nhưng bộ điều khiển không báo cửa mở.
class DoorNoResponseException implements Exception {}

/// Bộ điều khiển báo góc cửa `{"value":90}` sau khi mở, 0 khi đóng.
bool isDoorOpenReport(String payload) {
  try {
    final j = jsonDecode(payload);
    return j is Map && j['value'] is num && (j['value'] as num) > 10;
  } on FormatException {
    return false;
  }
}

class DoorMqtt {
  MqttServerClient? _client;
  Future<void>? _connecting;
  Completer<void>? _opened;
  bool _closed = false;

  bool get connected =>
      _client?.connectionStatus?.state == MqttConnectionState.connected;

  /// Gọi nhiều lần cùng lúc vẫn chỉ tạo một kết nối.
  Future<void> connect() {
    if (connected) return Future.value();
    return _connecting ??= _connect().whenComplete(() => _connecting = null);
  }

  Future<void> _connect() async {
    _client?.disconnect();
    _client = null;
    final id = 'nhakinh_${Random().nextInt(1 << 30)}';
    final client = MqttServerClient.withPort(AppConfig.mqttWss, id, 443);
    client.useWebSocket = true;
    client.secure = false;
    client.websocketProtocols = MqttClientConstants.protocolsSingleDefault;
    client.logging(on: false);
    client.keepAlivePeriod = 30;
    client.autoReconnect = true;
    client.connectionMessage = MqttConnectMessage()
        .withClientIdentifier(id)
        .startClean()
        .withWillQos(MqttQos.atMostOnce);

    await client.connect().timeout(const Duration(seconds: 12));
    if (client.connectionStatus?.state != MqttConnectionState.connected) {
      throw Exception('MQTT connect failed');
    }
    if (_closed) {
      client.disconnect();
      return;
    }
    _client = client;
    client.updates?.listen((events) {
      for (final e in events) {
        final msg = e.payload as MqttPublishMessage;
        // Tin retain là trạng thái cũ, không phải phản hồi cho lệnh vừa gửi.
        if (e.topic != AppConfig.teleDoor || msg.header?.retain == true) {
          continue;
        }
        final text = MqttPublishPayload.bytesToStringAsString(
          msg.payload.message,
        );
        final opened = _opened;
        if (opened != null && !opened.isCompleted && isDoorOpenReport(text)) {
          opened.complete();
        }
      }
    });
    client.subscribe(AppConfig.teleDoor, MqttQos.atLeastOnce);
  }

  /// Gửi lệnh mở cửa và chờ bộ điều khiển báo cửa đã mở.
  Future<void> openDoor({
    required String name,
    Duration timeout = const Duration(seconds: 7),
  }) async {
    await connect();
    final c = _client;
    if (c == null) throw StateError('Offline');
    final opened = _opened = Completer<void>();
    final facePayload = MqttClientPayloadBuilder()
      ..addUTF8String(jsonEncode({'name': name, 'action': 'OPEN'}));
    c.publishMessage(
      AppConfig.faceTopic,
      MqttQos.atLeastOnce,
      facePayload.payload!,
    );
    final doorPayload = MqttClientPayloadBuilder()..addUTF8String('ON');
    c.publishMessage(
      AppConfig.doorTopic,
      MqttQos.atLeastOnce,
      doorPayload.payload!,
    );
    await opened.future.timeout(
      timeout,
      onTimeout: () => throw DoorNoResponseException(),
    );
  }

  void disconnect() {
    _closed = true;
    _client?.disconnect();
    _client = null;
  }
}
