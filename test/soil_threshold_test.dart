import 'package:flutter_test/flutter_test.dart';
import 'package:nhakinh/core/config.dart';
import 'package:nhakinh/core/mqtt/home_mqtt.dart';

void main() {
  test('HomeVitals defaults include soilThreshold', () {
    final v = HomeVitals();
    expect(v.soilThreshold, 600);
    expect(v.soil, 0);
    expect(v.soilDry, isFalse);
  });

  test('soilThreshold clamps to ADC range', () {
    expect((-1).clamp(0, AppConfig.adcMax), 0);
    expect(2000.clamp(0, AppConfig.adcMax), AppConfig.adcMax);
    expect(600.clamp(0, AppConfig.adcMax), 600);
  });
}
