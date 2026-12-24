import 'dart:io';

import 'package:nhakinh/core/api/api_errors.dart';
import 'package:nhakinh/core/config.dart';
import 'package:nhakinh/core/mqtt/door_mqtt.dart';
import 'package:nhakinh/core/mqtt/home_mqtt.dart';
import 'package:nhakinh/core/providers/auth_provider.dart';
import 'package:nhakinh/core/theme/app_theme.dart';
import 'package:nhakinh/core/widgets/home_atmosphere.dart';
import 'package:nhakinh/core/widgets/house_code_sheet.dart';
import 'package:nhakinh/features/auth/login_screen.dart';
import 'package:nhakinh/features/auth/register_screen.dart';
import 'package:nhakinh/features/face/face_register_screen.dart';
import 'package:nhakinh/features/face/face_unlock_screen.dart';
import 'package:nhakinh/features/home/home_screen.dart';
import 'package:nhakinh/features/home/smart_control_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Đặt SHOTS=1 và chạy với --update-goldens để xuất ảnh màn hình.
final _shots = Platform.environment['SHOTS'] == '1';

Future<void> _loadFonts() async {
  final be = FontLoader('BeVietnamPro');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    be.addFont(rootBundle.load('assets/fonts/BeVietnamPro-$w.ttf'));
  }
  await be.load();
  final icons = FontLoader('MaterialIcons')
    ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await icons.load();
}

Widget _app(Widget home) => ChangeNotifierProvider(
  create: (_) => AuthProvider(),
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light(),
    home: home,
  ),
);

Map<String, dynamic> _report({Map<String, dynamic> extra = const {}}) => {
  'temp': 28.4,
  'humi': 71.0,
  'gas': 180,
  'gasAlert': 0,
  'co2': 240,
  'co2Alert': 0,
  'soil': 720,
  'soilDry': 1,
  'flame': 0,
  'dark': 0,
  'light': 'OFF',
  'fan': 'OFF',
  'pump': 'ON',
  'buzzerLiving': 'OFF',
  'buzzerBedroom': 'OFF',
  'door': 0,
  'mqReady': 1,
  'mode': 'MANUAL',
  ...extra,
};

HomeMqtt _mqtt({Map<String, dynamic> extra = const {}}) {
  final m = HomeMqtt()..apply(AppConfig.teleVitals, _report(extra: extra));
  addTearDown(m.dispose);
  return m;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await _loadFonts();
  });

  final screens = <String, Widget Function()>{
    'login': () => const LoginScreen(),
    'register': () => const RegisterScreen(),
    'home': () => const HomeScreen(),
    'face_register': () => const FaceRegisterScreen(),
    for (final (name, extra) in [
      ('manual', <String, dynamic>{}),
      ('auto_flame', <String, dynamic>{'mode': 'AUTO', 'flame': 1}),
    ])
      'control_$name': () {
        final m = _mqtt(extra: extra);
        final alert = GreenhouseAlert.of(m.vitals);
        return Scaffold(
          body: HomeAtmosphere(
            child: SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  if (alert != null) AlertBanner(alert: alert),
                  const SizedBox(height: 14),
                  ModeSwitch(isAuto: m.vitals.isAuto, onChanged: (_) {}),
                  const SizedBox(height: 14),
                  DevicePanel(v: m.vitals, onSend: (_, _) {}),
                  const SizedBox(height: 14),
                  VitalsPanel(v: m.vitals),
                ],
              ),
            ),
          ),
        );
      },
    'control_rules': () => Scaffold(
      body: HomeAtmosphere(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: RulesEditor(mqtt: _mqtt()),
          ),
        ),
      ),
    ),
    'control_screen': () => SmartControlScreen(mqtt: _mqtt()),
    for (final (name, extra) in [
      ('ok', <String, dynamic>{}),
      ('gas', <String, dynamic>{'gasAlert': 1}),
      ('offline', null),
    ])
      'home_card_$name': () => Scaffold(
        body: HomeAtmosphere(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              GreenhouseCard(
                vitals: extra == null ? null : _mqtt(extra: extra).vitals,
                connecting: false,
                serverReached: true,
                onTap: () {},
              ),
            ],
          ),
        ),
      ),
    'control_offline': () => Scaffold(
      body: HomeAtmosphere(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            ConnectionPanel(
              connecting: false,
              serverReached: true,
              onRetry: () {},
              onChangeHouse: () {},
            ),
          ],
        ),
      ),
    ),
    for (final s in UnlockStage.values)
      'unlock_${s.name}': () => Scaffold(
        backgroundColor: const Color(0xFF66757E),
        body: UnlockOverlay(
          stage: s,
          status: s == UnlockStage.doorFailed
              ? 'Cửa chưa phản hồi. Kiểm tra nguồn điện, WiFi của bộ điều khiển và mã nhà kính.'
              : 'Đưa khuôn mặt vào khung',
          name: 'Minh Anh',
          onOpenAgain: () {},
          onScanAgain: () {},
        ),
      ),
  };

  for (final e in screens.entries) {
    // Máy nhỏ + cỡ chữ lớn là trường hợp dễ tràn giao diện nhất.
    for (final (size, scale) in [
      (const Size(390, 844), 1.0),
      (const Size(320, 568), 1.4),
    ]) {
      testWidgets('${e.key} không tràn ở ${size.width} x$scale', (t) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await t.pumpWidget(_app(e.value()));
        await t.pump(const Duration(milliseconds: 500));
        if (e.key == 'control_rules') {
          await t.tap(find.text('Cài đặt tự động'));
          await t.pumpAndSettle();
        }
        expect(t.takeException(), isNull);
        if (_shots) {
          await expectLater(
            find.byType(MaterialApp),
            matchesGoldenFile(
              '../build/shots/${e.key}_${size.width.toInt()}.png',
            ),
          );
        }
        if (e.key == 'home') {
          await t.pump(const Duration(seconds: 13));
          expect(find.text('Chưa có mạng'), findsOneWidget);
          expect(t.takeException(), isNull);
        }
        // Để thời gian chờ kết nối (12 giây) kết thúc trước khi đóng test.
        if (e.key == 'control_screen') {
          await t.pump(const Duration(seconds: 13));
          expect(find.text('Không có kết nối mạng'), findsOneWidget);
          expect(t.takeException(), isNull);
        }
      });
    }
  }

  testWidgets('đăng nhập báo lỗi ngay tại ô nhập', (t) async {
    await t.pumpWidget(_app(const LoginScreen()));
    await t.tap(find.text('Đăng nhập'));
    await t.pump();
    expect(find.text('Vui lòng nhập email'), findsOneWidget);
    expect(find.text('Vui lòng nhập mật khẩu'), findsOneWidget);
  });

  test('chỉ coi là mở khi cửa báo góc mở', () {
    expect(isDoorOpenReport('{"value":90}'), isTrue);
    expect(isDoorOpenReport('{"value":0}'), isFalse);
    expect(isDoorOpenReport('offline'), isFalse);
    expect(isDoorOpenReport('[]'), isFalse);
  });

  testWidgets('cửa lỗi vẫn báo đã nhận ra khuôn mặt', (t) async {
    var again = 0;
    await t.pumpWidget(
      _app(
        Scaffold(
          body: UnlockOverlay(
            stage: UnlockStage.doorFailed,
            status: 'Cửa chưa phản hồi.',
            name: 'adam',
            onOpenAgain: () => again++,
            onScanAgain: () {},
          ),
        ),
      ),
    );
    expect(find.text('Đã nhận ra adam'), findsOneWidget);
    await t.tap(find.text('Mở cửa lại'));
    expect(again, 1);
  });

  test('chờ lâu thì hướng dẫn cụ thể hơn', () {
    const late = Duration(seconds: 8);
    final first = scanHint(ScanIssue.noFace, Duration.zero);
    expect(scanHint(ScanIssue.badFrame, Duration.zero), first);
    expect(scanHint(ScanIssue.noFace, late), contains('Chưa thấy khuôn mặt'));
    expect(scanHint(ScanIssue.badFrame, late), contains('camera'));
  });

  test('phiên bản gửi lên server khớp pubspec', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    expect(pubspec, contains('version: ${AppConfig.appVersion}+'));
  });

  test('mã nhà không chứa ký tự đặc biệt của MQTT', () {
    expect(validateHouseCode('nhakinh'), isNull);
    expect(validateHouseCode(' '), isNotNull);
    expect(validateHouseCode('a/b'), isNotNull);
    expect(validateHouseCode('#'), isNotNull);
  });

  test('lỗi kỹ thuật không lộ ra người dùng', () {
    expect(
      friendlyError(const SocketException('Failed host lookup'), 'x'),
      contains('Kiểm tra mạng'),
    );
    expect(friendlyError(const FormatException('<html>'), 'x'), 'x');
    expect(
      friendlyError(Exception('Email này đã được sử dụng'), 'x'),
      'Email này đã được sử dụng',
    );
  });

  test('đọc đúng báo cáo từ ESP32 và bỏ qua bản tin ack', () {
    final m = _mqtt(extra: {'co2Alert': 1, 'door': 90});
    expect(m.vitals.fresh, isTrue);
    expect(m.vitals.pumpOn, isTrue);
    expect(m.vitals.doorOpen, isTrue);
    expect(GreenhouseAlert.of(m.vitals), GreenhouseAlert.co2);
    m.apply(AppConfig.teleRules, {'ack': 1});
    expect(m.vitals.rulesLoaded, isFalse);
    m.apply(AppConfig.teleRules, {'gasThreshold': 300, 'soilThreshold': 650});
    expect(m.vitals.rulesLoaded, isTrue);
    expect(m.vitals.gasThreshold, 300);
    expect(m.vitals.soilThreshold, 650);
    m.apply(AppConfig.teleFan, {'value': 'ON'});
    expect(m.vitals.fanOn, isTrue);
    expect(m.vitals.lightOn, isFalse);
  });

  testWidgets('tự động khóa thiết bị nhưng vẫn mở được cửa', (t) async {
    final sent = <String>[];
    await t.pumpWidget(
      _app(
        Scaffold(
          body: SingleChildScrollView(
            child: DevicePanel(
              v: _mqtt(extra: {'mode': 'AUTO'}).vitals,
              onSend: (topic, payload) => sent.add('$topic $payload'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Máy bơm'));
    await t.tap(find.text('Cửa'));
    expect(sent, ['${AppConfig.doorTopic} OPEN']);
    await t.pump(const Duration(seconds: 1));
  });
}
